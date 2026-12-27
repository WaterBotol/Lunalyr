import XCTest
@testable import VersoCustom

/// Every setting stays reachable through a redesign: each stored key is
/// catalogued (or deliberately left out), each catalogued setting's page is
/// in the sidebar, and searching for a setting by its label finds it.
/// Touches no defaults and no network.
final class SettingsReachabilityTests: XCTestCase {
    // MARK: Keys

    func testEveryCustomKeyInTheSourcesIsCataloguedOrExcluded() {
        let source = Set(SourceKeys.sourceCustomKeys)
        let catalogued = SettingsCatalogue.keys.filter { $0.hasPrefix("custom.") }
        let excluded = Set(SettingsCatalogue.excludedKeys.keys.filter { $0.hasPrefix("custom.") })
        let known = catalogued.union(excluded)
        XCTAssertEqual(source.subtracting(known).sorted(), [],
                       "Keys in the sources with no catalogue entry: add one, or exclude them with a reason")
        XCTAssertEqual(known.subtracting(source).sorted(), [],
                       "Catalogued keys the sources no longer name (rerun Scripts/settings-keys.sh)")
    }

    func testEveryPlainSettingsKeyIsCataloguedOrExcluded() {
        let source = Set(SourceKeys.sourcePlainKeys)
        let catalogued = SettingsCatalogue.keys.filter { !$0.hasPrefix("custom.") }
        let excluded = Set(SettingsCatalogue.excludedKeys.keys.filter { !$0.hasPrefix("custom.") })
        XCTAssertEqual(source.subtracting(catalogued.union(excluded)).sorted(), [])
        XCTAssertEqual(catalogued.union(excluded).subtracting(source).sorted(), [])
    }

    func testExcludedKeysAreNotAlsoCatalogued() {
        let both = SettingsCatalogue.keys.intersection(SettingsCatalogue.excludedKeys.keys)
        XCTAssertEqual(both.sorted(), [])
        for (key, reason) in SettingsCatalogue.excludedKeys {
            XCTAssertFalse(reason.isEmpty, "\(key) needs a reason")
        }
    }

    func testEveryEntryStoresSomethingOrActs() {
        for entry in SettingsCatalogue.all where entry.kind != .action && entry.kind != .textField {
            XCTAssertTrue(!entry.keys.isEmpty || entry.store != nil, "\(entry.id) names no key or store")
        }
    }

    // MARK: Pages

    func testEveryEntryIsOnAPageTheSidebarShows() {
        let sidebar = Set(SettingsPage.Group.allCases.flatMap(\.pages))
        XCTAssertEqual(sidebar, Set(SettingsPage.allCases), "every page is in a sidebar group")
        for entry in SettingsCatalogue.all {
            XCTAssertTrue(sidebar.contains(entry.page), "\(entry.id) is on a page the sidebar doesn't show")
        }
    }

    func testEveryPageHasEntries() {
        for page in SettingsPage.allCases {
            XCTAssertFalse(SettingsCatalogue.entries(on: page).isEmpty, "\(page.title) has no catalogued settings")
        }
        XCTAssertGreaterThan(SettingsCatalogue.all.count, 150)
    }

    /// The approved layout: a few settings, each where it now lives.
    func testSettingsSitOnTheirNewPages() {
        func page(_ label: String) -> Set<SettingsPage> {
            Set(SettingsCatalogue.all.filter { $0.label == label }.map(\.page))
        }
        XCTAssertEqual(page("Automatic text backing"), [.typography])
        XCTAssertEqual(page("Shade behind lyrics"), [.typography])
        XCTAssertEqual(page("Entrance"), [.animation])
        XCTAssertEqual(page("Show typing dots during instrumental breaks"), [.animation])
        XCTAssertEqual(page("Break style"), [], "gone with the orbs")
        XCTAssertEqual(page("Hide lyrics"), [.general])
        XCTAssertEqual(page("Player"), [.general])
        XCTAssertEqual(page("Show player on hover"), [.general])
        XCTAssertEqual(page(DesktopInteractionRows.playerStyleTitle), [.general])
        XCTAssertEqual(page(DesktopInteractionRows.hideMenuBarTitle), [.general])
        XCTAssertEqual(page("View Bundled Licences"), [.general])
        XCTAssertEqual(page("Copy Audio Diagnostics"), [.performance])
        XCTAssertEqual(page("Capture method"), [.wallpaper])
        XCTAssertEqual(page("Let friends listen along"), [.share])
        XCTAssertEqual(SettingsCatalogue.all.first { $0.label == "Let friends listen along" }?.section, "Listen along")
        XCTAssertEqual(SettingsCatalogue.all.first { $0.label == "Darkening" }?.section, "Visualiser")
    }

