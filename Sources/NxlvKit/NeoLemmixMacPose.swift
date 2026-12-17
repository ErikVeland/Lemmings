/// Macintosh poses for the unmodified default NeoLemmix sheets.
/// Coordinates use the 2× canvas. The caller retains the source timing and foot anchor.
public enum NeoLemmixMacPose: String, Sendable {
    case swimmer, shimmier, reacher, glider, jumper, slider, dehoister
    case disarmer, platformer, stacker, fencer, laserer

    // The left column can have a different origin. Measure the shift in 2× pixels.
    private var sheet: (width: Int, height: Int, frames: Int, leftShift: Int, hash: UInt64) {
        switch self {
        case .jumper: (32, 22, 3, 4, 0xab9035f3eccf99e5)
        case .slider: (32, 24, 3, 2, 0x38499933b964c445)
        case .dehoister: (32, 26, 7, 0, 0x5cd3a66325f993b5)
        case .disarmer: (32, 26, 16, 0, 0xf6576e56ed804cbd)
        case .platformer: (32, 28, 16, 4, 0xf08db3c28be65455)
        case .stacker: (32, 26, 8, 4, 0xc7898c016bc06765)
        case .fencer: (32, 20, 16, 0, 0x759db7169966d785)
        case .laserer: (32, 20, 1, 0, 0x17f6483cda4879f5)
        case .swimmer: (32, 20, 8, 0, 0x26a00bdb47bb8e25)
        case .shimmier: (24, 24, 20, 0, 0x11a2142e1a3c91b5)
        case .reacher: (32, 20, 6, 4, 0xcaa3c8b7123c8ba5)
        case .glider: (32, 32, 17, 2, 0xbfb357c819e5ebe5)
        }
    }

    public func matches(width: Int, height: Int, frames: Int, rgba: @autoclosure () -> [UInt8]?) -> Bool {
        guard width == sheet.width / 2, height == sheet.height / 2,
              frames == sheet.frames, let pixels = rgba() else { return false }
        return pixels.reduce(UInt64(0xcbf29ce484222325)) { ($0 ^ UInt64($1)) &* 0x100000001b3 } == sheet.hash
    }

    public func rgba(index: Int, left: Bool, hair: UInt32, suit: UInt32, skin: UInt32, canopy: UInt32, brick: UInt32) -> [UInt8]? {
        guard (0..<sheet.frames).contains(index) else { return nil }
        let size = sheet
        var canvas = Canvas(width: size.width, height: size.height, shift: left ? size.leftShift : nil)
        switch self {
        case .jumper: canvas.jump(index)
        case .slider: canvas.slide(index)
        case .dehoister: canvas.dehoist(index)
        case .disarmer: canvas.disarm(index)
        case .platformer: canvas.platform(index)
        case .stacker: canvas.stack(index)
        case .fencer: canvas.fence(index)
        case .laserer: canvas.laser()
        case .swimmer: canvas.swim(index)
        case .shimmier: canvas.shimmy(index)
        case .reacher: canvas.reach(index)
        case .glider: canvas.glide(index)
        }
        return canvas.pixels(hair: hair, suit: suit, skin: skin, canopy: canopy, brick: brick)
    }

    // The Stoner mask is 16 × 11 logical pixels. Terrain edits can remove each cell separately.
    static let statueRGBA: [UInt8] = {
        var stone = Canvas(width: 32, height: 22, shift: nil)
        stone.stamp(12, 0, [
            "..LLCM", "..LCCM",
            "LLCCMMMM", "LCCMMMMM",
            "CCLCCLCM", "MCDCCDCM",
            "..CCCC", "..MMMD",
            "LLCCCCMM", "LMCMMMCD",
            "LMCMMDCD", "CMCMMMMD",
            "CMCCCCMD", "MDDMMMDD",
            "..CMCM", "..CMCM",
            "..CMCM", "..CMMD",
            "..CMMD", "..CMMD",
            "..LMLM", "..MDDD",
        ].joined(separator: "/"))
        return stone.pixels(hair: 0, suit: 0, skin: 0, canopy: 0, brick: 0)
    }()

    struct Canvas {
        let width: Int
        let shift: Int?
        var marks: [UInt8]

