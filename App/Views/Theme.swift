import AppKit
import SwiftUI

/// Warm-neutral palette matching the app icon. Every color resolves per appearance
/// so the window follows the system light/dark setting.
enum AgePalette {
    static let canvas = dynamic(light: (245, 244, 237), dark: (28, 27, 25))
    static let surface = dynamic(light: (250, 249, 245), dark: (37, 36, 33))
    static let sunken = dynamic(light: (236, 234, 225), dark: (47, 45, 41))
    static let field = dynamic(light: (255, 255, 253), dark: (24, 23, 21))
    static let border = dynamic(light: (228, 225, 214), dark: (60, 58, 53))

    static let accent = dynamic(light: (201, 100, 66), dark: (222, 124, 90))
    static let onAccent = dynamic(light: (250, 249, 245), dark: (255, 250, 245))
    static let success = dynamic(light: (92, 128, 82), dark: (138, 178, 124))
    static let error = dynamic(light: (181, 51, 51), dark: (236, 104, 96))

    static let textPrimary = dynamic(light: (20, 20, 19), dark: (238, 236, 228))
    static let textSecondary = dynamic(light: (94, 93, 89), dark: (178, 175, 166))
    static let textTertiary = dynamic(light: (135, 134, 127), dark: (128, 126, 118))

    private static func dynamic(light: (Int, Int, Int), dark: (Int, Int, Int)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: CGFloat(rgb.0) / 255,
                green: CGFloat(rgb.1) / 255,
                blue: CGFloat(rgb.2) / 255,
                alpha: 1
            )
        })
    }
}

enum AgeFont {
    static func display(_ size: CGFloat) -> Font { .custom("Georgia", size: size).weight(.medium) }
    static let mono = Font.system(size: 12, design: .monospaced)
    static let monoSmall = Font.system(size: 11, design: .monospaced)
}

extension View {
    func ageCard(highlighted: Bool = false) -> some View {
        background(highlighted ? AgePalette.accent.opacity(0.06) : AgePalette.surface, in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(highlighted ? AgePalette.accent : AgePalette.border, lineWidth: highlighted ? 1.5 : 1)
            }
    }

    func ageFieldSurface(muted: Bool = false, focused: Bool = false) -> some View {
        padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 32)
            .background(muted ? AgePalette.sunken.opacity(0.6) : AgePalette.field, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(focused ? AgePalette.accent.opacity(0.7) : AgePalette.border, lineWidth: 1)
            }
    }
}

/// Section heading used by both panels so their titles line up.
struct PanelTitle<Accessory: View>: View {
    let title: String
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(AgeFont.display(17))
                .foregroundStyle(AgePalette.textPrimary)
            accessory
        }
    }
}

extension PanelTitle where Accessory == EmptyView {
    init(_ title: String) {
        self.init(title: title) { EmptyView() }
    }
}

extension String {
    /// Shows paths relative to `~` so long home-directory prefixes don't crowd the UI.
    var abbreviatingHome: String { (self as NSString).abbreviatingWithTildeInPath }
}
