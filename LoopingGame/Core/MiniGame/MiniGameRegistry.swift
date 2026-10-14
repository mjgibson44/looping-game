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
        AimTrainerGame.descriptor,
        SpaceshipDefenseGame.descriptor,
        IceColdBeerGame.descriptor,
        RoadCrossingGame.descriptor,
        SnakeGame.descriptor,
    ]

    static func descriptor(for id: MiniGameID) -> MiniGameDescriptor {
        guard let descriptor = all.first(where: { $0.id == id }) else {
            preconditionFailure("No descriptor registered for \(id)")
        }
        return descriptor
    }
}
