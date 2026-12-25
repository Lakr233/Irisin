@testable import irisin
import Testing
import UIKit

/// The glass of iOS 26 and later asks a tint for its color on a render
/// thread. A provider held to the main actor ends the app there.
struct DynamicColorTests {
    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func aColorAnswersOffTheMainThread(style: UIUserInterfaceStyle) async {
        let colors: [UIColor] = await MainActor.run {
            [.buttonNormal, .panelBackground, .pageBackground, UIColor(light: .white, dark: .black)]
        }
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                for level in [UIUserInterfaceLevel.base, .elevated] {
                    let traits = UITraitCollection(traitsFrom: [
                        UITraitCollection(userInterfaceStyle: style),
                        UITraitCollection(userInterfaceLevel: level),
                    ])
                    for color in colors {
                        _ = color.resolvedColor(with: traits)
                    }
                }
                continuation.resume()
            }
        }
    }
}
