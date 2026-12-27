import XCTest
@testable import VersoCustom

/// Putting the listen-along relay on a Cloudflare account from the app
/// (`RelaySetup`), against a stand-in for Cloudflare: the right things asked in
/// the right order, the key only where it belongs, and plain words for each
/// thing that can go wrong.
@MainActor
final class RelaySetupTests: XCTestCase {
    private static let key = "Rk3_not-a-real-key_0123456789abcdefghij"
    private static let account = "0123456789abcdef0123456789abcdef"

    /// Cloudflare, as far as the relay goes.
    private final class Cloud: URLProtocol {
        struct Asked { let method: String, url: URL, headers: [String: String], body: Data
            var line: String { "\(method) \(url.host!)\(url.path)" } }
        nonisolated(unsafe) static var asked: [Asked] = []
        nonisolated(unsafe) static var answer: (Asked) -> (Int, String) = { _ in (500, "") }
        nonisolated(unsafe) static var fails: URLError?

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}
        override func startLoading() {
            var body = request.httpBody ?? Data()
            if let stream = request.httpBodyStream {
                stream.open(); defer { stream.close() }
                var part = [UInt8](repeating: 0, count: 65_536)
                while case let n = stream.read(&part, maxLength: part.count), n > 0 { body.append(contentsOf: part[0..<n]) }
            }
            let asked = Asked(method: request.httpMethod ?? "", url: request.url!, headers: request.allHTTPHeaderFields ?? [:], body: body)
            Self.asked.append(asked)
            if let error = Self.fails { client?.urlProtocol(self, didFailWithError: error); return }
            let (status, text) = Self.answer(asked)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: status == 302 ? ["Location": "https://elsewhere.example/"] : nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(text.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    private static func yes(_ result: String) -> (Int, String) { (200, #"{"success":true,"errors":[],"result":\#(result)}"#) }
    private static func no(_ status: Int, _ code: Int) -> (Int, String) { (status, #"{"success":false,"errors":[{"code":\#(code),"message":"no"}],"result":null}"#) }

    /// An account that has everything but the relay; `other` answers first where it wants to.
    private func cloud(name: String? = "listen-old", tag: String? = nil, accounts: String? = nil, _ other: @escaping (Cloud.Asked) -> (Int, String)? = { _ in nil }) {
        Cloud.asked = []; Cloud.fails = nil
        Cloud.answer = { asked in
            if let answer = other(asked) { return answer }
            let path = asked.url.path.replacingOccurrences(of: "/client/v4", with: "")
            switch (asked.method, path) {
            case ("GET", "/accounts"): return Self.yes(accounts ?? #"[{"id":"\#(Self.account)","name":"Mine"}]"#)
            case ("GET", "/accounts/\(Self.account)/workers/subdomain"): return name.map { Self.yes(#"{"subdomain":"\#($0)"}"#) } ?? Self.no(404, 10007)
            case ("PUT", "/accounts/\(Self.account)/workers/subdomain"): return Self.yes("{}")
            case ("GET", "/accounts/\(Self.account)/workers/scripts"): return Self.yes(tag.map { #"[{"id":"other"},{"id":"lunalyr-relay","migration_tag":"\#($0)"}]"# } ?? #"[{"id":"other","migration_tag":"v9"}]"#)
            case ("PUT", "/accounts/\(Self.account)/workers/scripts/lunalyr-relay"): return Self.yes("{}")
            case ("POST", "/accounts/\(Self.account)/workers/scripts/lunalyr-relay/subdomain"): return Self.yes(#"{"enabled":true}"#)
            case ("GET", "/health"): return (200, "ok")
            default: return (404, "")
            }
        }
    }

    private var kept: [String] = []
    private func setup(current: String = "") -> RelaySetup {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Cloud.self]
        let session = URLSession(configuration: configuration, delegate: RelayCloud.StaysPut(), delegateQueue: nil)
        let setup = RelaySetup(current: current, session: session, pause: { _ in }, keep: { [weak self] in self?.kept.append($0) })
        setup.key = "  \(Self.key)\n"
        return setup
    }
    private func finish(_ setup: RelaySetup, _ go: ((RelaySetup) -> Void)? = nil) async {
        if let go { go(setup) } else { setup.start() }
        for _ in 0..<2_000 where setup.isWorking { try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertFalse(setup.isWorking)
    }
    override func setUp() { kept = [] }

    // MARK: The way it goes

    func testANewAccountGetsAnAddressTheRelayAndNothingElse() async throws {
        cloud(name: nil)
        let setup = setup(); XCTAssertFalse(setup.updates)
        await finish(setup)
        let api = "api.cloudflare.com/client/v4/accounts", mine = "\(api)/\(Self.account)/workers"
        let taken = try XCTUnwrap(Cloud.asked.first { $0.method == "PUT" }), name = try XCTUnwrap((JSONSerialization.jsonObject(with: taken.body) as? [String: String])?["subdomain"])
        XCTAssertNotNil(name.range(of: "^listen-[a-z0-9]{8}$", options: .regularExpression), "says nothing about whose it is")
        XCTAssertEqual(Cloud.asked.map(\.line), ["GET \(api)", "GET \(mine)/subdomain", "PUT \(mine)/subdomain", "GET \(mine)/scripts", "PUT \(mine)/scripts/lunalyr-relay",
                                                  "POST \(mine)/scripts/lunalyr-relay/subdomain", "GET lunalyr-relay.\(name).workers.dev/health"])
        XCTAssertEqual(setup.phase, .done("https://lunalyr-relay.\(name).workers.dev"))
        XCTAssertEqual(kept, ["https://lunalyr-relay.\(name).workers.dev"])
        XCTAssertNotNil(ListenProtocol.base(kept[0]), "an address listen along takes")
        XCTAssertEqual(setup.key, "", "let go once it was used")
    }

    /// The upload is what `relay/wrangler.toml` says, with the relay as its one module.
    func testTheUploadIsTheRelay() async throws {
        cloud()
        await finish(setup())
        let upload = try XCTUnwrap(Cloud.asked.first { $0.line.hasSuffix("scripts/lunalyr-relay") }), text = String(decoding: upload.body, as: UTF8.self)
        let type = try XCTUnwrap(upload.headers["Content-Type"]), boundary = try XCTUnwrap(type.components(separatedBy: "boundary=").last)
        XCTAssertTrue(type.hasPrefix("multipart/form-data; "))
        let parts = text.components(separatedBy: "--\(boundary)")
        XCTAssertEqual(parts.count, 4); XCTAssertEqual(parts.last, "--\r\n")
        XCTAssertTrue(parts[1].hasPrefix("\r\nContent-Disposition: form-data; name=\"metadata\"\r\nContent-Type: application/json\r\n\r\n"))
        XCTAssertTrue(parts[2].hasPrefix("\r\nContent-Disposition: form-data; name=\"ListenRelay.js\"; filename=\"ListenRelay.js\"\r\nContent-Type: application/javascript+module\r\n\r\n"))
        let settings = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(parts[1].components(separatedBy: "\r\n\r\n")[1].utf8)) as? [String: Any])
        XCTAssertEqual(settings["main_module"] as? String, "ListenRelay.js"); XCTAssertEqual(settings["compatibility_date"] as? String, "2026-10-01")
        let bindings = try XCTUnwrap(settings["bindings"] as? [[String: Any]])
        XCTAssertEqual(bindings.compactMap { $0["name"] as? String }, ["ROOMS", "ROOM_CREATE_LIMIT"]); XCTAssertEqual(bindings[0]["class_name"] as? String, "Room")
        XCTAssertEqual((settings["observability"] as? [String: Any])?["enabled"] as? Bool, false, "no request log there either")
        let first = try XCTUnwrap(settings["migrations"] as? [String: Any])
        XCTAssertEqual(first["new_tag"] as? String, "v1"); XCTAssertNil(first["old_tag"], "Cloudflare refuses one where there is none")
        XCTAssertEqual((first["steps"] as? [[String: [String]]]), [["new_sqlite_classes": ["Room"]]])
        XCTAssertTrue(parts[2].contains("export default {") && parts[2].contains("export { Room };"))
    }

    /// A relay there already, by hand or by the app: the newer one takes its
    /// place, and its rooms' storage is left as it is.
    func testUpdatingLeavesTheStorageAlone() async throws {
        cloud(tag: "v1")
        let setup = setup(current: "https://lunalyr-relay.listen-old.workers.dev"); XCTAssertTrue(setup.updates)
        await finish(setup)
        XCTAssertEqual(setup.phase, .done("https://lunalyr-relay.listen-old.workers.dev"))
        let upload = try XCTUnwrap(Cloud.asked.first { $0.line.hasSuffix("scripts/lunalyr-relay") })
        XCTAssertFalse(String(decoding: upload.body, as: UTF8.self).contains("migrations"))
        XCTAssertFalse(self.setup(current: "https://relay.example.com").updates, "somebody else's address isn't ours to update")
    }

    func testMoreThanOneStepIsSentFromWhereItIs() throws {
        let settings = Data(#"{"name":"r","metadata":{"main_module":"ListenRelay.js"},"migrations":[{"tag":"v1","step":{"new_sqlite_classes":["Room"]}},{"tag":"v2","step":{"new_sqlite_classes":["Lobby"]}}]}"#.utf8)
        let package = try XCTUnwrap(RelayPackage(settings: settings, code: Data("x".utf8)))
        func steps(_ tag: String?) throws -> [String: Any]? { (try JSONSerialization.jsonObject(with: package.settings(after: tag)) as? [String: Any])?["migrations"] as? [String: Any] }
        XCTAssertEqual(try steps("v1")?["old_tag"] as? String, "v1"); XCTAssertEqual(try steps("v1")?["new_tag"] as? String, "v2")
        XCTAssertEqual((try steps("v1")?["steps"] as? [Any])?.count, 1); XCTAssertEqual((try steps(nil)?["steps"] as? [Any])?.count, 2); XCTAssertNil(try steps("v2"))
    }

    func testWithTwoAccountsItAsksWhich() async {
        let other = String(repeating: "f", count: 32)
        cloud(accounts: #"[{"id":"\#(other)","name":"Work"},{"id":"\#(Self.account)","name":"Mine"}]"#)
        let setup = setup()
        await finish(setup)
        guard case .choosing(let accounts) = setup.phase else { return XCTFail("\(setup.phase)") }
        XCTAssertEqual(accounts.map(\.name), ["Work", "Mine"]); XCTAssertEqual(Cloud.asked.count, 1, "nothing is put anywhere before that")
        await finish(setup) { $0.start(on: accounts[1]) }
        XCTAssertEqual(setup.phase, .done("https://lunalyr-relay.listen-old.workers.dev"))
        XCTAssertFalse(Cloud.asked.contains { $0.url.path.contains(other) })
    }

    // MARK: The key

    /// In the Authorization header to api.cloudflare.com, over https; not in an
    /// address, a body, the relay's own address, or anything kept.
    func testTheKeyGoesToCloudflareAndNowhereElse() async {
        cloud(name: nil)
        let before = UserDefaults.standard.dictionaryRepresentation().description
        await finish(setup())
        XCTAssertGreaterThan(Cloud.asked.count, 5)
        for asked in Cloud.asked {
            let api = asked.url.host == "api.cloudflare.com"
            XCTAssertEqual(asked.url.scheme, "https"); XCTAssertEqual(asked.headers["Authorization"], api ? "Bearer \(Self.key)" : nil, asked.line)
            XCTAssertFalse(asked.url.absoluteString.contains(Self.key)); XCTAssertFalse(String(decoding: asked.body, as: UTF8.self).contains(Self.key))
            XCTAssertFalse(asked.headers.contains { $0.key != "Authorization" && $0.value.contains(Self.key) })
        }
        XCTAssertFalse(UserDefaults.standard.dictionaryRepresentation().description.contains(Self.key)); XCTAssertFalse(before.contains(Self.key))
        XCTAssertFalse(kept.joined().contains(Self.key))
        let configuration = RelayCloud.privateSession().configuration
        XCTAssertNil(configuration.urlCache); XCTAssertNil(configuration.httpCookieStorage); XCTAssertNil(configuration.urlCredentialStorage)
    }

    /// Sent elsewhere by an answer, it doesn't go.
    func testNoRedirectIsFollowed() async {
        cloud { $0.url.path.hasSuffix("/scripts") ? (302, "") : nil }
        let setup = setup()
        await finish(setup)
        guard case .failed = setup.phase else { return XCTFail("\(setup.phase)") }
        XCTAssertFalse(Cloud.asked.contains { $0.url.host == "elsewhere.example" })
    }

    func testOnlyAKeyIsTakenForOne() async {
        for text in ["", "hello", "Bearer \(Self.key)", "\(Self.key)\r\nX-Other: 1", String(repeating: "a", count: 300), "https://dash.cloudflare.com/profile/api-tokens"] { XCTAssertNil(RelayCloud.key(text), text) }
        XCTAssertEqual(RelayCloud.key(" \(Self.key)\n"), Self.key)
        cloud()
        let setup = setup(); setup.key = "hello"
        await finish(setup)
        XCTAssertEqual(setup.phase, .failed(.notAKey, at: .key)); XCTAssertTrue(Cloud.asked.isEmpty)
    }

    func testClosingTheWindowStopsItAndLetsTheKeyGo() async {
        cloud()
        let setup = setup()
        setup.start(); setup.stop()
        XCTAssertEqual(setup.key, "")
        try? await Task.sleep(for: .milliseconds(150))
        XCTAssertTrue(kept.isEmpty); XCTAssertFalse(Cloud.asked.contains { $0.method != "GET" })
    }

    /// Cloudflare's page opens with the one permission needed, and no other.
    func testTheKeyPageAsksForOnePermission() throws {
        let page = try XCTUnwrap(URLComponents(url: RelayCloud.keyPage, resolvingAgainstBaseURL: false))
        XCTAssertEqual(page.scheme, "https"); XCTAssertEqual(page.host, "dash.cloudflare.com"); XCTAssertEqual(page.path, "/profile/api-tokens")
        let items = Dictionary(uniqueKeysWithValues: (page.queryItems ?? []).map { ($0.name, $0.value) })
        XCTAssertEqual(items["permissionGroupKeys"], #"[{"key":"workers_scripts","type":"edit"}]"#); XCTAssertEqual(items["accountId"], "*"); XCTAssertEqual(items["zoneId"], "all")
        XCTAssertFalse(RelayCloud.keyPage.absoluteString.contains("["), "encoded")
    }

    // MARK: What goes wrong

    func testEachThingThatGoesWrongSaysWhatToDo() async {
        func ends(_ problem: RelaySetupProblem, at step: RelaySetup.Step, file: StaticString = #filePath, line: UInt = #line, _ answer: @escaping (String, String) -> (Int, String)?) async {
            cloud { answer($0.method, $0.url.path) }
            let setup = setup()
            await finish(setup)
            XCTAssertEqual(setup.phase, .failed(problem, at: step), file: file, line: line)
            XCTAssertTrue(kept.isEmpty, file: file, line: line)
            XCTAssertFalse(problem.message.contains(Self.key)); XCTAssertTrue(problem.message.hasSuffix("."))
        }
        await ends(.keyRefused, at: .key) { _, path in path.hasSuffix("/accounts") ? Self.no(403, 9109) : nil }
        await ends(.keyRefused, at: .key) { _, path in path.hasSuffix("/accounts") ? Self.no(400, 6003) : nil }
        await ends(.noAccount, at: .key) { _, path in path.hasSuffix("/accounts") ? Self.yes("[]") : nil }
        await ends(.keyCannot, at: .key) { _, path in path.hasSuffix("/subdomain") ? Self.no(403, 10000) : nil }
        await ends(.keyCannot, at: .relay) { method, path in method == "PUT" && path.hasSuffix("lunalyr-relay") ? Self.no(403, 10000) : nil }
        await ends(.emailNotConfirmed, at: .relay) { method, path in method == "PUT" && path.hasSuffix("lunalyr-relay") ? Self.no(403, 10034) : nil }
        await ends(.tooManyWorkers, at: .relay) { method, path in method == "PUT" && path.hasSuffix("lunalyr-relay") ? Self.no(400, 10037) : nil }
        await ends(.refused(10021), at: .relay) { method, path in method == "PUT" && path.hasSuffix("lunalyr-relay") ? Self.no(400, 10021) : nil }
        await ends(.busy, at: .relay) { method, path in method == "PUT" && path.hasSuffix("lunalyr-relay") ? (503, "<html>") : nil }
        await ends(.busy, at: .address) { method, _ in method == "POST" ? Self.no(429, 0) : nil }
        XCTAssertTrue(RelaySetupProblem.refused(10021).message.contains("10021"))
    }

    func testANameSomebodyHasIsPassedOver() async {
        var turns = 0
        cloud(name: nil) { asked in
            guard asked.method == "PUT", asked.url.path.hasSuffix("workers/subdomain") else { return nil }
            turns += 1; return turns < 3 ? Self.no(409, 10031) : nil
        }
        let setup = setup()
        await finish(setup)
        guard case .done = setup.phase else { return XCTFail("\(setup.phase)") }
        XCTAssertEqual(turns, 3)
        cloud(name: nil) { $0.method == "PUT" && $0.url.path.hasSuffix("workers/subdomain") ? Self.no(409, 10031) : nil }
        let never = self.setup()
        await finish(never)
        XCTAssertEqual(never.phase, .failed(.addressTaken, at: .key)); XCTAssertFalse(Cloud.asked.contains { $0.line.hasSuffix("lunalyr-relay") })
    }

    func testNoInternet() async {
        cloud(); Cloud.fails = URLError(.notConnectedToInternet)
        let setup = setup()
        await finish(setup)
        XCTAssertEqual(setup.phase, .failed(.offline, at: .key)); XCTAssertTrue(setup.canStart, "the key is still there to try again with")
    }

    /// A new address takes a while: asked every few seconds, then said so, and
    /// asked again without the key.
    func testAnAddressThatIsSlowToAnswer() async {
        var asks = 0
        cloud { asked in guard asked.url.path == "/health" else { return nil }; asks += 1; return asks < 5 ? (530, "error code: 1042") : nil }
        let setup = setup()
        await finish(setup)
        guard case .done = setup.phase else { return XCTFail("\(setup.phase)") }
        XCTAssertEqual(asks, 5)

        var awake = false; kept = []
        cloud { $0.url.path == "/health" && !awake ? (200, "<html>There is nothing here yet</html>") : nil }
        let slow = self.setup()
        await finish(slow)
        XCTAssertEqual(slow.phase, .failed(.silent, at: .answer)); XCTAssertTrue(kept.isEmpty, "not filled in before it answers"); XCTAssertEqual(slow.key, "")
        XCTAssertEqual(Cloud.asked.filter { $0.url.path == "/health" }.count, Int(RelaySetup.wait / RelaySetup.every) + 1)
        awake = true; Cloud.asked = []
        await finish(slow) { $0.askAgain() }
        XCTAssertEqual(slow.phase, .done("https://lunalyr-relay.listen-old.workers.dev")); XCTAssertEqual(kept.count, 1)
        XCTAssertEqual(Cloud.asked.map(\.url.path), ["/health"])
    }

    /// One way in, from wherever Set up… stands.
    func testSetUpOpensTheWindow() {
        var opened = 0
        let navigation = LunalyrNavigation(presentSettings: {}, presentOnboarding: {}, onboardingIsVisible: { false }, bringOnboardingForward: {}, openURL: { _ in }, presentRelaySetup: { opened += 1 })
        navigation.openRelaySetup()
        XCTAssertEqual(opened, 1)
    }
}