        init(width: Int, height: Int, shift: Int?) {
            self.width = width
            self.shift = shift
            marks = Array(repeating: 0, count: width * height)
        }

        // Dots leave the layer below visible. A slash starts a new row.
        mutating func stamp(_ x: Int, _ y: Int, _ rows: String) {
            var column = x, row = y
            for mark in rows.utf8 {
                if mark == UInt8(ascii: "/") {
                    column = x
                    row += 1
                    continue
                }
                if mark != UInt8(ascii: ".") {
                    let px = shift.map { width - 1 - column + $0 } ?? column
                    precondition((0..<width).contains(px))
                    marks[row * width + px] = mark
                }
                column += 1
            }
        }

        func pixels(hair: UInt32, suit: UInt32, skin: UInt32, canopy: UInt32, brick: UInt32) -> [UInt8] {
            let classic = skin == 0xf0d0d0
            // H and B follow the hair and suit. Lowercase skin marks show the far arm.
            let palette: [Character: UInt32] = [
                "H": hair == 0x00b000 ? 0x00bb00 : hair == 0x4040df ? 0x4444ee : hair,
                "B": suit == 0x4040e0 ? 0x4444ee : suit == 0x00af00 ? 0x00bb00 : suit,
                "S": classic ? 0xffaa22 : skin, "P": classic ? 0xffdddd : skin,
                "p": classic ? 0xddaabb : skin, "s": classic ? 0xcc7700 : skin,
                "W": 0xffdddd, "X": 0x660011,
                "K": brick, "C": 0xcccccc, "D": 0x444455, "L": 0xfafafa, "Y": 0xffff00,
                "R": canopy == 0xf02020 ? 0xff2222 : canopy, "r": 0x992211, "O": 0xffaa22, "M": 0x888888,
            ]
            var rgba = [UInt8](repeating: 0, count: marks.count * 4)
            for (i, mark) in marks.enumerated() where mark != 0 {
                let c = palette[Character(UnicodeScalar(mark))]!
                rgba[4 * i] = UInt8(truncatingIfNeeded: c >> 16)
                rgba[4 * i + 1] = UInt8(truncatingIfNeeded: c >> 8)
                rgba[4 * i + 2] = UInt8(truncatingIfNeeded: c)
                rgba[4 * i + 3] = 255
            }
            return rgba
        }

        var profile: String { "..HHHHH/.HHHHHHH/HHSWWS/HHSWXS/HHSSSSSS/.HSSSSSS" }

        // The palm stays fixed on the ceiling as the actor moves one cell every two ticks.
        mutating func shimmy(_ i: Int) {
            let phase = i % 10
            let bob = [0, 0, 1, 1, 1, 1, 1, 1, 0, 0][phase]
            let grip = (15 - 2 * (phase / 2), 0)
            let moving = [(5, 0), (5, 1), (6, 3), (7, 5), (8, 7),
                          (11, 8), (14, 7), (16, 5), (17, 2), (17, 0)][phase]
            let near = i < 10 ? moving : grip
            let far = i < 10 ? grip : moving
            arm(from: (12, 7 + bob), to: far, behind: true)
            hangingBody(x: 10, y: 7 + bob, phase: phase)
            stamp(8, 1 + bob, profile)
            if near.0 >= 15 {
                arm(from: (12, 7 + bob), via: (16, 5 + bob), to: near)
            } else {
                arm(from: (10, 7 + bob), via: near.1 < 4 ? (8, 3 + bob) : nil, to: near)
            }
            // The wrist can cross the hairline. Keep the eye and nose clear.
            stamp(9, 1 + bob, ".HHHHH/HHHHHHH/HSWWS/HSWXS/.SSSSSS")
        }

        mutating func reach(_ i: Int) {
            let bob = [1, 0, 0, 0, 1, 1][i]
            arm(from: (18, 7 + bob), to: ([22, 21, 20, 20, 21, 22][i], bob), behind: true)
            hangingBody(x: 16, y: 7 + bob, phase: [1, 3, 5, 7, 9, 0][i], stretch: 2)
            stamp(14, 1 + bob, profile)
            arm(from: (16, 7 + bob), via: (13, 5), to: ([12, 12, 11, 11, 12, 12][i], bob))
        }