    // MARK: Search

    func testSearchingAnEntrysLabelFindsItsPageAndTheEntry() {
        for entry in SettingsCatalogue.all {
            for query in [entry.label, entry.label.lowercased()] {
                XCTAssertTrue(entry.page.matches(query), "“\(query)” doesn't find \(entry.page.title)")
                XCTAssertTrue(SettingsCatalogue.search(query).contains(entry), "“\(query)” doesn't find \(entry.id)")
            }
        }
    }

    func testSearchingAKeywordFindsTheEntry() {
        for entry in SettingsCatalogue.all {
            for keyword in entry.keywords {
                XCTAssertTrue(SettingsCatalogue.search(keyword).contains(entry), "“\(keyword)” doesn't find \(entry.id)")
                XCTAssertTrue(entry.page.matches(keyword), "“\(keyword)” doesn't find \(entry.page.title)")
            }
        }
    }

    func testSearchStillFindsWhatItFoundBefore() {
        // The page titles and search terms alone, as before the catalogue.
        for page in SettingsPage.allCases {
            XCTAssertTrue(page.matches(""))
            XCTAssertTrue(page.matches(page.title))
            for term in page.searchTerms { XCTAssertTrue(page.matches(term), "\(page.title): \(term)") }
        }
        XCTAssertTrue(SettingsPage.general.matches("lyric card"))
        XCTAssertFalse(SettingsPage.allCases.contains { $0.matches("zzqx") })
        XCTAssertEqual(SettingsCatalogue.search(""), [])
        XCTAssertEqual(SettingsCatalogue.search("zzqx"), [])
    }

    func testSearchAddsSettingsThePageTermsMissed() {
        // Words only a setting's label carries now find its page.
        XCTAssertTrue(SettingsPage.typography.matches("backing vocals"))
        XCTAssertTrue(SettingsPage.lyrics.matches("global offset"))
        XCTAssertTrue(SettingsPage.general.matches("show player on hover"))
        XCTAssertTrue(SettingsPage.share.matches("listen along"))
        XCTAssertTrue(SettingsPage.typography.matches("text backing"))
        XCTAssertTrue(SettingsPage.animation.matches("preview lead"))
        XCTAssertTrue(SettingsPage.performance.matches("copy audio diagnostics"))
        XCTAssertTrue(SettingsPage.general.matches("view bundled licences"))
        XCTAssertTrue(SettingsPage.general.matches("allow access"))
        // Case, accents and curly quotes don't matter.
        XCTAssertTrue(SettingsPage.share.matches("WHAT I’M LISTENING"))
        XCTAssertEqual(SettingsCatalogue.search("darkening").first?.label, "Darkening")
    }

    func testSearchPutsLabelMatchesFirst() {
        let results = SettingsCatalogue.search("shade")
        let labelled = results.prefix { SettingsCatalogue.fold($0.label).contains("shade") }
        XCTAssertFalse(labelled.isEmpty)
        XCTAssertTrue(results.dropFirst(labelled.count).allSatisfy { !SettingsCatalogue.fold($0.label).contains("shade") })
    }

    // MARK: Labels

