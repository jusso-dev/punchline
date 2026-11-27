import SwiftUI

enum PunchlinePalette {
    static func color(named name: String) -> Color {
        switch name.lowercased() {
        case "orange": return .orange
        case "teal": return .teal
        case "pink": return .pink
        case "purple": return .purple
        case "green": return .green
        case "blue": return .blue
        case "red": return .red
        case "amber", "yellow": return Color(red: 0.88, green: 0.58, blue: 0.08)
        default: return .indigo
        }
    }
}
