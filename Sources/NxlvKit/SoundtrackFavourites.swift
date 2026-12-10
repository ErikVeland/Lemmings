import Foundation

/// Community favourites weight the Adaptive DJ shuffle. A weight above 1 makes a
/// composition or a version come up sooner; below 1 makes it come up later.
/// Every playable track stays in the mix.
///
/// Source: Lemmings Forums, "Favorite music from any version of Lemmings?"
/// https://www.lemmingsforums.net/index.php?topic=7592.0 (September 2026).
/// Numbered tracks in that thread use the Amiga rotation in `LevelMusicSelection.classic`.
public enum SoundtrackFavourites {
    /// Composition weights, by catalogue track ID.
    public static let trackWeights: [String: Double] = [
        // Named by three or more posters.
        "classic.tim1": 3,               // Rotation 13; Amiga and PC Engine versions praised.
        "ohno.tune1": 3,                 // "Very Cute": named by three posters.
        "lemmings2.outdoor": 3,          // Opening post and the MT-32 post.
        // Named as a top favourite.
        "classic.lemming1": 2.5,         // Rotation 2.
        "classic.lemming2": 2.5,         // Rotation 4.
        "classic.lemming3": 2.5,         // Rotation 10.
        "lemmings2.medieval": 2.5,       // Includes the AmiGamer remix.
        // Named once or as a secondary favourite.
        "classic.tim5": 2,               // Rotation 7.
        "classic.tim6": 2,               // Rotation 9.
        "classic.tim9": 2,               // Master System "London Bridge".
        "classic.tim10": 2,              // "Forest Green".
        "classic.tenlemmings": 2,        // "Ten Green Bottles".
        "classic.mountain": 1.5,         // Two posters like it; one ranks it low.
        "classic.master-system-levels-13-30": 2,
        "ohno.tune3": 2,                 // "Patronizingly Happy".
        "ohno.tune5": 1.5,               // Oh No "track 5".
        "lemmings3.classic3": 2,         // Chronicles "Classic 3".
        // Ranked low.
        "classic.doggie": 0.5,           // Rotation 8.
        "ohno.tune2": 0.5,               // The one Oh No tune a poster disliked.
    ]

    /// Version weights, by track ID and then port, or `port:remix` for a remix.
    public static let versionWeights: [String: [String: Double]] = [
        "classic.cancan": ["arcade": 3],
        "classic.mountain": ["master-system": 3],
        "classic.tim9": ["master-system": 2],
        "classic.tim1": ["amiga": 1.5],
        "ohno.tune1": ["dos-opl2": 1.5],
        "ohno.tune3": ["dos-opl2": 1.5],
        "lemmings2.medieval": ["amiga:amigamer": 3],
    ]

    public static func weight(trackID: String) -> Double {
        trackWeights[trackID] ?? 1
    }

    public static func weight(trackID: String, variant: SoundtrackCatalogue.Variant) -> Double {
        guard let ports = versionWeights[trackID] else { return 1 }
        return ports[variant.port + ":" + variant.remix] ?? (variant.remix == "original" ? ports[variant.port] : nil) ?? 1
    }

    /// Weighted random order without replacement (Efraimidis–Spirakis).
    /// Higher weights tend to come first; every item keeps a chance at any position.
    public static func weightedOrder<Item, Generator: RandomNumberGenerator>(
        _ items: [Item], weight: (Item) -> Double, using generator: inout Generator
    ) -> [Item] {
        items.map { item -> (key: Double, item: Item) in
            let u = Double.random(in: Double.leastNonzeroMagnitude..<1, using: &generator)
            return (-log(u) / max(weight(item), 0.01), item)
        }.sorted { $0.key < $1.key }.map(\.item)
    }
}