    func testLabelsAreUniquePerPage() {
        for page in SettingsPage.allCases {
            let labels = SettingsCatalogue.entries(on: page).map { SettingsCatalogue.fold($0.label) }
            let repeated = Dictionary(grouping: labels, by: { $0 }).filter { $0.value.count > 1 }.keys
            XCTAssertEqual(repeated.sorted(), [], "\(page.title) repeats labels")
        }
    }

    func testLabelsHaveNoTrailingPeriodOrStraySpace() {
        for entry in SettingsCatalogue.all {
            XCTAssertFalse(entry.label.hasSuffix("."), entry.id)
            XCTAssertEqual(entry.label, entry.label.trimmingCharacters(in: .whitespacesAndNewlines), entry.id)
            XCTAssertFalse(entry.section.isEmpty, entry.id)
            for keyword in entry.keywords { XCTAssertEqual(keyword, keyword.lowercased(), "\(entry.id): \(keyword)") }
        }
    }

    /// Sentence case: a capital first letter, and later words lowercase
    /// unless a name or an acronym. Buttons (actions) use title case, as
    /// macOS buttons do; names (a lyric source, an entrance) are as named.
    func testLabelsAreSentenceCase() {
        for entry in SettingsCatalogue.all where !entry.labelIsName {
            let words = entry.label.split(separator: " ").map(String.init)
            guard let first = words.first?.first else { return XCTFail("\(entry.id) has no label") }
            XCTAssertTrue(first.isUppercase || first.isNumber, "\(entry.id) starts in lowercase")
            guard entry.kind != .action else { continue }
            for word in words.dropFirst() {
                let bare = word.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.symbols))
                XCTAssertTrue(Self.allowedInSentence(bare), "\(entry.id): “\(bare)” is capitalised")
            }
        }
    }

    private static let names: Set<String> = [
        "Discord", "YouTube", "Google", "Fonts", "Lunalyr", "Editorial", "Mac", "macOS", "Low", "Power", "Mode",
        "Play", "Get", "Join", "Swinsian", "I’m", "I'm", "AirPlay", "Book",
    ]

    private static func allowedInSentence(_ word: String) -> Bool {
        guard word.contains(where: \.isUppercase) else { return true }
        if names.contains(word) { return true }
        let letters = word.filter(\.isLetter)
        return letters.count > 1 && letters.allSatisfy(\.isUppercase)
    }

    // MARK: Agreement with main-actor sources

    @MainActor
    func testGeneratedRowsAgreeWithTheirSources() {
        let shortcutTitles = SettingsCatalogue.entries(on: .general)
            .filter { $0.keys.contains("custom.globalShortcutsOff") }.map(\.label)
        XCTAssertEqual(shortcutTitles, GlobalHotkeys.shortcuts.map(\.action.title))
        XCTAssertTrue(SettingsCatalogue.entries(on: .lyrics).contains { $0.label == LyricTapSyncController.menuTitle })
        XCTAssertTrue(SettingsCatalogue.entries(on: .general).contains { $0.label == LunalyrExtras.Titles.showLyricsAnyway })
    }
}

