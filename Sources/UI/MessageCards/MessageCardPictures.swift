import AppKit
import MapKit

/// The cards' pictures. Photographs ship with the app; views from above come
/// from Apple Maps while the song plays (only a camera position is asked
/// for), and are kept in memory for the rest of the run. A picture that isn't
/// here in time leaves an ordinary bubble.
@MainActor
final class MessageCardPictures {
    static let shared = MessageCardPictures()

    /// One Apple Maps picture.
    struct Aerial: Hashable {
        var latitude, longitude, distance, pitch, heading: Double
        var width = 1_140, height = 486

        /// Bondi Beach, the Great Ocean Road, and Heathrow. `DriveArt.road`
        /// is traced on the second: they go together.
        static let sea = Aerial(latitude: -33.8915, longitude: 151.2790, distance: 900, pitch: 55, heading: 200)
        static let road = Aerial(latitude: -38.6640, longitude: 143.1035, distance: 900, pitch: 68, heading: 120)
        static let flight = Aerial(latitude: 51.4710, longitude: -0.4870, distance: 900, pitch: 60, heading: 270)

        init(latitude: Double, longitude: Double, distance: Double, pitch: Double, heading: Double) {
            self.latitude = latitude; self.longitude = longitude
            self.distance = distance; self.pitch = pitch; self.heading = heading
        }

        init(_ place: MessagePlace) {
            self.init(latitude: place.latitude, longitude: place.longitude, distance: place.distance,
                      pitch: place.pitch, heading: place.heading)
            width = 1_200
            height = 800
        }
    }

    enum Picture: Hashable {
        case aerial(Aerial)
        case photo(String)
    }

    /// What a card needs before it can be shown; nil for one that is all drawn.
    static func picture(for kind: MessageCard.Kind) -> Picture? {
        switch kind {
        case .place(let place): return .aerial(Aerial(place))
        case .sea: return .aerial(.sea)
        case .drive: return .aerial(.road)
        case .flight: return .aerial(.flight)
        case .moon: return .photo("CardMoon")
        case .snow: return .photo("CardSnow")
        case .fire: return .photo("CardFire")
        case .birthday: return .photo("CardBirthday")
        case .rain, .time, .call, .day, .heart, .money: return nil
        }
    }

    private var images: [Picture: NSImage] = [:]
    private var order: [Picture] = []
    private var loading: Set<Picture> = []
    private var failed: [Picture: Date] = [:]
    /// Asks Apple Maps; tests hand in their own.
    var snapshot: (Aerial) async -> NSImage? = MessageCardPictures.fromMaps
    /// Pictures kept at once, the latest drawn: more than a long chat shows
    /// with those fetched ahead.
    static let kept = 12
    /// Offline: not asked again for this long (s).
    static let retry = 60.0

    /// The picture, for drawing: one on screen is the last to go.
    func image(_ picture: Picture) -> NSImage? {
        guard let image = images[picture] else { return nil }
        if order.last != picture {
            order.removeAll { $0 == picture }
            order.append(picture)
        }
        return image
    }

    func ready(_ card: MessageCard) -> Bool {
        Self.picture(for: card.kind).map { images[$0] != nil } ?? true
    }

    /// Starts loading what these cards need.
    func prepare(_ cards: [MessageCard]) {
        for picture in cards.compactMap({ Self.picture(for: $0.kind) }) { load(picture) }
    }

    private func load(_ picture: Picture) {
        guard images[picture] == nil, !loading.contains(picture),
              failed[picture].map({ Date().timeIntervalSince($0) > Self.retry }) ?? true else { return }
        loading.insert(picture)
        Task {
            let image: NSImage?
            switch picture {
            case .aerial(let aerial): image = await snapshot(aerial)
            case .photo(let name): image = Self.photo(name)
            }
            loading.remove(picture)
            if let image { keep(image, as: picture) } else { failed[picture] = Date() }
        }
    }

    func keep(_ image: NSImage, as picture: Picture) {
        images[picture] = image
        order.removeAll { $0 == picture }
        order.append(picture)
        while order.count > Self.kept { images[order.removeFirst()] = nil }
    }

    private static func photo(_ name: String) -> NSImage? {
        Bundle.main.url(forResource: name, withExtension: "jpg").flatMap(NSImage.init(contentsOf:))
    }

    private static func fromMaps(_ aerial: Aerial) async -> NSImage? {
        // The test host never goes online.
        guard NSClassFromString("XCTestCase") == nil else { return nil }
        return await snapshotFromMaps(aerial)
    }

    static func snapshotFromMaps(_ aerial: Aerial) async -> NSImage? {
        let options = MKMapSnapshotter.Options()
        options.camera = MKMapCamera(lookingAtCenter: CLLocationCoordinate2D(latitude: aerial.latitude, longitude: aerial.longitude),
                                     fromDistance: aerial.distance, pitch: CGFloat(aerial.pitch), heading: aerial.heading)
        options.size = CGSize(width: aerial.width, height: aerial.height)
        options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        return try? await MKMapSnapshotter(options: options).start().image
    }
}
