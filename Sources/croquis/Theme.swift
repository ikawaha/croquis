import AppKit
import SwiftUI

/// croquis's design, the same names and values as the design system "croquis"
/// (tone and manner B, 静かな道具): the tools stay quiet, as part of macOS,
/// and only the marks stand out. One accent; every other colour belongs to
/// the marks. Every screen takes its colours, type, radii and shadows from
/// here, not from values of its own.
enum Theme {
    // MARK: Colours, light and dark appearance

    /// The ground of the windows and of the list.
    static let surface = Color(nsColor: Palette.surface)
    /// Bars, the column of tools, popovers and menus: a step above the ground.
    static let surfaceRaised = Color(nsColor: Palette.surfaceRaised)
    /// Where the picture lies in the drawing window: a step below, so that
    /// the picture floats.
    static let surfaceStage = Color(nsColor: Palette.surfaceStage)
    /// Text and headings.
    static let ink = Color(nsColor: Palette.ink)
    /// What is said aside: dates, days left, explanations.
    static let inkMuted = Color(nsColor: Palette.inkMuted)
    /// Pictures of tools not chosen, and those at the top right.
    static let inkIcon = Color(nsColor: Palette.inkIcon)
    /// The 0.5pt edges, in place of shadows.
    static let hairline = Color(nsColor: Palette.hairline)
    /// 藍鼠, the one accent: what is chosen, pins, 元に戻す, focus. Nothing
    /// else.
    static let accent = Color(nsColor: Palette.accent)
    /// Under what is chosen, with `accent`.
    static let accentSoft = Color(nsColor: Palette.accentSoft)
    /// Text and pictures on a fill of `accent`: white on the dark 藍鼠 of the
    /// light appearance, near black on the pale one of the dark appearance.
    static let onAccent = Color(nsColor: Palette.onAccent)

    enum Palette {
        static let surface = adaptive(0xF6F6F4, 0x1E1E20)
        static let surfaceRaised = adaptive(0xFBFBFB, 0x2A2A2D)
        static let surfaceStage = adaptive(0xF2F2F4, 0x161618)
        static let ink = adaptive(0x1C1C1E, 0xECECEF)
        static let inkMuted = adaptive(0x55555A, 0xA1A1A6)
        static let inkIcon = adaptive(0x6B6B70, 0x8E8E93)
        static let hairline = adaptive(0xDCDCE0, 0x3A3A3E)
        static let accent = adaptive(0x3557B7, 0x9DB4FF)
        static let onAccent = adaptive(0xFFFFFF, 0x161618)
        static let accentSoft = NSColor(name: nil) { a in
            isDark(a)
                ? NSColor(srgbRed: 157 / 255, green: 180 / 255, blue: 1, alpha: 0.18)
                : NSColor(srgbRed: 53 / 255, green: 87 / 255, blue: 183 / 255, alpha: 0.13)
        }

        private static func adaptive(_ light: UInt32, _ dark: UInt32) -> NSColor {
            NSColor(name: nil) { a in rgb(isDark(a) ? dark : light) }
        }

        private static func isDark(_ a: NSAppearance) -> Bool {
            a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        }

        static func rgb(_ v: UInt32) -> NSColor {
            NSColor(
                srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        }
    }

    // MARK: Type: Hiragino Sans only, weights 200, 400 and 600

    enum Font {
        static let display = SwiftUI.Font.system(size: 44, weight: .ultraLight)
        static let title = SwiftUI.Font.system(size: 15, weight: .semibold)
        static let body = SwiftUI.Font.system(size: 13)
        static let bodyStrong = SwiftUI.Font.system(size: 13, weight: .semibold)
        static let label = SwiftUI.Font.system(size: 12)
        static let caption = SwiftUI.Font.system(size: 11)
    }

    // MARK: Shape

    enum Space {
        static let s1: CGFloat = 4
        static let s2: CGFloat = 8
        static let s3: CGFloat = 16
        static let s4: CGFloat = 24
    }

    enum Radius {
        /// Buttons, the capture button, fields.
        static let sm: CGFloat = 6
        /// Under a chosen tool, toasts, menus.
        static let md: CGFloat = 8
        /// Window samples, popovers.
        static let lg: CGFloat = 11
    }

    enum Stroke {
        static let hairline: CGFloat = 0.5
        static let icon: CGFloat = 2.25
        static let mark: CGFloat = 3
    }
}

extension View {
    /// What floats (popovers, window samples): a hairline edge and a faint,
    /// wide shadow.
    func floatingShadow() -> some View {
        self
            .shadow(color: .black.opacity(0.18), radius: 0.5)
            .shadow(color: Color(red: 20 / 255, green: 20 / 255, blue: 30 / 255).opacity(0.10), radius: 20, y: 18)
    }

    /// The toast's shadow.
    func toastShadow() -> some View {
        self
            .shadow(color: .black.opacity(0.15), radius: 0.5)
            .shadow(color: Color(red: 20 / 255, green: 20 / 255, blue: 30 / 255).opacity(0.10), radius: 12, y: 8)
    }
}
