extension NeoLemmixMacPose.Canvas {
    private mutating func sack(x: Int, y: Int) {
        stamp(x, y, "...RRR/..RRRR/.RRRRR/RRRRRR/RRYYYY/RRYYYY/RRRRRR/.RRRRR/..RRRR/....RR")
    }

    mutating func platform(_ i: Int) {
        // The actor advances on ticks 15 and 0. Keep the laid brick in place.
        if i >= 9 {
            stamp(i == 15 ? 14 : 16, 26, "KKKKKKKKKKKK/KKKKKKKKKKKK")
        }
        let step = [0, 1, 2, 4, 4][max(0, i - 11)]
        let x = 16 + step
        let lean = [0, 0, 0, -1, -1, -1, -1, 0, 1, 4, 4, 2, 1, 0, 0, 0][i]
        let drop = [0, 0, 0, 0, 0, 0, 0, 0, 1, 5, 4, 2, 0, 0, 0, 0][i]
        let shoulder = (x + lean, 14 + drop)
        let hand = [(16, 18), (19, 17), (19, 14), (14, 13),
                    (11, 15), (11, 17), (12, 12), (14, 8),
                    (22, 18), (22, 24), (22, 23), (21, 21),
                    (21, 19), (22, 18), (22, 18), (20, 18)][i]
        sack(x: x - 6, y: i == 9 || i == 10 ? 13 : 14)
        if drop >= 4 {
            stamp(x, 17, "BBBB/.BBBBB/BBBBBBBB/BBBBBBBB/BBBBBB/BBBB/BBBB")
        } else {
            stamp(x + lean, 14 + drop, "BBBB/BBBB/BBBB/BBBB/BBBB/BBBB")
            stamp(x, 18, "BBBB/BBBB/BBBB")
        }
        let feet = [
            "....BBBB/....BBBB/....BBBB/....BBBB/....PPPP/....PPPP",
            "...BBBBBB/...BBBBBB/..BBBB.BB/..PPP..BBB/.PPP...PPP/.......PPP",
            "...BBBBBB/..BBBBBBB/..BBB..BB/.PPP...BBB/PP....PPPP/PP....PPPP",
            "....BBBB/...BBBBB/..BBBBBB/..PPBBBB/..PP.PPPP/.....PPPP",
            "....BBBB/....BBBB/....BBBB/....BBBB/....PPPP/....PPPP",
        ]
        stamp(x - 4, 20, feet[max(0, i - 11)])
        stamp(x + lean - 2, 8 + drop, profile)
        if i == 6 {
            stamp(9, 12, "....KK/...KK/...KK/..KK/..KK/.KK/.KK/KK")
        } else if i == 7 {
            stamp(10, 2, "KK/.KK/..KK/...KK/....KK/.....KK/......KK/.......KK")
        } else if i == 8 {
            stamp(23, 11, "KK/KK/KK/KK/KK/KK/KK/KK/KK/KK")
        }
        arm(from: shoulder, via: i == 7 ? (13, 12) : nil, to: hand)
    }

    mutating func stack(_ i: Int) {
        let turn = [0, 0, -1, -2, -2, -1, 0, 0][i]
        let hand = [(16, 18), (15, 19), (13, 19), (11, 18),
                    (12, 18), (15, 18), (17, 19), (19, 19)][i]
        let other = [(19, 18), (20, 16), (19, 17), (18, 18),
                     (17, 18), (19, 17), (22, 18), (20, 19)][i]
        arm(from: (18, 14), to: other, behind: true)
        sack(x: 10, y: (3...6).contains(i) ? 16 : 14)
        stamp(16, 14, "BBBB/BBBB/BBBB/BBBB/BBBB/BBBB/BBBB/BBBB/BBBB/BBBB/PPPP/PPPP")
        stamp(16 + turn, 14, "BBBB/BBBBB/BBBBB/.BBBB")
        stamp(14 + turn, 8, profile)
        // The stack becomes terrain on tick 7.
        switch i {
        case 4: stamp(12, 16, "KKKK/KKKK")
        case 5: stamp(14, 15, "....KK/..KKKK/KKKK/KK")
        case 6: stamp(16, 17, "KKKKKK/KKKKKK")
        default: break
        }
        arm(from: (16 + turn, 14), to: hand)
    }

    mutating func fence(_ i: Int) {
        let x = [6, 6, 8, 8, 8, 8, 8, 8, 6, 6, 6, 6, 5, 5, 4, 6][i]
        let y = i == 3 ? 4 : 2
        let hands = [(6, 13), (8, 12), (11, 12), (11, 15),
                     (11, 12), (11, 10), (11, 12), (11, 12),
                     (6, 13), (8, 13), (8, 13), (8, 13),
                     (7, 13), (7, 13), (5, 13), (6, 13)]
        let hand = hands[i]
        let feet = [
            "...BBBBBB/..BBBB.BB/.BBBB..BB/.BB....BB/PPP....PPPP/PPP....PPPP",
            "....BBBBB/....BBBBB/....BBBBB/.....BBBB/.....PPPP/......PPPP",
            "....BBBBB/....BBBBB/....BBBBB/....BBBBB/....PPPPP/....PPPPP",
            "....BBBBB/....BBBBBB/....BBBB.PP/....BBBB.PP/....PPPP/....PPPP",
            "...BBBBBB/...BBBBBB/...BBBBBB/..BBBB.PP/..PPPP/..PPPP",
            "..BBBBBB/..BBBBBB/..BBBBBB/.BBB..BB/PPP...PPP/PPP....PP",
        ]
        let stride = (9...13).contains(i) ? i - 8 : 0
        stamp(2, 14, feet[stride])
        arm(from: (x + 4, y + 6), to: (x + 5, y + 11), behind: true)
        stamp(x + 1, y + 6, ".BBBB/BBBBB/BBBBB/BBBBB/BBBBB/BBBBB/BBBBB/.BBBB")
        stamp(x, y, profile)
        arm(from: (x + 1, y + 6), via: (x - 1, y + 10), to: hand)
        switch i {
        case 1, 2, 7:
            stamp(hand.0 + 2, hand.1 - 2, "M/M/MLLLLLLLLL/MMMMMMMM/M/M")
        case 3:
            stamp(13, 14, "M/M/MLLLLLLLLL/MMMMMMMM/M")
        case 4:
            stamp(12, 7, ".........LL/.......LLM/.....LLM/.M.LLM/..LM/.MM/MM.M/....M")
        case 5:
            stamp(12, 3, ".........L/........LM/......LLM/.....LM/....LM/.M.LM/..LM/.MM/MM.M")
        case 6:
            stamp(13, 9, ".........L/M......LLM/M....LLMM/MLLLLMM/MMMMM/M/M")
        default:
            stamp(hand.0 + 1, hand.1 - 1, "...M/..M/.MLL/M..MLL/.....MLL/.......ML")
        }
        let flecks = [
            [], [], [(14, 10)], [(16, 11), (18, 14)],
            [(15, 14), (18, 16), (21, 17)], [(16, 2), (22, 5), (22, 11), (17, 14)],
            [(18, 9), (22, 15), (14, 17)], [(16, 18)],
        ]
        if i < flecks.count {
            for (u, v) in flecks[i] { stamp(u, v, "KK/K") }
        }
    }
}
