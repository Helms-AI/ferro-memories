import FerroUIThemeKit
import SwiftUI

/// What the optional style file of a theme chose for the parts that this app draws.
/// Nil means that the file says nothing, so the app keeps its own look.
struct StyleChoices: Sendable, Equatable {
    /// The colours of a saved record, as in any code.
    struct CodeColors: Sendable, Equatable {
        var key: Color?
        var string: Color?
        var number: Color?
        var keyword: Color?
    }

    var hoverBg: String?
    var pressedBg: String?
    var selectedBg: String?
    var selectedFg: String?
    var overlayBg: String?
    var link: String?
    var code = CodeColors()
    var cardRadius: CGFloat?
    var panelRadius: CGFloat?
    var borderWidth: CGFloat?
    var focusWidth: CGFloat?
    var focusOffset: CGFloat?
    var bodySize: CGFloat?
    var captionSize: CGFloat?
    var codeSize: CGFloat?
    var headingSize: CGFloat?
    var headingWeight: Font.Weight?
    var labelWeight: Font.Weight?
    var iconWeight: Font.Weight?
    /// Line heights and letter spacing are multiples of the text size.
    var bodyLineHeight: CGFloat?
    var headingLineHeight: CGFloat?
    var headingTracking: CGFloat?
    var disabledOpacity: Double?
    var pressScale: CGFloat?
    var curve: MotionCurve?

    /// The app's buttons react as macOS draws them, unless the file says how.
    var changesButtons: Bool { hoverBg != nil || pressedBg != nil || disabledOpacity != nil || pressScale != nil }

    init(_ style: FerroThemeStyle? = nil) {
        guard let style else { return }
        let tokens = style.tokens
        func value<Value>(_ key: FerroThemeStyleTokens.Key, _ path: KeyPath<FerroThemeStyleTokens, Value>) -> Value? {
            style.sets(key) ? tokens[keyPath: path] : nil
        }
        func points(_ key: FerroThemeStyleTokens.Key, _ path: KeyPath<FerroThemeStyleTokens, Int>) -> CGFloat? {
            value(key, path).map { CGFloat($0) }
        }
        func share(_ key: FerroThemeStyleTokens.Key, _ path: KeyPath<FerroThemeStyleTokens, Int>) -> CGFloat? {
            value(key, path).map { CGFloat($0) / 100 }
        }
        func color(_ key: FerroThemeStyleTokens.Key, _ path: KeyPath<FerroThemeStyleTokens, String>) -> Color? {
            value(key, path).map { Color(ferroHex: $0) }
        }

        hoverBg = value(.hoverBg, \.hoverBg)
        pressedBg = value(.pressedBg, \.pressedBg)
        selectedBg = value(.selectedBg, \.selectedBg)
        selectedFg = value(.selectedFg, \.selectedFg)
        overlayBg = value(.overlayBg, \.overlayBg)
        link = value(.link, \.link)
        code = CodeColors(
            key: color(.codeType, \.codeType), string: color(.codeString, \.codeString),
            number: color(.codeNumber, \.codeNumber), keyword: color(.codeKeyword, \.codeKeyword)
        )
        // A larger corner would cut into the text, which starts 10 points from the edge of a card and 14 from that of a form.
        cardRadius = points(.radiusMd, \.radiusMd).map { min($0, 28) }
        panelRadius = points(.radiusLg, \.radiusLg).map { min($0, 40) }
        borderWidth = points(.borderWidthPx, \.borderWidthPx)
        focusWidth = points(.focusRingWidthPx, \.focusRingWidthPx)
        focusOffset = points(.focusRingOffsetPx, \.focusRingOffsetPx)
        bodySize = points(.bodySizePx, \.bodySizePx)
        captionSize = points(.captionSizePx, \.captionSizePx)
        codeSize = points(.codeSizePx, \.codeSizePx)
        headingSize = points(.headingSizePx, \.headingSizePx)
        headingWeight = value(.headingWeight, \.headingWeight).map(Font.Weight.init(css:))
        labelWeight = value(.labelWeight, \.labelWeight).map(Font.Weight.init(css:))
        iconWeight = share(.iconStrokePercent, \.iconStrokePercent).map(Font.Weight.init(iconStroke:))
        bodyLineHeight = share(.bodyLineHeightPercent, \.bodyLineHeightPercent)
        headingLineHeight = share(.headingLineHeightPercent, \.headingLineHeightPercent)
        headingTracking = value(.headingTracking, \.headingTracking).map {
            switch $0 {
            case .tight: -0.02
            case .normal: 0
            case .wide: 0.04
            }
        }
        disabledOpacity = share(.disabledOpacityPercent, \.disabledOpacityPercent).map { Double($0) }
        pressScale = share(.pressScalePercent, \.pressScalePercent)
        curve = value(.motionEasing, \.motionEasing).flatMap(MotionCurve.init(css:))
    }
}

