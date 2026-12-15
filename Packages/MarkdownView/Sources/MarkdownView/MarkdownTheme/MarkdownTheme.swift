import Foundation
import Litext

public struct MarkdownTheme: Equatable, @unchecked Sendable {
    public struct Fonts: Equatable, @unchecked Sendable {
        public var body: UIFont
        public var codeInline: UIFont
        public var bold: UIFont
        public var italic: UIFont
        public var code: UIFont
        public var largeTitle: UIFont
        public var title: UIFont
        public var footnote: UIFont

        public init() {
            let body = UIFont.defaultBody
            let bold = body.bold
            self.body = body
            codeInline = .monospacedSystemFont(ofSize: body.pointSize * MarkdownTheme.codeInlineScale, weight: .regular)
            self.bold = bold
            italic = body.italic
            code = .monospacedSystemFont(ofSize: ceil(body.pointSize * MarkdownTheme.codeScale), weight: .regular)
            largeTitle = bold
            title = bold
            footnote = .defaultFootnote
        }
    }

    public struct Colors: Equatable, @unchecked Sendable {
        public var body: UIColor
        public var highlight: UIColor
        public var emphasis: UIColor
        public var code: UIColor
        public var codeBackground = CodeBlockDefaults.background
        public var codeBlockBackground = CodeBlockDefaults.background
        public var codeBlockBarBackground = CodeBlockDefaults.barBackground
        public var selectionBackground: UIColor?

        public init() {
            let label = UIColor.label
            let accent = UIColor.defaultAccent
            body = label
            highlight = accent
            emphasis = accent
            code = label
            selectionBackground = accent.withAlphaComponent(0.2)
        }
    }

    public struct Spacings: Equatable, Sendable {
        public var final: CGFloat = 16
        public var general: CGFloat = 8
        public var list: CGFloat = 8
        public var cell: CGFloat = 32
        public var paragraph: CGFloat = 16
        public var headingBefore: CGFloat = 16
    }

    public struct Sizes: Equatable, Sendable {
        public var bullet: CGFloat = 4
    }

    public struct Table: Equatable, @unchecked Sendable {
        public var cornerRadius: CGFloat = 8
        public var borderWidth: CGFloat = 1
        public var borderColor: UIColor = .separator
        public var headerBackgroundColor: UIColor = .systemGray6
        public var cellBackgroundColor: UIColor = .clear
        public var stripeCellBackgroundColor: UIColor = .systemGray.withAlphaComponent(0.03)
    }

    public var fonts: Fonts = .init()
    public var colors: Colors = .init()
    public var spacings: Spacings = .init()
    public var sizes: Sizes = .init()
    public var table: Table = .init()

    public init() {}
}

enum CodeBlockDefaults {
    static let background = UIColor(light: UIColor.black.withAlphaComponent(0.05), dark: UIColor.white.withAlphaComponent(0.1))
    static let barBackground = background
}

public extension MarkdownTheme {
    @MainActor static var `default`: MarkdownTheme = .init()
    static let codeScale = 0.85
    static let codeInlineScale = 1.0

    static var defaultValueFont: Fonts {
        Fonts()
    }

    static var defaultValueColor: Colors {
        Colors()
    }

    static var defaultValueSpacing: Spacings {
        Spacings()
    }

    static var defaultValueSize: Sizes {
        Sizes()
    }

    static var defaultValueTable: Table {
        Table()
    }

    enum FontScale: String, CaseIterable {
        case tiny, small, middle, large, huge

        public var offset: Int {
            switch self {
            case .tiny: -4
            case .small: -2
            case .middle: 0
            case .large: 2
            case .huge: 4
            }
        }

        public func scale(_ font: UIFont) -> UIFont {
            font.withSize(max(4, font.pointSize + CGFloat(offset)))
        }
    }

    mutating func scaleFont(by scale: FontScale) {
        let base = Self.defaultValueFont
        fonts.body = scale.scale(base.body)
        fonts.codeInline = scale.scale(base.codeInline)
        fonts.bold = scale.scale(base.bold)
        fonts.italic = scale.scale(base.italic)
        fonts.code = scale.scale(base.code)
        fonts.largeTitle = scale.scale(base.largeTitle)
        fonts.title = scale.scale(base.title)
    }

    mutating func align(to pointSize: CGFloat) {
        fonts.body = fonts.body.withSize(pointSize)
        fonts.codeInline = fonts.codeInline.withSize(pointSize * Self.codeInlineScale)
        fonts.bold = fonts.bold.withSize(pointSize).bold
        fonts.italic = fonts.italic.withSize(pointSize)
        fonts.code = fonts.code.withSize(pointSize * Self.codeScale)
        fonts.largeTitle = fonts.largeTitle.withSize(pointSize).bold
        fonts.title = fonts.title.withSize(pointSize).bold
    }
}
