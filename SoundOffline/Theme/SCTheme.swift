import SwiftUI
import UIKit

enum AppThemeID: String, CaseIterable, Identifiable {
    case scOrange = "sc_orange"
    case monoWhite = "mono_white"
    case monoGrey = "mono_grey"
    case neonViolet = "neon_violet"
    case cyberMint = "cyber_mint"
    case crimsonRed = "crimson_red"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .scOrange: return "SoundCloud Оранжевая"
        case .monoWhite: return "Ч/Б — Чистый Белый"
        case .monoGrey: return "Ч/Б — Серый Графит"
        case .neonViolet: return "Неоновый Фиолет"
        case .cyberMint: return "Кибер-Мята"
        case .crimsonRed: return "Алый Винил"
        }
    }

    var subtitle: String {
        switch self {
        case .scOrange: return "Фирменный чёрно-оранжевый стиль SC"
        case .monoWhite: return "OLED чёрный фон и чисто белые акценты"
        case .monoGrey: return "Строгий монохром в стальных серых тонах"
        case .neonViolet: return "Глубокий ночной фон и электро-фиолет"
        case .cyberMint: return "Тёмный графит и неоново-мятный акцент"
        case .crimsonRed: return "Тёмный винил и насыщенный алый акцент"
        }
    }

    var palette: AppThemePalette {
        switch self {
        case .scOrange:
            return AppThemePalette(
                background: Color(red: 0.067, green: 0.067, blue: 0.067),
                surface: Color(red: 0.11, green: 0.11, blue: 0.11),
                surfaceElevated: Color(red: 0.15, green: 0.15, blue: 0.15),
                tabBar: Color(red: 0.08, green: 0.08, blue: 0.08),
                divider: Color(red: 0.18, green: 0.18, blue: 0.18),
                accent: Color(red: 1.0, green: 0.333, blue: 0.0),
                onAccent: .white,
                textSecondary: Color(red: 0.60, green: 0.60, blue: 0.60),
                textMuted: Color(red: 0.42, green: 0.42, blue: 0.42),
                waveformUnplayedUpper: Color.white.opacity(0.88),
                waveformUnplayedLower: Color.white.opacity(0.32)
            )
        case .monoWhite:
            return AppThemePalette(
                background: Color(red: 0.035, green: 0.035, blue: 0.035),
                surface: Color(red: 0.09, green: 0.09, blue: 0.09),
                surfaceElevated: Color(red: 0.14, green: 0.14, blue: 0.14),
                tabBar: Color(red: 0.05, green: 0.05, blue: 0.05),
                divider: Color(red: 0.18, green: 0.18, blue: 0.18),
                accent: Color(red: 0.96, green: 0.96, blue: 0.96),
                onAccent: Color(red: 0.05, green: 0.05, blue: 0.05),
                textSecondary: Color(red: 0.62, green: 0.62, blue: 0.62),
                textMuted: Color(red: 0.42, green: 0.42, blue: 0.42),
                waveformUnplayedUpper: Color.white.opacity(0.28),
                waveformUnplayedLower: Color.white.opacity(0.13)
            )
        case .monoGrey:
            return AppThemePalette(
                background: Color(red: 0.05, green: 0.05, blue: 0.055),
                surface: Color(red: 0.10, green: 0.10, blue: 0.105),
                surfaceElevated: Color(red: 0.15, green: 0.15, blue: 0.16),
                tabBar: Color(red: 0.065, green: 0.065, blue: 0.07),
                divider: Color(red: 0.19, green: 0.19, blue: 0.20),
                accent: Color(red: 0.66, green: 0.68, blue: 0.72),
                onAccent: Color(red: 0.06, green: 0.06, blue: 0.07),
                textSecondary: Color(red: 0.56, green: 0.57, blue: 0.60),
                textMuted: Color(red: 0.39, green: 0.40, blue: 0.43),
                waveformUnplayedUpper: Color.white.opacity(0.24),
                waveformUnplayedLower: Color.white.opacity(0.11)
            )
        case .neonViolet:
            return AppThemePalette(
                background: Color(red: 0.047, green: 0.039, blue: 0.075),
                surface: Color(red: 0.09, green: 0.078, blue: 0.137),
                surfaceElevated: Color(red: 0.137, green: 0.118, blue: 0.204),
                tabBar: Color(red: 0.06, green: 0.05, blue: 0.095),
                divider: Color(red: 0.19, green: 0.16, blue: 0.27),
                accent: Color(red: 0.635, green: 0.345, blue: 1.0),
                onAccent: .white,
                textSecondary: Color(red: 0.62, green: 0.59, blue: 0.72),
                textMuted: Color(red: 0.43, green: 0.40, blue: 0.52),
                waveformUnplayedUpper: Color.white.opacity(0.84),
                waveformUnplayedLower: Color.white.opacity(0.30)
            )
        case .cyberMint:
            return AppThemePalette(
                background: Color(red: 0.039, green: 0.059, blue: 0.051),
                surface: Color(red: 0.075, green: 0.11, blue: 0.098),
                surfaceElevated: Color(red: 0.115, green: 0.165, blue: 0.148),
                tabBar: Color(red: 0.05, green: 0.075, blue: 0.065),
                divider: Color(red: 0.15, green: 0.22, blue: 0.195),
                accent: Color(red: 0.118, green: 0.843, blue: 0.376),
                onAccent: Color(red: 0.04, green: 0.08, blue: 0.05),
                textSecondary: Color(red: 0.58, green: 0.67, blue: 0.63),
                textMuted: Color(red: 0.39, green: 0.47, blue: 0.44),
                waveformUnplayedUpper: Color.white.opacity(0.84),
                waveformUnplayedLower: Color.white.opacity(0.30)
            )
        case .crimsonRed:
            return AppThemePalette(
                background: Color(red: 0.063, green: 0.039, blue: 0.043),
                surface: Color(red: 0.114, green: 0.075, blue: 0.082),
                surfaceElevated: Color(red: 0.165, green: 0.11, blue: 0.122),
                tabBar: Color(red: 0.078, green: 0.05, blue: 0.055),
                divider: Color(red: 0.22, green: 0.15, blue: 0.165),
                accent: Color(red: 1.0, green: 0.18, blue: 0.33),
                onAccent: .white,
                textSecondary: Color(red: 0.66, green: 0.58, blue: 0.60),
                textMuted: Color(red: 0.46, green: 0.39, blue: 0.41),
                waveformUnplayedUpper: Color.white.opacity(0.84),
                waveformUnplayedLower: Color.white.opacity(0.30)
            )
        }
    }
}

