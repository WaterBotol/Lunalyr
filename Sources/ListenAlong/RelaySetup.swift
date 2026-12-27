import Foundation

// MARK: - Setting up the listen-along relay
//
// The relay is a small server each person runs themselves (`relay/`), on a free
// Cloudflare account. It took Node and a terminal; the owner, 25 Dec 2026: "Can
// setting the relay up be a button in the app that does it?" Cloudflare lets an
// app do it with a key made on their site for just that, so: they make the key,
// paste it, and the app puts the relay on their account, gives it its address
// and fills that in.
//
// The key: kept in memory while the window is open, sent in the Authorization
// header to api.cloudflare.com over https and nowhere else, never written to a
// file, a preference, a log or a message. No redirect is followed with it.

/// The relay as the app carries it, made from `relay/src` by
/// `relay/scripts/bundle.mjs`.
struct RelayPackage {
    let name: String
    let code: Data
    private let metadata: [String: Any]
    private let migrations: [(tag: String, step: [String: Any])]

    init?(settings: Data, code: Data) {
        guard let all = (try? JSONSerialization.jsonObject(with: settings)) as? [String: Any], let name = all["name"] as? String,
              let metadata = all["metadata"] as? [String: Any], let steps = all["migrations"] as? [[String: Any]], !code.isEmpty else { return nil }
        self.name = name
        self.code = code
        self.metadata = metadata
        migrations = steps.compactMap { one in (one["tag"] as? String).map { ($0, one["step"] as? [String: Any] ?? [:]) } }
    }

    static let bundled: RelayPackage? = {
        func file(_ type: String) -> Data? {
            (Bundle.main.url(forResource: "ListenRelay", withExtension: type)
                ?? Bundle.main.url(forResource: "ListenRelay", withExtension: type, subdirectory: "Relay")).flatMap { try? Data(contentsOf: $0) }
        }
        return file("json").flatMap { settings in file("js").flatMap { RelayPackage(settings: settings, code: $0) } }
    }()

    static let part = "ListenRelay.js"

    /// The upload's settings. `tag`: how far the account's relay has come
    /// with its rooms' storage (nil: there is none yet); only what comes
    /// after is sent, and nothing when it is up to date.
    func settings(after tag: String?) throws -> Data {
        var all = metadata
        let done = tag.flatMap { tag in migrations.firstIndex { $0.tag == tag } }.map { $0 + 1 } ?? 0
        let left = migrations.dropFirst(done)
        if let last = left.last {
            var steps: [String: Any] = ["new_tag": last.tag, "steps": left.map(\.step)]
            if done > 0, let tag { steps["old_tag"] = tag }
            all["migrations"] = steps
        }
        return try JSONSerialization.data(withJSONObject: all, options: [.sortedKeys])
    }

    /// The whole form Cloudflare takes: the settings, then the relay itself.
    func form(after tag: String?, boundary: String) throws -> Data {
        var body = Data()
        func add(_ text: String) { body.append(Data(text.utf8)) }
        add("--\(boundary)\r\nContent-Disposition: form-data; name=\"metadata\"\r\nContent-Type: application/json\r\n\r\n")
        body.append(try settings(after: tag))
        add("\r\n--\(boundary)\r\nContent-Disposition: form-data; name=\"\(Self.part)\"; filename=\"\(Self.part)\"\r\nContent-Type: application/javascript+module\r\n\r\n")
        body.append(code)
        add("\r\n--\(boundary)--\r\n")
        return body
    }
}

/// What can go wrong, said so the person knows what to do next.
enum RelaySetupProblem: Error, Equatable {
    case notAKey, keyRefused, keyCannot, noAccount, emailNotConfirmed, tooManyWorkers, addressTaken
    case offline, busy, silent, damaged
    /// Cloudflare said no with a number of its own.
    case refused(Int)

