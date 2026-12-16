extension NeoLemmixMacPose.Canvas {
    // The jump has separate poses for take-off, the apex and descent.
    mutating func jump(_ i: Int) {
        let legs = [
            "..BBBBBBB/..BBBBBBBPP/.BBBBBBBPPP/.PPBBB/PPBB/PP",
            ".BBBBBBBB/.BBBBBBBBB/PPPBBBBBBPPP/PPPPBBBB.PPP",
            ".BBBBBBBB/.BBBBBBBBB/PPBBBBBBBB/PPP..BBBBB/........PPP/.........PPP",
        ]
        stamp(12, 15, legs[i])
        stamp(14, 10, "....BBBB/...BBBBB/..BBBBBB/.BBBBBBB/BBBBBBB")
        stamp(16, 4, profile)
        // The hair trails the arc of the jump.
        switch i {
        case 0: stamp(14, 6, "..HH/.HHH/HHH/HH")
        case 1: stamp(14, 4, "HHHHH/.HHHH/..HH")
        default: stamp(15, 1, "HH/.HHH/.HHHH/.HHHH/.HH")
        }
        arm(from: (18, 10), via: (18, 12), to: (23, 11))
    }

    mutating func slide(_ i: Int) {
        // Hands and toes stay at the wall as the hair lifts.
        stamp(10, 10, "BBBB/BBBB/BBBB/BBBB/BBBB/BBBB/BBBBB/BBBBB/.BBBBP/..BBPP/...PPP/....PP")
        stamp(8, 4, profile)
        if i == 1 { stamp(10, 2, "..HH/.HHH/HHHH") }
        if i == 2 { stamp(8, 2, ".HH/.HHH/HHHHH") }
        arm(from: (10, 10), via: (11, 12), to: (14, 12))
    }

    mutating func dehoist(_ i: Int) {
        // The lemming steps backwards over the edge and turns towards the wall.
        switch i {
        case 0, 1:
            let y = 10 + 2 * i
            stamp(10, 16, "..BBBB/..BBBB/..BBBB/..BBBB/..BBBB/..BBBB/..BBBB/..BBBB/PPPPPP/PPPPPP")
            arm(from: (12, y + 6), to: (10 - 2 * i, y + 10), behind: true)
            stamp(10, y, ".HHHHHH/HHHHHHHH/..SWWSHH/..SWXSHH/SSSSSSHH/SSSSSSH")
            arm(from: (14, y + 6), to: (18 - 2 * i, y + 10))
        case 2:
            stamp(8, 14, "...BBBB/..BBBBBB/PPBBBBBB/PPBBBBB/..BBBBB/..BBBB/....PPPP/....PPPP")
            stamp(12, 10, "..HHHH/.HHHHHH/HHSWWSHH/HHSWXSHH/.HSSSSHH/..SSSSHH/.......H")
            arm(from: (11, 14), to: (8, 10))
        case 3:
            stamp(6, 12, "....BBBB/...BBBBB/..BBBBBB/..BBBBBPP/BBBBBBBPPP/BBBBBB/PPBBB/PPBB/PPP/.PPP/..PP/..PP")
            stamp(8, 6, profile)
            arm(from: (10, 12), via: (7, 11), to: (6, 8))
        case 4:
            stamp(7, 10, "..BBBB/.BBBBB/.BBBBB/BBBBBB/BBBBBB/BBBBBB/.PBBBB/.PPBBB/..PPBB/..PPPP/...PP/...PP")
            stamp(6, 4, profile)
            arm(from: (9, 10), via: (6, 11), to: (4, 13))
            arm(from: (11, 10), to: (14, 12), behind: true)
        case 5:
            stamp(8, 10, ".BBBB/BBBBB/BBBBB/BBBBB/BBBBB/BBBBB/.BBBB/..BBPP/....PP/....PP")
            stamp(6, 4, profile)
            arm(from: (8, 10), via: (8, 13), to: (10, 14))
        default:
            stamp(8, 8, "BBBB/BBBB/BBBB/BBBB/BBBB/BBBB/BBBBB/BBBBB/.BBBBP/..BBPP/...PPP/....PP")
            stamp(6, 2, profile)
            arm(from: (8, 8), via: (9, 10), to: (12, 10))
        }
    }

    mutating func disarm(_ i: Int) {
        // The spanner pivots on the nut, then lifts clear for the return stroke.
        let lean = [0, 0, 0, 0, 1, 2, 3, 4, 4, 5, 5, 3, 1, 0, 0, 0][i]
        let y = [6, 6, 6, 6, 6, 6, 6, 8, 8, 8, 8, 6, 4, 4, 4, 5][i]
        let lift = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 4, 4, 2, 1][i]
        stamp(10, 18, "PPBBBBB/PPBBBBB/PPBBBBB/PPPBBBB")
        for row in (y + 6)...18 {
            let offset = lean * (19 - row) / (13 - y)
            stamp(12 + offset, row, "BBBBB")
        }
        stamp(10 + lean, y, profile)
        stamp(12 + lean, y - 2, ".HH/.HHH/HHHH")
        stamp(17, 20, "DDD/DDD")
        stamp(16, 19 - lift, ".MLLM/ML..M/ML..M")
        let grip = [
            (13, 16), (14, 15), (16, 15), (18, 15),
            (20, 15), (21, 15), (22, 15), (23, 16),
            (24, 16), (25, 15), (25, 15), (23, 14),
            (20, 12), (17, 13), (13, 13), (13, 15),
        ][i]
        let pivot = (18, 19 - lift)
        let dx = grip.0 - pivot.0, dy = grip.1 - pivot.1
        let steps = max(abs(dx), abs(dy))
        for n in 0...steps {
            stamp(pivot.0 + dx * n / steps, pivot.1 + dy * n / steps, "ML")
        }
        stamp(grip.0 - 1, grip.1 - 3, "M.ML/M.ML/.ML")
        arm(from: (12 + lean, y + 6), via: (12 + lean, grip.1), to: grip)
    }
}
