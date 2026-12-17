/// The Chronicles sprites already carry their pupils, even in the tiny
/// swimming poses. Keep the artist's eye line as the head turns.
enum Lemmings3MacActors {
    private enum Tribe {
        case classic, shadow, egyptian

        init?(_ palette: [UInt8]) {
            // The first costume shade distinguishes the three TRIBE palettes.
            switch rgb(palette, 1) {
            case 0x002050: self = .classic
            case 0x002055: self = .shadow
            case 0x000048: self = .egyptian
            default: return nil
            }
        }

        func pale(_ p: Int) -> Bool {
            if self == .shadow { return (9...14).contains(p) || p == 22 || p == 23 || (29...31).contains(p) }
            return p == 11 || p == 12 || (23...30).contains(p) || (self == .classic && p == 22)
        }

        func crown(_ p: Int) -> Bool {
            if self == .shadow { return p == 4 || p == 6 || p == 7 }
            return p == 9 || p == 10 || p == 19
        }

        func dark(_ p: Int) -> Bool {
            self == .shadow ? p == 15 : p == 1 || p == 2
        }
    }

    private static func rgb(_ bytes: [UInt8], _ i: Int) -> UInt32 {
        UInt32(bytes[i*4]) << 16 | UInt32(bytes[i*4+1]) << 8 | UInt32(bytes[i*4+2])
    }

