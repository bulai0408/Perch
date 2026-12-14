import SwiftUI

/// Bar and big-number colour band, by **used**: < 70 % ink,
/// 70–89 % warn, ≥ 90 % bad.
enum BarTone: Equatable, Sendable {
    case ink, warn, bad

    /// The tone for a window that is `used` percent used.
    static func of(used: Double) -> BarTone {
        switch QuotaFormat.level(used: used) {
        case 0: .ink
        case 1: .warn
        default: .bad
        }
    }

    var color: Color {
        switch self {
        case .ink: Color("ink")
        case .warn: Color("warn")
        case .bad: Color("bad")
        }
    }

    /// The window value and the hero number turn bad only at ≥ 90 %.
    var numberColor: Color { self == .bad ? Color("bad") : Color("ink") }
}
