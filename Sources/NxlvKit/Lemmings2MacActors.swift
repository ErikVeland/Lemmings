// L2 uses the same three palette roles for a lemming in all twelve tribes.
// The rest of each palette belongs to equipment and the environment.
enum Lemmings2MacActors {
    private enum Part {
        case air, suit, hair, skin, equipment
    }

    private struct Pose {
        let width: Int
        let height: Int
        let parts: [Part]
        let hair: [Int]
        let skin: [Int]
        let suit: [Int]

        init?(_ source: SequelMacFrame) {
            guard let palette = source.sourcePalette, source.width <= 64, source.height <= 64 else { return nil }
            width = source.width
            height = source.height
            var map = [Part](repeating: .air, count: width * height)
            var hair = [Int](), skin = [Int](), suit = [Int]()
            for i in map.indices where source.rgba[4 * i + 3] != 0 {
                let rgb = source.rgba[4 * i ..< 4 * i + 3]
                if rgb == palette[8..<11] {
                    hair.append(i)
                    map[i] = .hair
                } else if rgb == palette[12..<15] {
                    skin.append(i)
                    map[i] = .skin
                } else if rgb == palette[4..<7] {
                    suit.append(i)
                    map[i] = .suit
                } else {
                    map[i] = .equipment
                }
            }
            self.parts = map
            self.hair = hair
            self.skin = skin
            self.suit = suit
        }

        subscript(_ x: Int, _ y: Int) -> Part {
            (0..<width).contains(x) && (0..<height).contains(y) ? parts[y * width + x] : .air
        }

        // When the actor turns upside down, the fringe is below the cheek.
        var down: Int {
            guard !suit.isEmpty, !hair.isEmpty else { return 1 }
            let torso = suit.reduce(0) { $0 + $1 / width }
            let head = hair.reduce(0) { $0 + $1 / width }
            return (torso + suit.count) * hair.count < head * suit.count ? -1 : 1
        }

        struct Face {
            let x: Int
            let y: Int
            let direction: Int
        }

        // On the exit and rope sequences a raised hand may touch the fringe.
        // The intact four-row cap means the actor still faces away.
        var facingAway: Bool {
            guard let first = hair.first, hair.count == 12 || hair.count == 14 else { return false }
            let x = first % width, y = first / width
            return self[x + 1, y] == .hair && self[x, y + 3] == .hair && self[x + 1, y + 3] == .hair &&
                (-1...2).allSatisfy { self[x + $0, y + 1] == .hair && self[x + $0, y + 2] == .hair }
        }

        // Only three rows of the swimmer break the surface. The near hand
        // crosses the fringe, then the swimmer turns face down for the stroke.
        // The two source directions face outwards from the centre of the bank.
        func swimmer() -> Face? {
            let right = hair.allSatisfy { $0 % width >= width / 2 }
            let d = right ? 1 : -1
            for x in right ? [10, 11] : [5, 4] {
                if self[x, 1] == .skin && self[x, 2] == .skin {
                    return Face(x: x, y: 1, direction: d)
                }
            }
            return nil
        }

