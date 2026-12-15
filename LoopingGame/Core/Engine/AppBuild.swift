import Foundation

/// The build of the app that is running, for the lines that ask players to be on the same one.
enum AppBuild {
    /// The build number ("135"), or "?" where the bundle has none (unit tests).
    static let number = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
}
