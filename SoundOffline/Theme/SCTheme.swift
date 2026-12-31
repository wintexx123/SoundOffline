import SwiftUI

enum SCTheme {
    static let background = Color(red: 0.067, green: 0.067, blue: 0.067)       // #111111
    static let surface = Color(red: 0.11, green: 0.11, blue: 0.11)            // #1C1C1C
    static let surfaceElevated = Color(red: 0.15, green: 0.15, blue: 0.15)    // #262626
    static let divider = Color(red: 0.18, green: 0.18, blue: 0.18)            // #2E2E2E
    static let orange = Color(red: 1.0, green: 0.333, blue: 0.0)              // #FF5500
    static let textPrimary = Color.white
    static let textSecondary = Color(red: 0.6, green: 0.6, blue: 0.6)         // #999999
    static let textMuted = Color(red: 0.42, green: 0.42, blue: 0.42)          // #6B6B6B
}

extension Duration {
    static func formatSeconds(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, mins, secs)
        }
        return String(format: "%d:%02d", mins, secs)
    }
}
