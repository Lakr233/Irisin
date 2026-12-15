public extension CTLine {
    func glyphRuns() -> [CTRun] {
        CTLineGetGlyphRuns(self) as! [CTRun]
    }
}

public extension CTRun {
    var attributes: [NSAttributedString.Key: Any] {
        (CTRunGetAttributes(self) as? [NSAttributedString.Key: Any]) ?? [:]
    }
}

extension CTRun {
    /// Zero-bridging attribute lookup for draw hot paths.
    func attributeValue(for key: CFString) -> AnyObject? {
        guard let value = CFDictionaryGetValue(CTRunGetAttributes(self), Unmanaged.passUnretained(key).toOpaque()) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(value).takeUnretainedValue()
    }
}

public extension NSAttributedString.Key {
    @inline(__always) static let coreTextRunDelegate = NSAttributedString.Key(rawValue: kCTRunDelegateAttributeName as String)
}

extension NSAttributedString.Key {
    static let contextView = NSAttributedString.Key("contextView")
    static let blockquoteGroup = NSAttributedString.Key("blockquoteGroup")
    static let coreTextLanguage = NSAttributedString.Key(kCTLanguageAttributeName as String)
}
