# MarkdownView

The markdown a depiction writes, drawn by `DepictionMarkdownView`. Vendored
from [Lakr233/MarkdownView](https://github.com/Lakr233/MarkdownView) 4.9.3
(`Sources/MarkdownView` and `Sources/MarkdownParser`; MIT, `LICENSE`) and cut
down to what a depiction uses. Upstream draws math through SwiftMath, which
brings fourteen OpenType math fonts (7 MB), and colours code with a lexer of
its own and a grammar per language. A package's description needs neither.

## What changed from upstream

- **No math.** The parser no longer rewrites `$…$` and `$$…$$` into
  placeholders before cmark reads the text, so a dollar sign is a dollar sign.
  `MarkdownInlineNode.math`, `ParseResult.mathContext`, `MathDelimiterScanner`,
  `MathRenderer`, the tap-to-preview sheet and the rendered-image map on
  `MarkdownContent` (`rendered`, `RenderedTextContent`) are gone.
- **No highlighting.** A code block keeps its view, line numbers, its bar
  (Copy, Expand) and its sheet, and draws its text in the theme's code font
  and colour (`CodeViewConfiguration.attributedCode`). `CodeHighlighter`,
  `CodeBlockAction`, `MarkdownContent.highlightMaps`, `MarkdownTheme.Syntax`,
  and `Components/CodeView/Syntax/` are gone, along with the `swift-collections`
  dependency that only `CodeHighlighter` imported.
- **No SwiftUI wrapper or streaming view.** `MarkdownView+SwiftUI`,
  `MarkdownStreamView`, `MarkdownParser+StreamingTail`, and
  `StreamingTailScanner` are gone, so `MarkdownView` links `Litext` without
  `LitextAnimation`.
- **UIKit alone, iOS 15 floor.** Every `#if` is resolved for iOS and removed:
  the AppKit branches, the visionOS checks, and the `Platform*` type aliases,
  which are now the UIKit types they named. `Package.swift` keeps `.iOS(.v15)`
  and `MarkdownContentLocale` preserves its iOS 15 `normalizedLanguage(identifier:)`
  fallback behind `#available(iOS 16, *)`.
- **Only the two library targets.** The watchOS view, the benchmark, the
  catalog app, the tests and the example app were not copied.
- **No string catalog.** The labels of the code and table bars and sheets
  ("Copy", "Download", "Expand", "Table", ...) are `String(localized:)` with
  no bundle, so they resolve against the app's `Localizable.xcstrings`, where
  they are `manual` keys. Upstream's catalog, with its `bundle: .module`, was
  not copied.

## Updating

Apply the cuts to the new upstream tag: drop math, syntax highlighting, the
SwiftUI wrapper, the streaming view/tail scanner, and the string catalog;
resolve every `#if` for iOS and spell the `Platform*` aliases as UIKit types;
keep `.iOS(.v15)` and the iOS 15 `MarkdownContentLocale` fallback; and format
with the repository's `.swiftformat`.
