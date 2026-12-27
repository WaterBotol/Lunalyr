import Foundation

/// Which onboarding someone has been through. When onboarding changes enough
/// that everyone who updates should see it, `current` goes up by one, and
/// the next launch after the update shows it once (as from Show Welcome
/// Again… in Settings: finishing just closes).
///
///     OnboardingRevision.decide(hasOnboarded: true, seen: 0)   // .afterUpdate
///
/// A fresh install has the first run instead, which records `current`.
enum OnboardingRevision {
    /// 2: the 2.3 onboarding (permissions for sound, Karaoke, the new looks).
    /// 1 is everything before, which recorded nothing.
    /// 3: learning tunes while listening, which is on unless turned off, so
    /// everyone who updates is told and can. (The shorter welcome made after
    /// 2.5.0 stays at 3: it asks nothing new.)
    static let current = 3
    static let key = "custom.onboarding.revision"

    enum Decision: Equatable {
        /// No onboarding yet: the first run.
        case firstRun
        /// Onboarded on an older revision: show it once, then remember.
        case afterUpdate
        case nothing
    }

    /// - Parameters:
    ///   - hasOnboarded: read at launch, before onboarding runs.
    ///   - seen: the revision last finished; 0 when none was recorded.
    static func decide(hasOnboarded: Bool, seen: Int, current: Int = current) -> Decision {
        guard hasOnboarded else { return .firstRun }
        return seen < current ? .afterUpdate : .nothing
    }

    static func seen(in defaults: UserDefaults) -> Int { defaults.integer(forKey: key) }

    /// Onboarding finished or closed (either run): it isn't shown again
    /// until the next revision.
    static func markSeen(in defaults: UserDefaults, current: Int = current) {
        if defaults.integer(forKey: key) < current { defaults.set(current, forKey: key) }
    }
}
