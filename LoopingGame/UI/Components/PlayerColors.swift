import SwiftUI

/// Colours that tell players apart on the Apple TV (and on each phone remote): the Okabe–Ito set,
/// which stays apart with any common colour blindness, then ink.
enum PlayerColors {
    static let all: [Color] = [
        Color(hex: 0xD55E00),  // vermillion
        Color(hex: 0x56B4E9),  // sky blue
        Color(hex: 0xF0E442),  // yellow
        Color(hex: 0x009E73),  // bluish green
        Color(hex: 0xCC79A7),  // reddish purple
        Color(hex: 0x0072B2),  // deep blue
        Color(hex: 0xE69F00),  // orange
        Color(hex: 0x999999),  // grey
    ]

    static func color(_ index: Int) -> Color { all[((index % all.count) + all.count) % all.count] }
}

private extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