        mutating func hangingBody(x: Int, y: Int, phase: Int, stretch: Int = 0) {
            stamp(x, y, "BBBB/BBBB/BBBB/BBBB/BBBB/BBBB")
            if stretch > 0 { stamp(x, y + 6, "BBBB/BBBB") }
            let legs = [
                ".BBBB/PPBBBP/PP..PP/....PP",
                ".BBBB/PPBBBP/PP..PP/....PP",
                ".BBBB/PPBBB/PP.PPP/....PP",
                ".BBBB/PPBBB/PP.PP/...PP",
                ".BBBB/.BBBB/..BBPP/..PP.PP",
                ".BBBB/.BBBBP/..BB.PP/..PP",
                ".BBBB/.BBBPP/.PP..PP/.PP",
                ".BBBB/.BBBPP/.PP.PP/PP",
                ".BBBB/.BBBPP/PPP.PP/PP",
                ".BBBB/PPBBBP/PP..PP/PP",
            ]
            stamp(x - 1, y + 5 + stretch, legs[phase])
        }

        mutating func arm(from shoulder: (Int, Int), via elbow: (Int, Int)? = nil, to hand: (Int, Int), behind: Bool = false) {
            let path = [shoulder, elbow, hand].compactMap { $0 }
            for (a, b) in zip(path, path.dropFirst()) {
                let steps = max(abs(b.0 - a.0), abs(b.1 - a.1))
                guard steps > 0 else { continue }
                for n in 0...steps {
                    stamp(a.0 + (b.0 - a.0) * n / steps, a.1 + (b.1 - a.1) * n / steps, behind ? "pp/pp" : "PP/PP")
                }
            }
            stamp(hand.0, hand.1, behind ? "ss/ss" : "SS/SS")
        }

        mutating func glide(_ i: Int) {
            if i < 4 {
                unfold(i)
                return
            }
            // The strut, grip and wing stay together as the lemming swings.
            stamp(14, 5, "MM/MM/MM/MM/MM/MM")
            stamp(4, 0, [
                "RRRRRRRRRRRRRRRR",
                ".rRRRRRRRROORRRRRRR",
                "..rRRRRRRRROORRRRRRR",
                "....rRRRRRRRROORRRRRR",
                "......rrRRRRRRROORRRRR",
                "........rrrrrrrrrOORRRR",
                ".................rrrORRR",
                ".....................rrrr",
            ].joined(separator: "/"))
            let swing = i < 10 ? 0 : [1, 2, 2, 1, 0, 3, 3][i - 10]
            let x = [16, 15, 14, 17][swing]
            let y = [10, 9, 8, 12][swing]
            let legs = [
                "....BBBBBB/...BBBBBB/PPBBBBBBB/PPBBBBBBB/PP..BBBBB/.....BBBB/.....BBBB/......PPP/......PPPP",
                "....BBBBBB/...BBBBBBB/..BBBBBBB/.BBBBBBB/PPBBBBBB/.PP..BBB/..PP.PPP/......PPP",
                "....BBBBBB/...BBBBBBB/..BBBBBBBB/..BBBBBBPP/..BBBBBBPP/..BBBBB.PP/..PPPP/.PPPP",
                "....BBBBB/.PPBBBBBB/.PPBBBBB/..BBBBB/...BBB/....BB/....PP/.....PP/......PP",
            ]
            arm(from: (x + 2, y + 6), via: (x + 4, y + 8), to: (x + 5, y + 10), behind: true)
            stamp(x - 2, y + 5, "..BBBBBB/..BBBBBB/.BBBBBB/.BBBBBB/BBBBBBB/BBBBBB")
            stamp(x - 6, y + 11, legs[swing])
            stamp(x, y, profile)
            arm(from: (x, y + 6), via: (14, 13), to: (14, 9))
            stamp(13, 9, "SSS/SSS")
        }