/// The keys the sources name, from `Scripts/settings-keys.sh`. When a key is
/// added or removed, rerun the script and paste its output here.
private enum SourceKeys {
    static let sourceCustomKeys: [String] = [
        "custom.actionWords.enabled",
        "custom.actionWords.strength",
        "custom.actionWords.words",
        "custom.albumGradientWallpaper",
        "custom.animationRate",
        "custom.artistAliases",
        "custom.artistStyles",
        "custom.audioCaptureConfirmed",
        "custom.audioCaptureMethod",
        "custom.audioReactiveEnabled",
        "custom.audioSensitivity",
        "custom.backingVocalsLayer",
        "custom.creditsLayer",
        "custom.defaults.layoutCuts",
        "custom.defaults.bookDefault2026",
        "custom.defaults.ownersLook2026",
        "custom.defaults.ownerDefaults2026",
        "custom.desktopPlayer.pendingQueuePlaylistIDs",
        "custom.desktopPlayer.player",
        "custom.desktopPlayer.queuePlaylistID",
        "custom.desktopPlayer.timeMode",
        "custom.discordButton",
        "custom.discordCover",
        "custom.discordJoinParty",
        "custom.discordLyric",
        "custom.discordLyricLead",
        "custom.discordPaused",
        "custom.discordPresence",
        "custom.discordProgress",
        "custom.discordSongButton",
        "custom.discordStatusText",
        "custom.displayLyrics",
        "custom.editorialAmount",
        "custom.editorialTypography",
        "custom.entranceSpeed",
        "custom.floating.backdrop",
        "custom.floating.display",
        "custom.floating.fadeUnderPointer",
        "custom.floating.frames",
        "custom.floating.placement",
        "custom.floating.placements",
        "custom.floating.sizes",
        "custom.floating.textSize",
        "custom.floating.titleCard",
        "custom.floating.showsLyrics",
        "custom.floating.titleFrames",
        "custom.floating.titleStart",
        "custom.floatingTitleCentre",
        "custom.floatingTitleEdge",
        "custom.floatingTitleScale",
        "custom.globalShortcutModifiers",
        "custom.globalShortcuts",
        "custom.globalShortcutsOff",
        "custom.globalShortcutsOn",
        "custom.hideLyricsWhileMirroring",
        "custom.installedFontFamily",
        "custom.karaoke",
        "custom.karaoke.background",
        "custom.karaoke.cheerAuto",
        "custom.karaoke.cheerVolume",
        "custom.karaoke.guideHidden",
        "custom.karaoke.hearMics",
        "custom.karaoke.learnTunes",
        "custom.karaoke.look",
        "custom.karaoke.lyricFont",
        "custom.karaoke.micEffects",
        "custom.karaoke.microphone",
        "custom.karaoke.microphones",
        "custom.karaoke.playerBefore",
        "custom.karaoke.ranking",
        "custom.karaoke.scene",
        "custom.karaoke.scoring",
        "custom.karaoke.screen",
        "custom.karaoke.screenDeclined",
        "custom.karaoke.title",
        "custom.karaoke.titleCorner",
        "custom.karaoke.videoFolder",
        "custom.karaokeControlsWindow",
        "custom.libraryVideoFraming",
        "custom.listenRelayURL",
        "custom.listenSharesLyrics",
        "custom.listenSharing",
        "custom.look.",
        "custom.lookMonitor",
        "custom.lookSameEverywhere",
        "custom.looks.current",
        "custom.looks.saved",
        "custom.lowPowerVisuals",
        "custom.layoutSpeed",
        "custom.lyricCardAspect",
        "custom.lyricCardBackgroundPath",
        "custom.lyricCardComposition",
        "custom.lyricCardFormats",
        "custom.lyricCardLinesAfter",
        "custom.lyricCardLinesBefore",
        "custom.lyricCardTextScale",
        "custom.lyricCardUseSong",
        "custom.lyricColourCustom",
        "custom.lyricColourMode",
        "custom.lyricColourPastel",
        "custom.lyricColourSpeed",
        "custom.lyricColourStrength",
        "custom.lyricHighlightCustom",
        "custom.lyricHighlightMode",
        "custom.lyricMatchMode",
        "custom.lyricMix",
        "custom.lyricOffset",
        "custom.lyricSourceOrder",
        "custom.lyricSources",
        "custom.lyricSourcesSeen",
        "custom.lyricSourcesSeenAMLL",
        "custom.lyricSourcesSeenMusixmatch",
        "custom.lyricStyle.",
        "custom.lyricsHidden",
        "custom.lyricsSurface",
        "custom.machineTranslation",
        "custom.machineTranslationTarget",
        "custom.menuBarHiddenOnBareDesktop",
        "custom.edgeLight",
        "custom.menuBarLyric",
        "custom.menuBarLyricLength",
        "custom.menuBarShade",
        "custom.messageCards",
        "custom.musicVideoAutoOffsets",
        "custom.musicVideoBlur",
        "custom.musicVideoCache",
        "custom.musicVideoDim",
        "custom.musicVideoDisplays",
        "custom.musicVideoFallback",
        "custom.musicVideoFraming",
        "custom.musicVideoLinks",
        "custom.musicVideoOffsetVideos",
        "custom.musicVideoOffsets",
        "custom.musicVideoOnline",
        "custom.musicVideoOpening",
        "custom.musicVideoStill",
        "custom.nextWordPreviewByStyle",
        "custom.nextWordPreviewLead",
        "custom.openingTitle",
        "custom.openingTitleAlbumColour",
        "custom.openingTitleAlways",
        "custom.openingTitleArtistColour",
        "custom.openingTitleCover",
        "custom.openingTitleCustomColours",
        "custom.openingTitleLeft",
        "custom.openingTitleLift",
        "custom.openingTitleScale",
        "custom.openingTitleStrength",
        "custom.openingTitleStyle",
        "custom.openingTitleTitleColour",
        "custom.opensOnTitle",
        "custom.pauseWhenCovered",
        "custom.player",
        "custom.player.localPlayers",
        "custom.player.lookAhead",
        "custom.player.systemNowPlaying",
        "custom.player.webPlayers",
        "custom.playerStyle",
        "custom.preferWordTimedLRCLIB",
        "custom.preferWordTiming",
        "custom.randomizeLyricFonts",
        "custom.repairQQGaps",
        "custom.romanizationDisplay",
        "custom.romanizationLanguage",
        "custom.romanizationSaved",
        "custom.romanizationTones",
        "custom.rotateLayoutCounts",
        "custom.rotateLayouts",
        "custom.rotateLayoutsCursor",
        "custom.screenAudioPermissionDeclined",
        "custom.settingsLargePreview",
        "custom.settingsLookTab",
        "custom.settingsPage",
        "custom.settingsPlace",
        "custom.settingsShowsPreview",
        "custom.settingsStyle",
        "custom.settingsStyleChosen",
        "custom.settingsWindow",
        "custom.showControlsOnHover",
        "custom.showInterludes",
        "custom.showTranslations",
        "custom.songGenres",
        "custom.songOffsets",
        "custom.starTrailsColours",
        "custom.styleMemory.artists",
        "custom.styleMemory.enabled",
        "custom.styleMemory.songs",
        "custom.textBacking",
        "custom.textBackingAutomatic",
        "custom.titlePerMonitor",
        "custom.translationPlacement",
        "custom.updates.adoptedDailyChecks",
        "custom.visualizerHeavyScenesOnMainDisplay",
        "custom.visualizerPunch",
        "custom.visualizerStyle",
        "custom.wallpaperName",
        "custom.wallpaperPath",
        "custom.wallpaperPaused",
        "custom.wallpaperPlacement",
        "custom.whatsNew.announced",
        "custom.wallpaperOnly", "custom.wallpaperOnly.colours", "custom.wallpaperOnly.frameRate", "custom.wallpaperOnly.hearsMusic",
        "custom.wallpaperOnly.skippedLyrics", "custom.whatsNew.seen",
        "custom.wordArrivalByStyle",
        "custom.wordEntranceMix",
        "custom.wordRevealByStyle",
        "custom.wordSymbols.enabled",
        "custom.wordSymbols.words",
    ]
    static let sourcePlainKeys: [String] = [
        "backgroundMode",
        "constellationLinkOpacity",
        "constellationSpread",
        "echoStrength",
        "effectSpeed",
        "fontChoice",
        "googleFontFamily",
        "hasOnboarded",
        "lyricComposition",
        "lyricScale",
        "motionBlur",
        "motionExclusions",
        "motionPlacement",
        "noLyrics",
        "onBattery",
        "patternOpacity",
        "patternStyle",
        "respectLowPower",
        "scrimStrength",
        "shaderStyle",
        "useMotionArtwork",
        "vividness",
    ]
}