struct AppThemePalette {
    let background: Color
    let surface: Color
    let surfaceElevated: Color
    let tabBar: Color
    let divider: Color
    let accent: Color
    let onAccent: Color
    let textSecondary: Color
    let textMuted: Color
    let waveformUnplayedUpper: Color
    let waveformUnplayedLower: Color
}

enum AppIconOption: String, CaseIterable, Identifiable {
    case primary = "primary"
    case scClassic = "SCIconClassic"
    case scMono = "SCIconMono"

    var id: String { rawValue }

    var alternateIconName: String? {
        switch self {
        case .primary: return nil
        case .scClassic: return "SCIconClassic"
        case .scMono: return "SCIconMono"
        }
    }

    var previewImageName: String {
        switch self {
        case .primary: return "AppIcon60x60@3x.png"
        case .scClassic: return "SCIconClassic@3x.png"
        case .scMono: return "SCIconMono@3x.png"
        }
    }

    var title: String {
        switch self {
        case .primary: return "SoundOffline (Тёмная)"
        case .scClassic: return "SoundCloud (Оригинал)"
        case .scMono: return "SoundCloud (Ч/Б)"
        }
    }

    var subtitle: String {
        switch self {
        case .primary: return "Стандартная тёмная иконка плеера"
        case .scClassic: return "Классическое оранжевое облако SoundCloud"
        case .scMono: return "Монохромное облако под Ч/Б тему"
        }
    }
}

@MainActor
final class ThemeManager: ObservableObject {
    static let shared = ThemeManager()

    @Published var selectedTheme: AppThemeID {
        didSet {
            UserDefaults.standard.set(selectedTheme.rawValue, forKey: "app_theme_id")
            SCTheme.activePalette = selectedTheme.palette
        }
    }

    @Published var currentIcon: AppIconOption = .primary
    @Published var iconErrorMessage: String?

    init() {
        let savedRaw = UserDefaults.standard.string(forKey: "app_theme_id") ?? AppThemeID.scOrange.rawValue
        let initial = AppThemeID(rawValue: savedRaw) ?? .scOrange
        self.selectedTheme = initial
        SCTheme.activePalette = initial.palette
        refreshCurrentIconState()
    }

    func refreshCurrentIconState() {
        let activeName = UIApplication.shared.alternateIconName
        if let activeName, let matched = AppIconOption(rawValue: activeName) {
            currentIcon = matched
        } else {
            currentIcon = .primary
        }
    }

    func selectIcon(_ option: AppIconOption) {
        iconErrorMessage = nil
        guard UIApplication.shared.supportsAlternateIcons else {
            iconErrorMessage = "Устройство не поддерживает смену иконок."
            return
        }
        guard UIApplication.shared.alternateIconName != option.alternateIconName else {
            currentIcon = option
            return
        }
        UIApplication.shared.setAlternateIconName(option.alternateIconName) { [weak self] error in
            Task { @MainActor in
                if let error {
                    self?.iconErrorMessage = "Не удалось сменить иконку: \(error.localizedDescription)"
                } else {
                    self?.currentIcon = option
                }
            }
        }
    }
}

enum SCTheme {
    static var activePalette: AppThemePalette = AppThemeID.scOrange.palette

    static var background: Color { activePalette.background }
    static var surface: Color { activePalette.surface }
    static var surfaceElevated: Color { activePalette.surfaceElevated }
    static var tabBar: Color { activePalette.tabBar }
    static var divider: Color { activePalette.divider }
    static var orange: Color { activePalette.accent }
    static var accent: Color { activePalette.accent }
    static var onAccent: Color { activePalette.onAccent }
    static let textPrimary = Color.white
    static var textSecondary: Color { activePalette.textSecondary }
    static var textMuted: Color { activePalette.textMuted }
    static var waveformUnplayedUpper: Color { activePalette.waveformUnplayedUpper }
    static var waveformUnplayedLower: Color { activePalette.waveformUnplayedLower }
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
