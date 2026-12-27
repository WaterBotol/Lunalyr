import AppKit
import SwiftUI

// MARK: - Set up listen along
//
// One small window: get a key from Cloudflare, paste it, and the relay is put
// on their account (`RelaySetup`). The way by hand is still in relay/README.md.

@MainActor
struct RelaySetupView: View {
    @ObservedObject var setup: RelaySetup
    var close: () -> Void = {}
    @Environment(\.lunalyrModels) private var models
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var typing: Bool

    static let width: CGFloat = 500

    enum Copy {
        static let about = "Listen along passes the song you’re playing to your friends through a small server of your own, called a relay. It runs on a free Cloudflare account, and Lunalyr can put it there for you."
        static let update = "This puts the newest version of the relay on your Cloudflare account. The address stays the same."
        static let getKey = "Get a key from Cloudflare"
        static let getKeyNote = "Sign in, or make a free account. On the page that opens, click Continue to summary, then Create token. The long code it shows is the key: copy it."
        static let paste = "Paste the key"
        static let promise = "The key goes only to Cloudflare. Lunalyr uses it once and never saves it."
        static let done = "It’s filled in as your relay. Turn on Let friends listen along when you want to share what you’re playing."
        static let after = "You can delete the key on Cloudflare now."
        static let remove = "To remove the relay later, open Workers & Pages on Cloudflare, click lunalyr-relay, then Settings, then Delete."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.system(size: 20, weight: .bold)).foregroundStyle(Color.studio(.ink)).accessibilityAddTraits(.isHeader)
            content
        }
        .padding(.horizontal, 26).padding(.top, 12).padding(.bottom, 22)
        .frame(width: Self.width, alignment: .topLeading)
        .background(Color.studio(.window))
        .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.quick, reduceMotion: reduceMotion), value: setup.phase)
    }

    private var title: String {
        if case .done = setup.phase { return setup.updates ? "Your relay is up to date" : "Your relay is ready" }
        return setup.updates ? "Update your relay" : "Set up listen along"
    }

    @ViewBuilder private var content: some View {
        switch setup.phase {
        case .asking: asking(nil)
        case .failed(let problem, .key): asking(problem)
        case .choosing(let accounts): choosing(accounts)
        case .working(let step): steps(at: step, problem: nil); foot { Button("Cancel") { close() }.buttonStyle(SimpleButtonStyle()) }
        case .failed(let problem, let step): stuck(problem, at: step)
        case .done(let address): done(address)
        }
    }

    // MARK: The key

    @ViewBuilder private func asking(_ problem: RelaySetupProblem?) -> some View {
        words(setup.updates ? Copy.update : Copy.about)
        SimpleCard {
            SimpleRow(title: Copy.getKey, note: Copy.getKeyNote) {
                Button("Open Cloudflare") { models.resolved.navigation.openURL(RelayCloud.keyPage) }.buttonStyle(SimpleButtonStyle())
            }
            VStack(alignment: .leading, spacing: 7) {
                Text(Copy.paste).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.studio(.ink)).accessibilityHidden(true)
                SecureField(Copy.paste, text: $setup.key, prompt: Text("Key"))
                    .labelsHidden().textFieldStyle(.roundedBorder).focused($typing)
                    .onSubmit { if setup.canStart { setup.start() } }
                    .accessibilityLabel(Copy.paste)
                if let problem { warning(problem) }
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
        }
        caption(Copy.promise)
        foot {
            Button("Cancel") { close() }.buttonStyle(SimpleButtonStyle()).keyboardShortcut(.cancelAction)
            Button(setup.updates ? "Update" : "Set up") { setup.start() }.buttonStyle(SimpleButtonStyle(main: true)).disabled(!setup.canStart).keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder private func choosing(_ accounts: [RelayCloud.Account]) -> some View {
        words("This key works for more than one Cloudflare account. Which one should have the relay?")
        SimpleCard {
            ForEach(Array(accounts.enumerated()), id: \.element.id) { index, account in
                SimpleRow(title: account.name, last: index == accounts.count - 1) {
                    Button("Choose") { setup.start(on: account) }.buttonStyle(SimpleButtonStyle()).accessibilityLabel("Choose \(account.name)")
                }
            }
        }
        foot { Button("Cancel") { close() }.buttonStyle(SimpleButtonStyle()).keyboardShortcut(.cancelAction) }
    }

    // MARK: Under way

    @ViewBuilder private func steps(at now: RelaySetup.Step, problem: RelaySetupProblem?) -> some View {
        SimpleCard {
            ForEach(RelaySetup.Step.allCases) { step in
                HStack(spacing: 11) {
                    mark(step, now: now, failed: problem != nil).frame(width: 18, height: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.studio(step.rawValue <= now.rawValue ? .ink : .ink2))
                        if step == .answer, step == now, problem == nil { caption("The first time, this can take a minute or two.") }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 42)
                .accessibilityElement(children: .combine)
                .accessibilityValue(step.rawValue < now.rawValue ? "Done" : step == now ? (problem == nil ? "Under way" : "Stopped") : "")
            }
        }
    }

    @ViewBuilder private func mark(_ step: RelaySetup.Step, now: RelaySetup.Step, failed: Bool) -> some View {
        if step.rawValue < now.rawValue {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 15)).foregroundStyle(Color.studio(.accent))
        } else if step == now {
            if failed { Image(systemName: "exclamationmark.circle.fill").font(.system(size: 15)).foregroundStyle(Color.orange) } else { ProgressView().controlSize(.small) }
        } else {
            Circle().strokeBorder(Color.studio(.ink2).opacity(0.5), lineWidth: 1.2).frame(width: 14, height: 14)
        }
    }

    @ViewBuilder private func stuck(_ problem: RelaySetupProblem, at step: RelaySetup.Step) -> some View {
        steps(at: step, problem: problem)
        warning(problem)
        foot {
            Button("Close") { close() }.buttonStyle(SimpleButtonStyle()).keyboardShortcut(.cancelAction)
            if problem == .silent {
                Button("Ask again") { setup.askAgain() }.buttonStyle(SimpleButtonStyle(main: true)).keyboardShortcut(.defaultAction)
            } else {
                Button("Try again") { setup.start() }.buttonStyle(SimpleButtonStyle(main: true)).disabled(!setup.canStart).keyboardShortcut(.defaultAction)
            }
        }
    }

    // MARK: Done

    @ViewBuilder private func done(_ address: String) -> some View {
        words(setup.updates ? "Friends can listen along as before." : Copy.done)
        SimpleCard {
            SimpleRow(title: "Its address", note: address) {
                Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(address, forType: .string) }.buttonStyle(SimpleButtonStyle())
            }
            SimpleRow(title: Copy.after, note: "The relay doesn’t need it.", last: true) {
                Button("Open Cloudflare") { models.resolved.navigation.openURL(RelayCloud.keysPage) }.buttonStyle(SimpleButtonStyle())
            }
        }
        caption(Copy.remove)
        foot { Button("Done") { close() }.buttonStyle(SimpleButtonStyle(main: true)).keyboardShortcut(.defaultAction) }
    }

    // MARK: Pieces

    private func words(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).lineSpacing(2).foregroundStyle(Color.studio(.ink2)).fixedSize(horizontal: false, vertical: true)
    }
    private func caption(_ text: String) -> some View {
        Text(text).font(LunalyrDesign.Studio.TypeScale.caption).foregroundStyle(Color.studio(.ink2)).fixedSize(horizontal: false, vertical: true)
    }
    private func warning(_ problem: RelaySetupProblem) -> some View {
        Label { Text(problem.message).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.orange) }
            .font(.system(size: 12)).foregroundStyle(Color.studio(.ink)).accessibilityElement(children: .combine)
    }
    private func foot(@ViewBuilder _ buttons: () -> some View) -> some View {
        HStack(spacing: 8) { Spacer(minLength: 0); buttons() }.padding(.top, 2)
    }
}

