public struct LemmingCanopyCue: Codable, Equatable, Sendable {
    public let lemmingID: Int
    public let x: Int
    public let y: Int
    public let frame: Int
    public let descent: Int
    public let landed: Bool

    static func record(_ cue: Self, in cues: inout [Self]?) {
        if cues == nil { cues = [] }
        cues?.append(cue)
    }
}
