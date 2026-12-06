import SwiftUI
import Foundation
#if canImport(CoreText)
import CoreText
#endif

/// THE DESIGN VALUES, LIVE.
///
/// Every value `S` hands out is read through here: the colours, the type
/// sizes, the font, the corner radii and the gap. Each has a default compiled
/// in, which is what every build uses. A DEBUG build can also be handed new
/// values while it runs (`TokenWatch`, in the app target), and the screen is
/// redrawn with them in under a second.
///
/// That is the whole design loop on Linux. There are no SwiftUI previews here
/// and no hot reload, because both need Xcode; a value read at draw time is the
/// one thing that can change without a build. The phone is mirrored onto the
/// laptop, so the edit and the result sit side by side.
///
/// LOCKED, NOT ISOLATED. `S` is read from views and from plain functions alike,
/// and a main actor box would make every one of those reads an `await`. The
/// values are written once per edit and read thousands of times, so a lock is
/// the cheap end of it.
public final class Tokens: @unchecked Sendable {
    public static let shared = Tokens()

    private let lock = NSLock()
    private var values: [String: Any] = [:]

    /// Replaces every live value at once, from a decoded `tokens.json`. Keys
    /// not in the file fall back to the compiled default, so deleting a line
    /// is how a value is put back.
    public func replace(with json: [String: Any]) {
        lock.lock(); defer { lock.unlock() }
        values = json
    }

    public func number(_ key: String, _ fallback: CGFloat) -> CGFloat {
        lock.lock(); defer { lock.unlock() }
        if let value = values[key] as? NSNumber { return CGFloat(value.doubleValue) }
        return fallback
    }

    public func string(_ key: String, _ fallback: String) -> String {
        lock.lock(); defer { lock.unlock() }
        return values[key] as? String ?? fallback
    }

    /// `#rrggbb`, the way the canvas writes them.
    public func color(_ key: String, _ fallback: Color) -> Color {
        guard let hex = Tokens.hex(string(key, "")) else { return fallback }
        return Color(red: hex.0, green: hex.1, blue: hex.2)
    }

    static func hex(_ text: String) -> (Double, Double, Double)? {
        var text = text.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        return (Double((value >> 16) & 0xFF) / 255,
                Double((value >> 8) & 0xFF) / 255,
                Double(value & 0xFF) / 255)
    }
}

public extension S {
    /// THE ONE WAY TEXT IS SET. Every `.font` in the app comes through here, so
    /// the family is one token: `Archivo`, or `system` to compare against the
    /// font the app had before.
    ///
    /// Fixed size, like the `.system(size:)` it replaced: the layout is drawn
    /// to the point, and a size that follows Dynamic Type would move rows the
    /// drag arithmetic counts in.
    static func font(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        // ALL TEXT BOLD (his ask, 2026-10-11): nothing lighter than `floor`,
        // bold by default; hierarchy is size and black against bold.
        let weight = Fonts.atLeast(Fonts.heavier(weight, by: Int(Tokens.shared.number("bolder", 1))),
                                   Fonts.ladder[min(5, max(0, Int(Tokens.shared.number("floor", 3))))])
        let family = Tokens.shared.string("font", "Archivo SemiCondensed")
        guard family.hasPrefix("Archivo"), Fonts.registered else {
            return .system(size: size, weight: weight)
        }
        let width = family.dropFirst("Archivo".count).trimmingCharacters(in: .whitespaces)
        return .custom(Fonts.postScriptName(width: width, weight: weight), fixedSize: size)
    }
}

/// Archivo, bundled as static faces cut from the variable font, because a
/// variable font's axes cannot be picked reliably from SwiftUI: six weights at
/// three widths. SemiCondensed (87.5) is the default since 2026-10-11, his ask
/// for "a more compact font" - the same typeface narrower, so the text can be
/// set bigger in the same room without becoming a different design. Normal
/// (100) and Condensed (75) are there to compare, by token.
public enum Fonts {
    nonisolated(unsafe) static var registered = false

    /// `ArchivoRoman-Bold`, `ArchivoRoman-SemiCondensedBold`, and at regular
    /// weight with a width, just `ArchivoRoman-SemiCondensed`: that is how the
    /// instancer names them.
    static func postScriptName(width: String, weight: Font.Weight) -> String {
        let face = Fonts.face(weight)
        if width.isEmpty { return "ArchivoRoman-" + face }
        return "ArchivoRoman-" + width + (face == "Regular" ? "" : face)
    }

    /// EVERY WEIGHT, A STEP HEAVIER, his "bolder" (2026-10-11), as one token
    /// rather than a sweep through 110 calls. Clamped at black.
    static let ladder: [Font.Weight] = [.regular, .medium, .semibold, .bold, .heavy, .black]

    static func atLeast(_ weight: Font.Weight, _ floor: Font.Weight) -> Font.Weight {
        guard let a = ladder.firstIndex(of: weight), let b = ladder.firstIndex(of: floor) else { return weight }
        return ladder[max(a, b)]
    }

    static func heavier(_ weight: Font.Weight, by steps: Int) -> Font.Weight {
        guard steps != 0, let at = ladder.firstIndex(of: weight) else { return weight }
        return ladder[min(max(at + steps, 0), ladder.count - 1)]
    }

    /// The nearest face we ship. Thin and light have no face; nothing in the
    /// app is drawn lighter than regular.
    static func face(_ weight: Font.Weight) -> String {
        switch weight {
        case .black: return "Black"
        case .heavy: return "ExtraBold"
        case .bold: return "Bold"
        case .semibold: return "SemiBold"
        case .medium: return "Medium"
        default: return "Regular"
        }
    }

    /// Once, at launch. A face that fails to register leaves the system font
    /// in its place, so a broken bundle costs the look and nothing else.
    public static func register() {
        #if canImport(CoreText)
        guard !registered,
              let urls = Bundle.module.urls(forResourcesWithExtension: "ttf",
                                            subdirectory: "Fonts"),
              !urls.isEmpty else { return }
        for url in urls {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        registered = true
        #endif
    }
}
