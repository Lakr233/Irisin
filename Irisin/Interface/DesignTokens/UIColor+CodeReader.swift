//
//  UIColor+CodeReader.swift
//  Irisin
//
//  Tomorrow (light) and One Dark (dark) palettes for TextReaderController
//  and its shell syntax highlighter.
//

import UIKit

extension UIColor {
    /// Reader canvas behind the text view.
    static let codeBackground = UIColor(
        light: UIColor(hex: 0xFFFFFF),
        dark: UIColor(hex: 0x282C34)
    )

    /// Line-number gutter background beside the text view.
    static let codeGutterBackground = UIColor(
        light: UIColor(hex: 0xEFEFEF),
        dark: UIColor(hex: 0x363941)
    )

    /// Hairline separator between the gutter and the code canvas.
    static let codeGutterHairline = UIColor(
        light: UIColor(hex: 0x8E908C),
        dark: .opaqueSeparator
    )

    /// Unselected line number in the gutter.
    static let codeLineNumber = UIColor(
        light: UIColor(hex: 0x4D4D4C).withAlphaComponent(0.5),
        dark: UIColor(hex: 0xABB2BF).withAlphaComponent(0.5)
    )

    /// Highlight behind the active line in the gutter.
    static let codeSelectedLineBackground = UIColor(
        light: UIColor(hex: 0xEFEFEF),
        dark: UIColor(hex: 0x363941)
    )

    /// Line number for the active selection line.
    static let codeSelectedLineNumber = UIColor(
        light: UIColor(hex: 0x4D4D4C),
        dark: UIColor(hex: 0xABB2BF)
    )

    /// Plain text and unhighlighted tokens.
    static let codeText = UIColor(
        light: UIColor(hex: 0x4D4D4C),
        dark: UIColor(hex: 0xABB2BF)
    )

    /// Shell comments, including shebangs.
    static let codeComment = UIColor(
        light: UIColor(hex: 0x8E908C),
        dark: UIColor(hex: 0x787D87)
    )

    /// Shell operators and punctuation.
    static let codeOperator = UIColor(
        light: UIColor(hex: 0x4D4D4C).withAlphaComponent(0.75),
        dark: UIColor(hex: 0xABB2BF).withAlphaComponent(0.75)
    )

    /// Variable assignment names (`NAME=value`).
    static let codeProperty = UIColor(
        light: UIColor(hex: 0x3E999F),
        dark: UIColor(hex: 0x56B6C2)
    )

    /// Shell commands and builtins.
    static let codeFunction = UIColor(
        light: UIColor(hex: 0x4271AE),
        dark: UIColor(hex: 0x61AFEF)
    )

    /// Quoted strings and backtick command substitutions.
    static let codeString = UIColor(
        light: UIColor(hex: 0x718C00),
        dark: UIColor(hex: 0x98C379)
    )

    /// Numeric literals.
    static let codeNumber = UIColor(
        light: UIColor(hex: 0xF5871F),
        dark: UIColor(hex: 0xE5C07B)
    )

    /// Shell control-flow keywords.
    static let codeKeyword = UIColor(
        light: UIColor(hex: 0x8959A8),
        dark: UIColor(hex: 0xC678DD)
    )

    /// Variable expansions (`$VAR`, `${VAR}`, `$1`, `$@`).
    static let codeVariableBuiltin = UIColor(
        light: UIColor(hex: 0xC82829),
        dark: UIColor(hex: 0xE06C75)
    )
}
