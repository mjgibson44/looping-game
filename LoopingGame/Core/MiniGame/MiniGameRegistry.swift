import Foundation

enum MiniGameRegistry {
    static let all: [MiniGameDescriptor] = [
        CubeCountGame.descriptor,
        MemorySequenceGame.descriptor,
        GridMathGame.descriptor,
        PictureSelectGame.descriptor,
        StackerGame.descriptor,
        TetrisPlacementGame.descriptor,
        JumperGame.descriptor,
        TargetPracticeGame.descriptor,
        SpotDifferenceGame.descriptor,
        SpaceshipDefenseGame.descriptor,
        IceColdBeerGame.descriptor,
        RoadCrossingGame.descriptor,
        NumberOrderGame.descriptor,
        BaseballGame.descriptor,
        IslandGolfGame.descriptor,
        SandwichGame.descriptor,
        PathfinderGame.descriptor,
        PianoGame.descriptor,
        FlashCountGame.descriptor,
        GridMemoryGame.descriptor,
        SkiGame.descriptor,
        BricksGame.descriptor,
        UnscrambleGame.descriptor,
        FlutterGame.descriptor,
        EchoGame.descriptor,
        BeatTapGame.descriptor,
        LedgesGame.descriptor,
        DeerGame.descriptor,
        InnerClockGame.descriptor,
        FlurryGame.descriptor,
        KeepCountGame.descriptor,
    ]

    static func descriptor(for id: MiniGameID) -> MiniGameDescriptor {
        guard let descriptor = all.first(where: { $0.id == id }) else {
            preconditionFailure("No descriptor registered for \(id)")
        }
        return descriptor
    }
}