    var message: String {
        switch self {
        case .notAKey: return "That doesn’t look like a key. Copy the whole key from Cloudflare and paste it again."
        case .keyRefused: return "Cloudflare didn’t accept this key. It may have been deleted or copied in part. Make a new one and paste it."
        case .keyCannot: return "This key isn’t allowed to add a relay. Make a new one with Open Cloudflare, and leave what is filled in as it is."
        case .noAccount: return "This key has no Cloudflare account to put the relay on. Make a new one with Open Cloudflare."
        case .emailNotConfirmed: return "Cloudflare needs your email address confirmed first. Click the link in the email they sent you, then try again."
        case .tooManyWorkers: return "Your Cloudflare account has no room for another Worker. Delete one you don’t need there, then try again."
        case .addressTaken: return "Cloudflare couldn’t give your account an address. Choose one there, under Workers & Pages, then try again."
        case .offline: return "Couldn’t reach Cloudflare. Check your internet connection, then try again."
        case .busy: return "Cloudflare is busy just now. Wait a minute, then try again."
        case .silent: return "The relay is on your account, but its address isn’t answering yet. A new address can take a few minutes."
        case .damaged: return "Part of Lunalyr is missing. Install it again, then try once more."
        case .refused(let code): return code == 0 ? "Cloudflare couldn’t do that. Wait a minute, then try again."
            : "Cloudflare couldn’t do that (error \(code)). Wait a minute, then try again."
        }
    }
}

/// The few calls of Cloudflare's API the relay needs.
struct RelayCloud {
    struct Account: Identifiable, Equatable { let id: String, name: String }

    static let api = URL(string: "https://api.cloudflare.com/client/v4")!
    /// Cloudflare's page for making the key, with the one permission it needs filled in.
    static let keyPage: URL = {
        var page = URLComponents(string: "https://dash.cloudflare.com/profile/api-tokens")!
        page.queryItems = [URLQueryItem(name: "permissionGroupKeys", value: #"[{"key":"workers_scripts","type":"edit"}]"#), URLQueryItem(name: "accountId", value: "*"),
                           URLQueryItem(name: "zoneId", value: "all"), URLQueryItem(name: "name", value: "Lunalyr relay")]
        return page.url!
    }()
    static let keysPage = URL(string: "https://dash.cloudflare.com/profile/api-tokens")!

    let session: URLSession
    private let key: String

    /// nil when `text` can't be a key: what is pasted goes into a header, so
    /// only the characters keys are made of.
    init?(key text: String, session: URLSession) {
        guard let key = Self.key(text) else { return nil }
        self.key = key
        self.session = session
    }

    static func key(_ text: String) -> String? {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
        return (30...200).contains(key.count) && key.unicodeScalars.allSatisfy(allowed.contains) ? key : nil
    }

    /// Keeps nothing on disk and carries nothing over.
    static func privateSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 30
        return URLSession(configuration: configuration, delegate: StaysPut(), delegateQueue: nil)
    }