        // Fit the two eye sockets of a frontal pose or the single socket of a
        // profile. A hand can touch the hair, so look for the cheek as well.
        func face(down: Int) -> Face? {
            guard !hair.isEmpty, !skin.isEmpty, !facingAway else { return nil }
            if width == 16 && height == 3 && suit.count <= 3 &&
               (hair.allSatisfy { $0 % width >= 8 } || hair.allSatisfy { $0 % width < 8 }) {
                return swimmer()
            }
            // The diver tucks the chin into a single row between hair and suit.
            if height == 4 && hair.count == 4 && hair.allSatisfy({ $0 < width }) {
                for i in skin where i / width == 1 {
                    let x = i % width
                    for d in [-1, 1] where self[x - d, 1] == .suit && self[x, 0] == .hair &&
                        self[x + d, 1] == .skin && self[x + d * 2, 1] == .skin {
                        return Face(x: x, y: 1, direction: d)
                    }
                }
            }
            var best: Face?
            var quality = 0
            var offset = 0
            let hairSum = hair.reduce(0) { $0 + $1 % width }
            for cell in skin {
                let x = cell % width, y = cell / width
                let brow = self[x, y - down] == .hair
                let cheek = self[x, y + down] == .skin
                if self[x - 1, y] == .hair && self[x + 1, y] == .skin && self[x + 2, y] == .hair,
                   (brow && self[x + 1, y - down] == .hair) || (cheek && self[x + 1, y + down] == .skin) {
                    return Face(x: x, y: y, direction: 0)
                }
                for d in [-1, 1] {
                    let temple = self[x - d, y] == .hair
                    let fringe = self[x - d, y - down] == .hair
                    let nose = self[x + d, y + down] == .skin
                    let jaw = self[x - d, y + down] == .skin
                    guard temple || (brow && fringe && cheek && nose) else { continue }
                    guard cheek || nose else { continue }
                    // A full row of hair with two arms below it is the back of the head.
                    if !temple && self[x + d, y] != .skin { continue }
                    if !nose && !jaw && brow && fringe && self[x - d, y - 2 * down] == .hair &&
                        (self[x + d, y] != .skin || self[x + d, y - down] != .hair) { continue }
                    var score = (temple ? 4 : 0) + (brow ? 3 : 0) + (fringe ? 2 : 0)
                    if cheek { score += 4 }
                    if nose { score += 3 }
                    if jaw { score += 1 }
                    if self[x - 2 * d, y] == .hair { score += 2 }
                    if self[x - d, y + down] == .hair { score += 3 }
                    if self[x - 2 * d, y - down] == .hair { score += 2 }
                    if self[x + d, y] == .hair { score -= 1 }
                    if self[x, y - down] == .skin { score -= 2 }
                    guard score >= 7 else { continue }
                    // Prefer the open side of the fringe. A perfect tie has no known facing.
                    let distance = (x * hair.count - hairSum) * d
                    if score > quality || (score == quality && distance > offset) {
                        best = Face(x: x, y: y, direction: d)
                        quality = score
                        offset = distance
                    } else if score == quality && distance == offset && best?.direction != d {
                        best = nil
                    }
                }
            }
            return best
        }
    }

    static func refine(_ source: SequelMacFrame, walker: Bool, output: inout [UInt8]) {
        guard let pose = Pose(source) else { return }
        let w = pose.width
        let down = walker ? 1 : pose.down
        let face = pose.face(down: down)
        let white = 0xffffff, pale = 0xffdddd, gold = 0xffaa22, eye = 0x660011
        func paint(_ x: Int, _ y: Int, _ colour: Int) {
            let p = (y * w * 2 + x) * 4
            output[p] = UInt8(colour >> 16)
            output[p + 1] = UInt8(truncatingIfNeeded: colour >> 8)
            output[p + 2] = UInt8(truncatingIfNeeded: colour)
        }

        let bottom = down > 0 ? 1 : 0
        let foot = down > 0 ? pose.height - 1 : 0
        // A sleeve ends in a small warm hand. The foot, raised arms next to
        // the head and equipment keep their own colours.
        for i in pose.parts.indices where pose.parts[i] != .air {
            let x = i % w, y = i / w
            let p = i * 4
            let rgb = Int(source.rgba[p]) << 16 | Int(source.rgba[p + 1]) << 8 | Int(source.rgba[p + 2])
            let skin = pose.parts[i] == .skin && (!pose.hair.isEmpty || !pose.suit.isEmpty)
            let shoe = y == foot || (y == foot - down && pose[x, foot] == .skin)
            let colour = skin ? (shoe || walker ? white : pale) : rgb
            let arm = skin && !shoe && face.map { (y - $0.y) * down >= 2 } == true
            for dy in 0...1 { for dx in 0...1 {
                var mark = colour
                let side = dx == 0 ? -1 : 1
                let vertical = dy == 0 ? -1 : 1
                if arm && vertical == down && pose[x, y - down] == .skin &&
                    pose[x, y + down] != .skin && pose[x, y + down] != .hair {
                    mark = gold
                } else if arm && pose[x - side, y] == .skin && pose[x, y - down] != .skin &&
                    pose[x + side, y] == .air && pose[x, y + down] == .air {
                    mark = gold
                } else if pose.parts[i] == .suit && pose[x + side, y] == .skin && pose[x, y + vertical] == .skin {
                    mark = pale
                }
                paint(x * 2 + dx, y * 2 + dy, mark)
            } }
        }
        guard let face else { return }
        let d = face.direction
        let front = d == 0
        let step = front ? 1 : d
        for dy in 0...1 {
            let y = face.y + dy * down
            for dx in (front ? 0 : -dy)...1 {
                let x = face.x + dx * step
                guard pose[x, y] == .skin else { continue }
                for sy in 0...1 { for sx in 0...1 {
                    let socket = dy == 0 && (front || dx == 0)
                    let pupil = socket && sy == bottom && (front ? sx == dx : sx == (d > 0 ? 1 : 0))
                    paint(x * 2 + sx, y * 2 + sy, pupil ? eye : socket ? pale : gold)
                } }
            }
        }
    }
}