/// How an animation speeds up and slows down: the control points of a CSS `cubic-bezier`.
struct MotionCurve: Sendable, Equatable {
    let x1: Double
    let y1: Double
    let x2: Double
    let y2: Double

    init?(css: String) {
        let text = css.filter { !$0.isWhitespace }
        guard text.hasPrefix("cubic-bezier("), text.hasSuffix(")") else { return nil }
        let parts = text.dropFirst("cubic-bezier(".count).dropLast().split(separator: ",", omittingEmptySubsequences: false)
        let values = parts.compactMap { Double($0) }
        guard parts.count == 4, values.count == 4, values.allSatisfy(\.isFinite), (0...1).contains(values[0]), (0...1).contains(values[2]) else { return nil }
        (x1, y1, x2, y2) = (values[0], values[1], values[2], values[3])
    }

    func animation(seconds: Double) -> Animation { .timingCurve(x1, y1, x2, y2, duration: seconds) }
}

extension Font.Weight {
    /// A CSS weight from 400 to 800.
    init(css weight: Int) {
        self = switch weight {
        case ..<450: .regular
        case ..<550: .medium
        case ..<650: .semibold
        case ..<750: .bold
        default: .heavy
        }
    }

    /// Symbols take their line width from the font. The usual width is 1.5.
    init(iconStroke width: CGFloat) {
        self = switch width {
        case ..<1.25: .light
        case ..<1.45: .regular
        case ..<1.65: .medium
        case ..<1.9: .semibold
        case ..<2.2: .bold
        default: .heavy
        }
    }
}

// MARK: - Text sizes

/// Text that people read. The raw value is the size without a style file.
enum TextSize: CGFloat, CaseIterable {
    /// The search box has a fixed height, so a style file leaves it alone.
    case question = 18
    case lead = 14, reading = 13.5, body = 13
    case detail = 12.5, caption = 12, note = 11.5

    /// Space between lines without a style file.
    var lineSpacing: CGFloat { self == .lead ? 4 : 3 }
}

/// Words on controls. Controls have a fixed height, so these keep their size.
enum LabelSize: CGFloat, CaseIterable {
    case control = 12, tab = 11.5, field = 11
}

enum HeadingSize: CGFloat, CaseIterable {
    case hero = 26, screen = 20, title = 18, card = 17, section = 15
}

enum CodeSize: CGFloat, CaseIterable {
    case title = 14, folder = 13, name = 12.5, path = 12, field = 11.5
}

/// A symbol's size, and its weight without a style file.
struct IconSize: Sendable {
    let points: CGFloat
    var weight: Font.Weight = .regular

    static let search = IconSize(points: 16)
    static let settings = IconSize(points: 13)
    static let notice = IconSize(points: 11)
    static let pin = IconSize(points: 10)
    static let active = IconSize(points: 11, weight: .bold)
    static let chosen = IconSize(points: 10, weight: .semibold)
    static let tick = IconSize(points: 9.5, weight: .bold)
    static let chevron = IconSize(points: 9, weight: .semibold)
}

// MARK: - A saved record in the colours of code

extension UiThemeStyle {
    /// Names, texts, numbers and fixed words of a JSON record. Without a style file it stays in one colour.
    func colored(record: String) -> AttributedString {
        var styled = AttributedString(record)
        let colors = codeColors
        guard colors != StyleChoices.CodeColors() else { return styled }
        // One pass from left to right, so a number inside a text stays part of that text.
        let parts = #/(?<text>"(?:[^"\\]|\\.)*")(?<name>\s*:)?|(?<number>-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)|(?<word>true|false|null)/#
        for match in record.matches(of: parts) {
            let found = match.output
            let (part, color): (Substring, Color?) = if let number = found.number {
                (number, colors.number)
            } else if let word = found.word {
                (word, colors.keyword)
            } else {
                (found.text ?? "", found.name == nil ? colors.string : colors.key)
            }
            guard let color, let range = Range(part.startIndex..<part.endIndex, in: styled) else { continue }
            styled[range].foregroundColor = color
        }
        return styled
    }
}
