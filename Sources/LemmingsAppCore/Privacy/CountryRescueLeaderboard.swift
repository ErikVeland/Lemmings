import Foundation
import NxlvKit

/// Shared localized disclosure, available on demand from the consent and country screens.
public enum RescueSharingPrivacy {
    public static var fullText: String {
        L10n.text("This choice shares anonymous aggregate play and rescue counts, not a personal leaderboard entry. Daily challenge public rankings have their own optional consent and chosen initials. No Apple account or email address is sent.\n\nOptional country totals use your chosen team, not your location. New rescue events send only the rescue amount, optional country code and a fresh random receipt nonce, so an interrupted delivery can be retried without double counting. No name, device ID, game, level, GPS coordinates or IP geolocation is submitted with these rescue events. Network providers process your address during delivery. Country totals are ranked after 100 rescues, not 100 people. Previous rescues are not assigned a country. Choose No country or stop sharing at any time; previous anonymous aggregate contributions cannot be removed individually.")
    }

    public static var countryText: String {
        L10n.text("Optional country totals use your chosen team, not your location. New rescue events send only the rescue amount, optional country code and a fresh random receipt nonce, so an interrupted delivery can be retried without double counting. No name, device ID, game, level, GPS coordinates or IP geolocation is submitted with these rescue events. Network providers process your address during delivery. Country totals are ranked after 100 rescues, not 100 people. Previous rescues are not assigned a country. Choose No country or stop sharing at any time; previous anonymous aggregate contributions cannot be removed individually.")
    }

    public static var paragraphs: [String] {
        fullText.components(separatedBy: "\n\n")
    }

    public static func countryTitle(_ code: String?) -> String {
        L10n.text("Rescue country") + ": " + (code.map { RescueCountry.name($0) } ?? L10n.text("No country"))
    }
}

/// Country is a voluntary team choice, not an inferred location. This fixed
/// ISO 3166-1 alpha-2 list matches the server's public-domain IANA tz table.
public enum RescueCountry {
    private static let legacyCodes = Set("AD AE AF AG AI AL AM AO AQ AR AS AT AU AW AX AZ BA BB BD BE BF BG BH BI BJ BL BM BN BO BQ BR BS BT BV BW BY BZ CA CC CD CF CG CH CI CK CL CM CN CO CR CU CV CW CX CY CZ DE DJ DK DM DO DZ EC EE EG EH ER ES ET FI FJ FK FM FO FR GA GB GD GE GF GG GH GI GL GM GN GP GQ GR GS GT GU GW GY HK HM HN HR HT HU ID IE IL IM IN IO IQ IR IS IT JE JM JO JP KE KG KH KI KM KN KP KR KW KY KZ LA LB LC LI LK LR LS LT LU LV LY MA MC MD ME MF MG MH MK ML MM MN MO MP MQ MR MS MT MU MV MW MX MY MZ NA NC NE NF NG NI NL NO NP NR NU NZ OM PA PE PF PG PH PK PL PM PN PR PS PT PW PY QA RE RO RS RU RW SA SB SC SD SE SG SH SI SJ SK SL SM SN SO SR SS ST SV SX SY SZ TC TD TF TG TH TJ TK TL TM TN TO TR TT TV TW TZ UA UG UM US UY UZ VA VC VE VG VI VN VU WF WS YE YT ZA ZM ZW".split(separator: " ").map(String.init))
    /// Same selectable ISO team catalogue as daily rankings. Historic aggregate
    /// totals stay intact, including prior contributions from excluded teams.
    public static let codes=legacyCodes.subtracting(["IL"])
    static func acceptsLegacyAggregate(_ code:String)->Bool {legacyCodes.contains(code)}
    static var legacyAggregateCount:Int {legacyCodes.count}

    public static func name(_ code: String, locale: Locale = .current) -> String {
        locale.localizedString(forRegionCode: code) ?? code
    }

    public static func sortedCodes(locale: Locale = .current) -> [String] {
        codes.sorted {
            let left = name($0, locale: locale), right = name($1, locale: locale)
            let order = left.compare(right, options: [.caseInsensitive, .diacriticInsensitive], locale: locale)
            return order == .orderedSame ? $0 < $1 : order == .orderedAscending
        }
    }
}

public struct CountryRescueLeaderboard: Decodable, Sendable, Equatable {
    public struct Row: Decodable, Sendable, Equatable {
        public let country: String
        public let saved: Int
    }

    public let saved: Int
    public let unattributed: Int
    public let smallCountryRescues: Int
    public let minimumCountryRescues: Int
    public let countries: [Row]

    public var valid: Bool {
        guard saved >= 0, unattributed >= 0, smallCountryRescues >= 0,
              minimumCountryRescues >= 100, countries.count <= RescueCountry.legacyAggregateCount,
              Set(countries.map(\.country)).count == countries.count,
              countries.allSatisfy({ RescueCountry.acceptsLegacyAggregate($0.country) && $0.saved >= minimumCountryRescues })
        else { return false }
        var total = 0
        for value in [unattributed, smallCountryRescues] + countries.map(\.saved) {
            let (next, overflow) = total.addingReportingOverflow(value)
            guard !overflow else { return false }
            total = next
        }
        return total == saved
    }

    /// A pre-upgrade legacy response can still contain an excluded team.
    /// Group it without losing a single previously published aggregate count.
    public var groupedSmallCountryRescues:Int {
        guard valid else{return 0}
        return smallCountryRescues+countries.filter{!RescueCountry.codes.contains($0.country)}.reduce(0){$0+$1.saved}
    }
    public var ranked: [(rank: Int, row: Row)] {
        var rank = 0
        var previous: Int?
        return countries.filter{RescueCountry.codes.contains($0.country)}.sorted { $0.saved == $1.saved ? $0.country < $1.country : $0.saved > $1.saved }
            .enumerated().map { index, row in
                if row.saved != previous { rank = index + 1 }
                previous = row.saved
                return (rank, row)
            }
    }
}