    static func refine(_ source: SequelMacFrame, output: inout [UInt8]) {
        let w = source.width, h = source.height
        guard w == 16, h >= 16, h <= 32, let palette = source.sourcePalette,
              let tribe = Tribe(palette) else { return }
        var roles = [UInt32: Int]()
        for p in 0..<32 {
            guard roles.updateValue(p, forKey: rgb(palette, p)) == nil else { return }
        }
        let pixels = (0..<(w*h)).map { i -> Int in
            guard source.rgba[i*4+3] != 0 else { return -1 }
            return roles[rgb(source.rgba, i)] ?? -2
        }
        func at(_ i: Int, _ dx: Int, _ dy: Int) -> Int {
            let x = i % w + dx, y = i / w + dy
            guard x >= 0, x < w, y >= 0, y < h else { return -1 }
            return pixels[y*w+x]
        }
        func paint(_ i: Int, _ dx: Int, _ dy: Int, _ ink: UInt32) {
            let start = ((i / w * 2 + dy) * w * 2 + i % w * 2 + dx) * 4
            output[start] = UInt8(truncatingIfNeeded: ink >> 16)
            output[start+1] = UInt8(truncatingIfNeeded: ink >> 8)
            output[start+2] = UInt8(truncatingIfNeeded: ink)
        }

        // Require hair or a hood. Some Egyptian poses show only the
        // brightest lock below the gold headband.
        let hood = tribe == .shadow
        guard pixels.contains(hood ? 6 : 19) || pixels.contains(hood ? 7 : 9) ||
              (tribe == .egyptian && pixels.contains(10) && pixels.contains(5)) else { return }

        // Cut one pixel from the inside of a diagonal cuff, lock or fold.
        // Only use a colour shared by both neighbours in that corner.
        for i in pixels.indices where pixels[i] >= 0 {
            let p = pixels[i]
            let l = at(i,-1,0), r = at(i,1,0), u = at(i,0,-1), d = at(i,0,1)
            guard !tribe.dark(p), l != r, u != d else { continue }
            for (dx, side) in [l,r].enumerated() where side >= 0 && p != side && !tribe.dark(side) {
                for (dy, end) in [u,d].enumerated() where side == end {
                    paint(i, dx, dy, rgb(palette, side))
                }
            }
        }

        // Dark blue doubles as a tunic shadow. Look for pale cheeks and
        // hair or a hood near the same row. Ignore the lower costume folds.
        guard pixels.lazy.filter(tribe.crown).prefix(3).count == 3 else { return }
        var eyes: [Int] = []
        for i in pixels.indices where tribe.dark(pixels[i]) {
            if let first = eyes.first, i/w > first/w { break }
            let left = at(i,-1,0), right = at(i,1,0), above = at(i,0,-1), below = at(i,0,1)
            guard !tribe.dark(left), !tribe.dark(right), !tribe.dark(above),
                  tribe.pale(left) || tribe.pale(right) || tribe.pale(below) else { continue }
            let nearHair = (-2...2).contains { dy in
                (-3...3).contains { dx in tribe.crown(at(i,dx,dy)) }
            }
            guard nearHair else { continue }
            if tribe == .classic {
                // The lighter blue eye in the turn and hanging poses sits
                // directly under the fringe, above a pale cheek.
                if pixels[i] == 2 && !(tribe.crown(above) && tribe.pale(below) &&
                    (tribe.pale(left) || tribe.pale(right))) { continue }
                // Climbers tilt the head sideways. Hair then runs below
                // the eye, with the cheek to its left or right.
                let tilted = (tribe.crown(left) && tribe.pale(right)) ||
                    (tribe.crown(right) && tribe.pale(left))
                guard tribe.pale(below) || (tribe.pale(left) && tribe.pale(right)) || tilted,
                      tribe.crown(above) || tribe.pale(above) || tribe.crown(left) || tribe.crown(right),
                      ![left, right, above].contains(where: { $0 == 3 || $0 == 4 || $0 == 20 }) else { continue }
            }
            eyes.append(i)
        }

        // A raised arm covers the pupil on the return stroke. In the
        // horizontal water poses, keep the visible nose warm below the
        // hand without inventing a replacement eye.
        var face = eyes
        if !hood && eyes.isEmpty && h == 16 && pixels[(10*w)...].allSatisfy({ $0 == -1 }) {
            for y in 6...7 {
                for x in [1, w-2] {
                    let i = y*w+x
                    let inward = x == 1 ? 1 : -1
                    if tribe.pale(pixels[i]), tribe.pale(at(i, inward, 0)),
                       (2...5).contains(where: { tribe.crown(at(i, inward*$0, 0)) }) {
                        face.append(i)
                    }
                }
                if !face.isEmpty { break }
            }
        }
        guard let first = face.first, let last = face.last, last-first <= 4 else { return }
        // Flood only connected cheek pixels. The same grey ramp also draws
        // gloves, tools, boots and the white panels on the umbrella.
        let row = first/w
        // In the hanging poses the raised forearm can pass directly
        // across the cheek. Preserve its vertical run to the overhead grip.
        func raisedArm(_ x: Int) -> Bool {
            guard h == 18, row >= 2 else { return false }
            return tribe.pale(pixels[(row-1)*w+x]) && tribe.pale(pixels[(row-2)*w+x])
        }
        var cursor = 0
        while cursor < face.count {
            let i = face[cursor]
            cursor += 1
            for (dx,dy) in [(-1,0),(1,0),(0,-1),(0,1)] {
                let x = i%w+dx, y = i/w+dy
                guard y >= row, y <= row + (hood ? 1 : 2),
                      x >= first%w-3, x <= last%w+3,
                      tribe.pale(at(i,dx,dy)), !raisedArm(x) else { continue }
                let neighbour = y*w+x
                if !face.contains(neighbour) { face.append(neighbour) }
            }
        }
        for i in face {
            let p = pixels[i]
            if tribe.dark(p) {
                // Keep the pupil inside its original cell, including the
                // two separate eyes in front views and the startled poses.
                let pupil: UInt32 = hood ? 0x000010 : 0x660011
                let glint: UInt32 = hood ? 0xc8eeff : 0xfff2d2
                let leftFacing = tribe.crown(at(i,1,0))
                paint(i,0,0,leftFacing ? pupil : glint)
                paint(i,1,0,leftFacing ? glint : pupil)
                paint(i,0,1,pupil)
                paint(i,1,1,pupil)
            } else {
                let value = palette[p*4]
                let fill: UInt32
                if hood {
                    fill = value < 130 ? 0x8795a7 : value < 190 ? 0xc1d2df : 0xf4fbff
                } else {
                    fill = value < 140 ? 0xc06421 : value < 180 ? 0xe58b27 : value < 230 ? 0xffaa22 : 0xffca66
                }
                for dy in 0...1 {
                    for dx in 0...1 {
                        let shine = !hood && !eyes.isEmpty && i/w == row && dy == 0 && value >= 170
                        paint(i, dx, dy, shine ? 0xfff2d2 : fill)
                    }
                }
            }
        }
    }
}