    /// Follows no redirect: the key goes to the address it was meant for or nowhere.
    final class StaysPut: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    }

    /// What Cloudflare says goes into addresses: only what an id or a name is made of.
    private static func plain(_ text: String) -> String? {
        !text.isEmpty && text.count < 80 && text.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" } ? text : nil
    }

    // MARK: The calls

    func accounts() async throws -> [Account] {
        do {
            let found = try await call("GET", "accounts", query: "per_page=50") as? [[String: Any]] ?? []
            return found.compactMap { one in (one["id"] as? String).flatMap(Self.plain).map { Account(id: $0, name: one["name"] as? String ?? $0) } }
        } catch Refusal.code(_, status: let status) where [400, 401, 403].contains(status) {
            // The first thing asked, and any key may ask it: so it is the key that is wrong.
            throw RelaySetupProblem.keyRefused
        }
    }

    /// The account's own part of workers.dev, or nil when it has none yet.
    func addressName(_ account: String) async throws -> String? {
        do {
            return ((try await call("GET", "accounts/\(account)/workers/subdomain") as? [String: Any])?["subdomain"] as? String).flatMap(Self.plain)
        } catch Refusal.code(10007, status: _) { return nil }
    }

    /// Takes `name` for the account; false when somebody has it already.
    func takeAddressName(_ name: String, _ account: String) async throws -> Bool {
        do {
            _ = try await call("PUT", "accounts/\(account)/workers/subdomain", json: ["subdomain": name])
            return true
        } catch Refusal.code(let code, status: let status) where code != 10034 && ![401, 403, 429].contains(status) && status < 500 { return false }
    }

    /// How far the relay there has come with its storage: nil, none is there.
    func storageTag(_ script: String, _ account: String) async throws -> String? {
        let all = try await call("GET", "accounts/\(account)/workers/scripts") as? [[String: Any]] ?? []
        return all.first { $0["id"] as? String == script }?["migration_tag"] as? String
    }

    func upload(_ package: RelayPackage, after tag: String?, _ account: String) async throws {
        let boundary = "Lunalyr-\(UUID().uuidString)"
        _ = try await call("PUT", "accounts/\(account)/workers/scripts/\(package.name)", body: package.form(after: tag, boundary: boundary),
                           type: "multipart/form-data; boundary=\(boundary)")
    }

    func openAddress(_ script: String, _ account: String) async throws {
        _ = try await call("POST", "accounts/\(account)/workers/scripts/\(script)/subdomain", json: ["enabled": true, "previews_enabled": false])
    }

    /// Cloudflare's own answer, before it is put into words.
    enum Refusal: Error { case code(Int, status: Int) }

    private func call(_ method: String, _ path: String, query: String? = nil, json: [String: Any]? = nil, body: Data? = nil, type: String? = nil) async throws -> Any {
        var address = URLComponents(url: Self.api.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        address.query = query
        var request = URLRequest(url: address.url!)
        request.httpMethod = method
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        if let json {
            request.httpBody = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else if let body {
            request.httpBody = body
            request.setValue(type, forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (200..<300).contains(status), answer?["success"] as? Bool == true else {
            let code = (answer?["errors"] as? [[String: Any]])?.first?["code"] as? Int ?? 0
            throw Refusal.code(code, status: status)
        }
        return answer?["result"] ?? NSNull()
    }

    /// Whether the relay at `address` answers. Asked without the key.
    static func answers(_ address: URL, session: URLSession) async -> Bool {
        var request = URLRequest(url: address.appendingPathComponent("health"), cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 10)
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        guard let (data, response) = try? await session.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 200 && String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "ok"
    }

    /// Any error as something to tell the person.
    static func problem(_ error: Error) -> RelaySetupProblem {
        switch error {
        case let known as RelaySetupProblem: return known
        case Refusal.code(let code, status: let status):
            switch (code, status) {
            case (10034, _): return .emailNotConfirmed
            case (10037, _): return .tooManyWorkers
            case (_, 401), (6003, _), (6111, _), (1000, _): return .keyRefused
            case (_, 403), (9109, _), (10000, _): return .keyCannot
            case (_, 429), (10035, _), (_, 500...): return .busy
            default: return .refused(code)
            }
        case is URLError: return .offline
        default: return .refused(0)
        }
    }
}

/// The window's state: what has been done, what is being done, and what to
/// do about it when something goes wrong.
@MainActor
final class RelaySetup: ObservableObject {
    enum Step: Int, CaseIterable, Identifiable {
        case key, relay, address, answer
        var id: Int { rawValue }
        var title: String {
            switch self {
            case .key: return "Check the key"
            case .relay: return "Put the relay on your account"
            case .address: return "Turn on its address"
            case .answer: return "Wait for it to answer"
            }
        }
    }
    enum Phase: Equatable {
        case asking
        case choosing([RelayCloud.Account])
        case working(Step)
        case done(String)
        case failed(RelaySetupProblem, at: Step)
    }

    @Published private(set) var phase: Phase
    /// What is pasted. Emptied as soon as the relay is there, and when the window closes.
    @Published var key = ""
    /// The relay in use when the window opened: then this updates it.
    let current: String
    /// Puts the address where Relay is kept. Nothing else is switched on.
    private let keep: @MainActor (String) -> Void
    private let session: URLSession
    private let package: RelayPackage?
    private let pause: @Sendable (Double) async -> Void
    private var work: Task<Void, Never>?
    private var address: URL?

    /// How long a new address is waited for, and how often it is asked.
    static let wait = 180.0, every = 3.0

    init(phase: Phase = .asking, current: String = "", session: URLSession = RelayCloud.privateSession(), package: RelayPackage? = .bundled,
         pause: @escaping @Sendable (Double) async -> Void = { try? await Task.sleep(for: .seconds($0)) },
         keep: @escaping @MainActor (String) -> Void = { _ in }) {
        self.phase = phase
        self.current = current
        self.session = session
        self.package = package
        self.pause = pause
        self.keep = keep
    }

    /// The relay in use is one this made, or the README's way did: it is put
    /// there again, newer. Any other address stays somebody else's business.
    var updates: Bool {
        guard let host = ListenProtocol.base(current)?.host, let name = package?.name else { return false }
        return host.hasPrefix(name + ".") && host.hasSuffix(".workers.dev")
    }
    var isWorking: Bool { if case .working = phase { return true }; return false }
    var canStart: Bool { !isWorking && !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Sets it up with the key pasted, on `account` when there was a choice.
    func start(on account: RelayCloud.Account? = nil) {
        guard !isWorking else { return }
        guard let cloud = RelayCloud(key: key, session: session) else { phase = .failed(.notAKey, at: .key); return }
        guard let package else { phase = .failed(.damaged, at: .key); return }
        phase = .working(.key)
        work = Task { [weak self] in await self?.run(cloud, package, account) }
    }

    /// Asks a relay that is there, but wasn't answering, once more.
    func askAgain() {
        guard !isWorking, address != nil else { return }
        phase = .working(.answer)
        work = Task { [weak self] in await self?.waitForAnswer() }
    }

    /// The window closed: nothing goes on, and the key is let go.
    func stop() {
        work?.cancel()
        work = nil
        key = ""
    }

    // (Not in `stop`: what is under way may still ask it for something, and it would fall over.)
    deinit { session.finishTasksAndInvalidate() }

    private func run(_ cloud: RelayCloud, _ package: RelayPackage, _ chosen: RelayCloud.Account?) async {
        var step = Step.key
        func go(_ next: Step) { step = next; phase = .working(next) }
        do {
            let account: RelayCloud.Account
            if let chosen { account = chosen } else {
                let all = try await cloud.accounts()
                guard let first = all.first else { throw RelaySetupProblem.noAccount }
                if all.count > 1 { if !Task.isCancelled { phase = .choosing(all) }; return }
                account = first
            }
            // Its address first: without a name of the account's own there is nowhere to put it.
            var name = try await cloud.addressName(account.id)
            for _ in 0..<4 where name == nil {
                let one = Self.newName()
                if try await cloud.takeAddressName(one, account.id) { name = one }
            }
            guard let name, let address = URL(string: "https://\(package.name).\(name).workers.dev") else { throw RelaySetupProblem.addressTaken }
            try Task.checkCancellation()
            go(.relay)
            try await cloud.upload(package, after: try await cloud.storageTag(package.name, account.id), account.id)
            try Task.checkCancellation()
            go(.address)
            try await cloud.openAddress(package.name, account.id)
            // All the key was for is done.
            key = ""
            self.address = address
            go(.answer)
            await waitForAnswer()
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed(RelayCloud.problem(error), at: step)
        }
    }

    private func waitForAnswer() async {
        guard let address else { return }
        var waited = 0.0
        while !Task.isCancelled {
            if await RelayCloud.answers(address, session: session) {
                guard !Task.isCancelled else { return }
                keep(address.absoluteString)
                phase = .done(address.absoluteString)
                return
            }
            guard waited < Self.wait else { break }
            await pause(Self.every)
            waited += Self.every
        }
        if !Task.isCancelled { phase = .failed(.silent, at: .answer) }
    }

    /// A name for the account's part of workers.dev that says nothing about
    /// whose it is: friends see it in the link.
    static func newName() -> String {
        let letters = Array("abcdefghjkmnpqrstuvwxyz23456789")
        return "listen-" + String((0..<8).map { _ in letters.randomElement()! })
    }
}
