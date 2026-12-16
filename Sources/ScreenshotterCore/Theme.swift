import Foundation

/// Visual theme for previews, pins, toasts, the menu bar icon and the send animation.
/// The candidate app names double as theme names until one becomes the default.
public enum AppTheme: String, Codable, CaseIterable, Sendable {
    case system, quiver, nock, tracer, pewpew

    public var title: String {
        switch self {
        case .system: return "System"
        case .quiver: return "Quiver"
        case .nock: return "Nock"
        case .tracer: return "Tracer"
        case .pewpew: return "PewPew"
        }
    }

    public var tagline: String {
        switch self {
        case .system: return "Plain macOS look"
        case .quiver: return "Leather, brass and a fletched arrow"
        case .nock: return "Native glass, a quiet glide"
        case .tracer: return "Phosphor green on black, CRT pins"
        case .pewpew: return "Arcade colors and a laser bolt"
        }
    }

    public var palette: ThemePalette {
        switch self {
        case .system:
            return ThemePalette(accent: nil, secondary: nil, surface: nil, text: nil, border: nil, borderWidth: 1,
                                font: .system, sendEffect: .glide, pinFrame: .plain)
        case .quiver:
            return ThemePalette(accent: RGBA(0.64, 0.23, 0.16), secondary: RGBA(0.54, 0.37, 0.08),
                                surface: RGBA(1, 0.98, 0.95), text: RGBA(0.16, 0.11, 0.07),
                                border: RGBA(0.42, 0.25, 0.13), borderWidth: 1.5,
                                font: .serif, sendEffect: .arrow, pinFrame: .metalBoard)
        case .nock:
            return ThemePalette(accent: RGBA(0, 0.39, 0.82), secondary: nil, surface: nil, text: nil,
                                border: RGBA(0.78, 0.78, 0.8), borderWidth: 1,
                                font: .system, sendEffect: .glide, pinFrame: .glass)
        case .tracer:
            return ThemePalette(accent: RGBA(0.22, 1, 0.61), secondary: RGBA(0.12, 0.42, 0.29),
                                surface: RGBA(0.02, 0.07, 0.05), text: RGBA(0.84, 1, 0.91),
                                border: RGBA(0.12, 0.42, 0.29), borderWidth: 1.5,
                                font: .mono, sendEffect: .tracer, pinFrame: .crt)
        case .pewpew:
            return ThemePalette(accent: RGBA(1, 0.9, 0), secondary: RGBA(1, 0.24, 0.6),
                                surface: RGBA(0.07, 0.01, 0.12), text: RGBA(1, 0.9, 0),
                                border: RGBA(1, 0.9, 0), borderWidth: 3,
                                font: .rounded, sendEffect: .laser, pinFrame: .handheld)
        }
    }
}

/// Colors and styles of a theme. `nil` colors mean "use the system color".
public struct ThemePalette: Equatable, Sendable {
    public enum Font: Sendable { case system, serif, mono, rounded }
    public enum SendEffect: Sendable { case glide, arrow, tracer, laser }
    public enum PinFrame: Sendable { case plain, metalBoard, glass, crt, handheld }

    public var accent: RGBA?
    public var secondary: RGBA?
    public var surface: RGBA?
    public var text: RGBA?
    public var border: RGBA?
    public var borderWidth: CGFloat
    public var font: Font
    public var sendEffect: SendEffect
    public var pinFrame: PinFrame
}
