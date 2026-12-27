import SwiftUI
@testable import VersoCustom

/// The window that sets up the listen-along relay, in each of its states.
@MainActor
extension UISnapshotCatalogue {
    static var relaySetup: [UISnapshotCase] {
        let accounts = [RelayCloud.Account(id: "a", name: "Lunar Tides"), RelayCloud.Account(id: "b", name: "Night Bloom Records")]
        let address = "https://lunalyr-relay.listen-k3f9x2mq.workers.dev"
        return [
            relay("1-key", "Get a key and paste it", .asking),
            relay("2-key-refused", "Cloudflare didn't accept the key", .failed(.keyRefused, at: .key), key: true),
            relay("3-choosing", "A key for two accounts", .choosing(accounts), key: true),
            relay("4-working", "Putting the relay there", .working(.relay), key: true),
            relay("5-waiting", "Waiting for the new address", .working(.answer)),
            relay("6-email", "The account's email isn't confirmed", .failed(.emailNotConfirmed, at: .relay), key: true),
            relay("7-silent", "The address isn't answering yet", .failed(.silent, at: .answer)),
            relay("8-done", "The relay is there and filled in", .done(address)),
            relay("9-update", "A relay of one's own already: update it", .asking, current: address),
        ]
    }

    private static func relay(_ name: String, _ note: String, _ phase: RelaySetup.Phase, key: Bool = false, current: String = "") -> UISnapshotCase {
        UISnapshotCase("relay/\(name)", note: note, chrome: .window(styleMask: RelaySetupWindowController.styleMask, configure: { RelaySetupWindowController.configure($0) }),
                       size: .onboarding(width: RelaySetupView.width),
                       view: { _ in
                           let setup = RelaySetup(phase: phase, current: current)
                           if key { setup.key = String(repeating: "k", count: 40) }
                           return RelaySetupView(setup: setup)
                       })
    }
}
