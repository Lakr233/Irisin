import LRUCache

@MainActor
enum MarkdownContentLocale {
    private struct LanguageRunsKey: Hashable, Sendable { let localeIdentifier: String; let text: String }
    private enum Script: String { case kana = "ja", hangul = "ko", han = "", arabic = "ar", hebrew = "he" }

    private static let cache = LRUCache<LanguageRunsKey, [(NSRange, String)]>(countLimit: 2048)
    private static var cjkLanguageByLocale: [String: String] = [:]
    private static let tokenBoundaryCharacters = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters).union(.symbols)

    /// Resolves fallback fonts per script, then drops `.coreTextLanguage` where shaping no longer needs it.
    static func resolveFonts(in attributedString: NSMutableAttributedString, fallbackLocale: Locale) {
        guard attributedString.length > 0 else { return }
        let raw = attributedString.string, fullRange = NSRange(location: 0, length: attributedString.length)
        guard !raw.utf8.allSatisfy({ $0 < 0x80 }) else {
            attributedString.fixAttributes(in: fullRange)
            return
        }
        let runs = cachedLanguageRuns(for: raw, fallbackLocale: fallbackLocale)
        for (range, language) in runs {
            attributedString.addAttribute(.coreTextLanguage, value: language, range: range)
        }
        attributedString.fixAttributes(in: fullRange)
        for (range, language) in runs where !affectsShaping(language) {
            attributedString.removeAttribute(.coreTextLanguage, range: range)
        }
    }

    /// Simplified Chinese and Japanese carry locale in the resolved font; Traditional Chinese, Korean, Arabic, and Hebrew keep it for shaping.
    static func affectsShaping(_ language: String) -> Bool {
        language != "zh-Hans" && language != "ja"
    }

    /// Folds `zh`/`zh_CN`/`zh_SG` -> `"zh-Hans"` and `zh_TW`/`zh-Hant` -> `"zh-Hant"` while keeping HK/MO/etc. Traditional regions.
    @available(iOS 16, *)
    static func normalizedLanguage(_ language: Locale.Language) -> String {
        if language.languageCode == .japanese {
            return "ja"
        }
        if language.languageCode == .korean {
            return "ko"
        }
        guard language.languageCode == .chinese else { return "zh-Hans" }
        let script = language.script ?? Locale.Language(identifier: language.maximalIdentifier).script
        guard script == .hanTraditional else { return "zh-Hans" }
        guard let region = language.region, region != .taiwan else { return "zh-Hant" }
        return "zh-Hant-\(region.identifier)"
    }

    /// ``normalizedLanguage(_:)`` for iOS 15, which has no `Locale.Language`: the identifier's own
    /// components, and Chinese without a script is Traditional only where its likely subtags say so
    /// (Taiwan, Hong Kong, Macau).
    static func normalizedLanguage(identifier: String) -> String {
        let parts = Locale.components(fromIdentifier: identifier)
        switch parts[NSLocale.Key.languageCode.rawValue] {
        case "ja":
            return "ja"
        case "ko":
            return "ko"
        case "zh":
            break
        default:
            return "zh-Hans"
        }
        let region = parts[NSLocale.Key.countryCode.rawValue]
        let script = parts[NSLocale.Key.scriptCode.rawValue]
            ?? (["TW", "HK", "MO"].contains(region ?? "") ? "Hant" : "Hans")
        guard script == "Hant" else {
            return "zh-Hans"
        }
        guard let region, region != "TW" else {
            return "zh-Hant"
        }
        return "zh-Hant-\(region)"
    }

    private static func preferredCJKLanguageIdentifier(_ locale: Locale) -> String {
        if let cached = cjkLanguageByLocale[locale.identifier] {
            return cached
        }
        let language: String = if #available(iOS 16, *) {
            normalizedLanguage(locale.language)
        } else {
            normalizedLanguage(identifier: locale.identifier)
        }
        cjkLanguageByLocale[locale.identifier] = language
        return language
    }

    private static func cachedLanguageRuns(for string: String, fallbackLocale: Locale) -> [(NSRange, String)] {
        let fallbackCJK = preferredCJKLanguageIdentifier(fallbackLocale)
        return cache.getOrSet(LanguageRunsKey(localeIdentifier: fallbackLocale.identifier, text: string)) {
            var runs: [(NSRange, String)] = []
            var tokenStartRun = 0, offset = 0
            var inToken = false, tokenHasHan = false, tokenHasKana = false, tokenHasHangul = false

            func append(_ range: NSRange, _ language: String) {
                if let last = runs.last, last.1 == language, last.0.upperBound == range.location {
                    runs[runs.count - 1].0.length += range.length
                } else {
                    runs.append((range, language))
                }
            }

            func flushToken() {
                guard inToken else { return }
                defer { inToken = false; tokenHasHan = false; tokenHasKana = false; tokenHasHangul = false }
                guard tokenHasHan else { return }
                let hanLanguage = tokenHasKana ? "ja" : tokenHasHangul ? "ko" : fallbackCJK
                let mergeStart = max(0, tokenStartRun - 1)
                var write = mergeStart
                for read in mergeStart ..< runs.count {
                    var entry = runs[read]
                    if read >= tokenStartRun, entry.1.isEmpty {
                        entry.1 = hanLanguage
                    }
                    if write > mergeStart, runs[write - 1].1 == entry.1, runs[write - 1].0.upperBound == entry.0.location {
                        runs[write - 1].0.length += entry.0.length
                    } else {
                        runs[write] = entry
                        write += 1
                    }
                }
                runs.removeSubrange(write ..< runs.count)
            }

            for character in string {
                let length = character.utf16.count
                var isBoundary = true, hasHan = false
                var script: Script?
                for scalar in character.unicodeScalars {
                    if isBoundary, !tokenBoundaryCharacters.contains(scalar) {
                        isBoundary = false
                    }
                    switch Self.script(of: scalar.value) {
                    case .kana: script = .kana
                    case .hangul: if script != .kana {
                            script = .hangul
                        }
                    case .han: hasHan = true
                    case .arabic: if script != .kana, script != .hangul {
                            script = .arabic
                        }
                    case .hebrew: if script == nil {
                            script = .hebrew
                        }
                    case nil: break
                    }
                }
                let range = NSRange(location: offset, length: length)
                offset += length
                if isBoundary {
                    flushToken()
                    let lang = (script == .kana || script == .hangul) ? script?.rawValue
                        : (hasHan ? fallbackCJK : script?.rawValue)
                    if let lang {
                        append(range, lang)
                    }
                    continue
                }
                if !inToken {
                    inToken = true; tokenStartRun = runs.count
                }
                if script == .kana {
                    tokenHasKana = true
                }
                if script == .hangul {
                    tokenHasHangul = true
                }
                if hasHan {
                    tokenHasHan = true
                    append(range, "")
                } else if let lang = script?.rawValue {
                    append(range, lang)
                }
            }
            flushToken()
            return runs
        }
    }

    private static func script(of value: UInt32) -> Script? {
        switch value {
        case 0x3040 ... 0x30FF, 0x31F0 ... 0x31FF, 0xFF66 ... 0xFF9D: .kana
        case 0x1100 ... 0x11FF, 0x3130 ... 0x318F, 0xAC00 ... 0xD7AF: .hangul
        case 0x3400 ... 0x4DBF, 0x4E00 ... 0x9FFF, 0xF900 ... 0xFAFF,
             0x20000 ... 0x2A6DF, 0x2A700 ... 0x2EBEF, 0x30000 ... 0x3134F: .han
        case 0x0600 ... 0x06FF, 0x0750 ... 0x077F, 0x08A0 ... 0x08FF,
             0xFB50 ... 0xFDFF, 0xFE70 ... 0xFEFF: .arabic
        case 0x0590 ... 0x05FF: .hebrew
        default: nil
        }
    }
}
