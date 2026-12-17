import NxlvKit

public enum AttemptScoreText {
    public static func hud(_ points: String) -> String {
        L10n.text("PTS \(points)")
    }

    public static func total(_ score: AttemptScore) -> String {
        L10n.text("Score \(score.total)")
    }

    public static func bonuses(_ score: AttemptScore) -> [String] {
        [L10n.text("Rescue bonus \(score.rescue)"),
         L10n.text("Proximity bonus \(score.proximity)"),
         L10n.text("Clear bonus \(score.solved)")]
    }
}