        mutating func unfold(_ i: Int) {
            let x = [12, 13, 13, 14][i]
            stamp(14, 17, ".BBBB/BBBBB/BBBBB/BBBBB/BBBBB/BBBBB/BBBBB/BBBBB/BBBBB/.BBBP/.BBPPP")
            stamp(10, 25, ["....BBBBPP/....BBBBPP/..PPBBB/...PPP",
                           "....BBBBPP/....BBBBPP/PP..BBB/.PPPPP",
                           "....BBBBPP/...BBBBPP/..PPBBB/..PPPP",
                           "....BBBBPP/...BBBBPP/...PPBB/....PP"][i])
            stamp(x, 12, profile)
            switch i {
            case 0:
                stamp(9, 17, "MM/.MM/.MM/.RR/.RR/.Rr/.Rr/.Rr/.Rr/.Rr/.rr")
                arm(from: (15, 18), via: (12, 21), to: (10, 19))
                arm(from: (18, 18), to: (20, 16), behind: true)
            case 1:
                stamp(14, 18, "..RR/.RROr/RRRORr/RRROrr/RRrrRr/Rr.RRr/Rr.RRr/.r.Rr/...r")
                arm(from: (15, 18), to: (17, 20))
                arm(from: (18, 18), to: (20, 18), behind: true)
            case 2:
                stamp(18, 12, "RROORr/RRROORr/RRRROORr/RRRRROOr/.RRRRROr/..RrRRRr/..Rr.RRr/...r.RRr/.....RRr/......Rr/.......r")
                arm(from: (15, 18), to: (20, 16))
            default:
                stamp(16, 7, "MM/MM/MM/MM/MM")
                stamp(5, 2, [
                    ".....RRRRRRRRR",
                    "RRRRRRRRRROORRRR",
                    ".RRRRRRRRRROORRRRR",
                    "..rrRRRRRRRROORRRRR",
                    "....rrRRRRRRROORRRRR",
                    "......rrrrrrrrrrrrORR",
                    "..................rrrr",
                ].joined(separator: "/"))
                arm(from: (14, 18), via: (12, 14), to: (16, 11))
            }
        }

        mutating func laser() {
            stamp(4, 8, "...BBBBB/..BBBBBB/..BBBBB/..BBBBB/..BBBBB/..BBBBBB/.BBBBBBB/.BBB..BBB/BBB....BB/PPPP...PPPP/PPPP...PPPP")
            stamp(5, 2, profile)
            arm(from: (9, 9), to: (13, 13), behind: true)
            stamp(6, 9, "......RR/.....LRR/....LMD/...LMMD/..LMMD/.LMMDD/LMMDD/MMDD/.DD")
            arm(from: (6, 9), via: (5, 12), to: (8, 13))
        }

        mutating func swim(_ i: Int) {
            let kick = [
                "....PP/...PPPBB/..PPBBBB/..PPB", "PPPP/PPPPBB/....BBBB/PPPPBB/PPP",
                "..PP/..PP/..PPPBB/...BBBBB/...PPBB/..PPP/..PP", ".PPPP/.PPPPBB/....BBBB/PPPPBB/PPP",
            ]
            stamp(4, [10, 10, 8, 10][i % 4], kick[i % 4])
            // Both arms follow the same crawl stroke, half a cycle apart.
            let stroke = [
                (9, 12, "SSPPPPPPPP/SSPPPPPPPP"),
                (11, 8, "..PPPP/.PP.PPP/SS...PP/SS....PP/......PP/......PP"),
                (14, 6, ".PPPP/SS.PPP/SS..PP/....PP/....PP/....PP/....PP/....PP"),
                (16, 5, "..PPPPSS/.PP...SS/PP/PP/PP/PP/PP/PP/PP"),
                (16, 6, "....PPPPPSS/...PP....SS/..PP/.PP/PP/PP/PP/PP"),
                (16, 13, "PP/PPPPPPPPPPSS/..PPPPPPPPSS"),
                (16, 13, "PP/PPP/.PPP/..PPP/...PPSS/.....SS"),
                (12, 13, "....PP/...PPP/..PPP/.PPP/SSP/SS"),
            ]
            let far = stroke[(i + 4) % 8]
            stamp(far.0 + 1, far.1, far.2.lowercased())
            stamp(10, 12, ".BBBBBBBBB/BBBBBBBBBB/BBBBBBBBB/..BBBBBB")
            let rise = i == 5 || i == 6 ? 1 : 0
            stamp(18, 9 - rise, profile)
            let near = stroke[i]
            stamp(near.0, near.1, near.2)
        }
    }
}
