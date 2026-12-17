import LemmingsMobileCore
import NxlvKit

enum MobileLevelDestination: Equatable {
    case level(Int), chooseLevel, journey, browseGames, home

    var title: String {
        switch self {
        case .level: L10n.text("NEXT LEVEL")
        case .chooseLevel: L10n.text("Choose level")
        case .journey: L10n.text("Back to journey")
        case .browseGames: L10n.text("Browse games")
        case .home: L10n.text("Main menu")
        }
    }

    func turnTitle(_ label: String) -> String {
        if case .level = self { return label }
        return title
    }
}

struct MobileLevelDestinations {
    let packs: [[MobileLevelSummary]]
    let unavailable: Set<Int>
    let sequelNext: ((Int) -> Int?)?

    init(packs: [[MobileLevelSummary]], unavailable: Set<Int>, sequelNext: ((Int) -> Int?)? = nil) {
        self.packs = packs
        self.unavailable = unavailable
        self.sequelNext = sequelNext
    }

    init(_ library: (any MobileGameLibrary)?) {
        let neo = library as? NeoLemmixMobileLibrary
        let fan = library as? SequelFanMobileLibrary
        self.init(packs: neo?.cataloguePacks ?? [library?.levels ?? []],
                  unavailable: neo?.unavailableIndices ?? fan?.unavailableIndices ?? [],
                  sequelNext: fan.map { pack in { pack.nextLevel(after: $0) } })
    }

    func previews(_ levels: [MobileLevelSummary]) -> [MobileLevelSummary] {
        unavailable.isEmpty ? levels : levels.filter { !unavailable.contains($0.index) }
    }

    func following(_ index: Int, terminal: MobileLevelDestination) -> MobileLevelDestination {
        if let sequelNext { return sequelNext(index).map(MobileLevelDestination.level) ?? terminal }
        for pack in packs {
            guard let position = pack.firstIndex(where: { $0.index == index }) else { continue }
            guard pack.indices.contains(position + 1) else { return terminal }
            let next = pack[position + 1].index
            return unavailable.contains(next) ? .chooseLevel : .level(next)
        }
        return terminal
    }
}
