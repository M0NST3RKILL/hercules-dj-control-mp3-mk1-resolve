import SwiftUI

/// Blackmagic Design / DaVinci Resolve inspired dark studio palette & reusable styles.
enum StudioTheme {
    static let canvas = Color(red: 0.086, green: 0.090, blue: 0.102)      // #16171A
    static let panel = Color(red: 0.114, green: 0.122, blue: 0.137)       // #1D1F23
    static let elevated = Color(red: 0.149, green: 0.157, blue: 0.176)    // #26282D
    static let surface = Color(red: 0.184, green: 0.196, blue: 0.220)     // #2F3238
    static let hairline = Color(red: 0.220, green: 0.235, blue: 0.263)    // #383C43
    static let textPrimary = Color(red: 0.91, green: 0.92, blue: 0.94)
    static let textSecondary = Color(red: 0.57, green: 0.60, blue: 0.65)
    static let amber = Color(red: 0.910, green: 0.608, blue: 0.235)       // #E89B3C
    static let blue = Color(red: 0.290, green: 0.639, blue: 1.000)        // #4AA3FF
    static let green = Color(red: 0.247, green: 0.824, blue: 0.431)       // #3FD26E
    static let red = Color(red: 0.878, green: 0.345, blue: 0.333)         // #E05855
}

struct StudioPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(isEnabled ? Color.black : StudioTheme.textSecondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isEnabled ? StudioTheme.amber.opacity(configuration.isPressed ? 0.82 : 1.0) : StudioTheme.elevated)
            )
    }
}

struct StudioSecondaryButtonStyle: ButtonStyle {
    var active: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(active ? .black : StudioTheme.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(active ? StudioTheme.amber : StudioTheme.elevated.opacity(configuration.isPressed ? 0.7 : 1.0))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(active ? StudioTheme.amber : StudioTheme.hairline, lineWidth: 1)
            )
    }
}

struct StudioCard<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        content
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(StudioTheme.panel)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(StudioTheme.hairline.opacity(0.8), lineWidth: 1)
            )
    }
}
