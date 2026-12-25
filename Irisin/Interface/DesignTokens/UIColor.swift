//
//  UIColor.swift
//  Irisin
//
//  Created by Lakr Aream on 2021/8/8.
//  Copyright © 2021 Lakr Aream. All rights reserved.
//

import UIKit

extension UIColor {
    /// A dynamic color that follows the interface style. Either side may be
    /// dynamic itself (a system color that follows the level).
    ///
    /// `@Sendable`, as every provider of ours: iOS 26 asks for a tint's color
    /// on a render thread, and a closure held to the main actor ends the app
    /// there.
    convenience init(light: UIColor, dark: UIColor) {
        self.init { @Sendable trait in
            (trait.userInterfaceStyle == .dark ? dark : light).resolvedColor(with: trait)
        }
    }

    /// An opaque color from a `0xRRGGBB` value.
    nonisolated convenience init(hex: Int) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