/// The relay's window. A regular app while it is up, as with the guide.
@MainActor
final class RelaySetupWindowController: NSObject, NSWindowDelegate {
    static let shared = RelaySetupWindowController()

    static let title = "Set Up Listen Along"
    static let styleMask: NSWindow.StyleMask = [.titled, .closable, .fullSizeContentView]

    static func configure(_ window: NSWindow) {
        window.title = title
        window.styleMask = styleMask
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = .windowBackgroundColor
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
    }

    private var window: NSWindow?
    private var setup: RelaySetup?

    func show(models: LunalyrModels? = nil) {
        guard !AppRuntime.isUnitTesting else { return }
        NSApp.setActivationPolicy(.regular)
        if window == nil { make(models: models ?? .live) }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func make(models: LunalyrModels) {
        let extras = models.extras
        let setup = RelaySetup(current: extras.listenRelayURL) { extras.listenRelayURL = $0 }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: RelaySetupView.width, height: 380), styleMask: Self.styleMask, backing: .buffered, defer: false)
        Self.configure(window)
        let controller = NSHostingController(rootView: RelaySetupView(setup: setup, close: { [weak window] in window?.close() }).lunalyrModels(models))
        // As tall as what it says.
        controller.sizingOptions = [.preferredContentSize]
        window.contentViewController = controller
        window.center()
        window.delegate = self
        self.setup = setup
        self.window = window
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, closing === window else { return }
        // Nothing goes on behind a closed window, and the key goes with it.
        setup?.stop()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window === closing, !closing.isVisible else { return }
            closing.contentViewController = nil
            self.window = nil
            self.setup = nil
            let others = NSApp.windows.filter { $0 !== closing }.map {
                GuideWindowController.OpenWindow(visible: $0.isVisible, titled: $0.styleMask.contains(.titled), panel: $0 is NSPanel)
            }
            if GuideWindowController.returnsToMenuBar(others: others) { NSApp.setActivationPolicy(.accessory) }
        }
    }
}
