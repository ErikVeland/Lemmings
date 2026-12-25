import Foundation

/// Public App Store catalogue; the current product and unreleased apps are omitted.
public struct PortfolioApp: Equatable, Sendable {
    public let id: String
    public let name: String
    public let platforms: String

    public var url: URL { URL(string: "https://apps.apple.com/app/id" + id)! }
    public var label: String { name + " · " + platforms }

    public static let catalogue = [
        Self(id: "6836347807", name: "Ultimate Lemmix", platforms: "iPhone, iPad, Apple TV"),
        Self(id: "6842349614", name: "Ultimate Lemmix AR", platforms: "Apple Vision Pro"),
        Self(id: "6832211854", name: "GenErik DJ", platforms: "iPhone, iPad, Mac"),
        Self(id: "6760696150", name: "Piday", platforms: "iPhone, iPad, Mac"),
        Self(id: "6844592293", name: "Solitaire: Felt or Flight", platforms: "iPhone, iPad, Apple TV"),
        Self(id: "6841451496", name: "No Vacancy: Room 215", platforms: "iPhone, iPad"),
    ]

    public static func others(currentID: String?) -> [Self] {
        catalogue.filter { $0.id != currentID }
    }

    public static func currentID(bundleIdentifier: String? = Bundle.main.bundleIdentifier) -> String? {
        if bundleIdentifier == "academy.glasscode.ultimatelemmix.vision" { return "6842349614" }
        // The direct Ultimate Lemmings edition also belongs to this game family.
        return "6836347807"
    }
}
