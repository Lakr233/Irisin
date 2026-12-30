//
//  BootstrapStepCell.swift
//  Irisin
//

import UIKit

/// One step of the manifest's installation, with the ring the operation page
/// gives a package.
final class BootstrapStepCell: UITableViewCell {
    enum Progress: Equatable {
        case waiting
        /// How far it is, or nil while it cannot be counted.
        case running(Double?)
        case done, failed
    }

    private let ring = ProgressRing()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        ring.frame = CGRect(origin: .zero, size: ring.intrinsicContentSize)
        accessoryView = ring
        isAccessibilityElement = true
        accessibilityTraits = .staticText
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    func show(_ title: String, progress: Progress) {
        var content = UIListContentConfiguration.cell()
        content.text = title
        content.textProperties.color = progress == .waiting ? .textSubtitle : .textTitle
        contentConfiguration = content
        let appearance: ProgressRing.Appearance
        switch progress {
        case .waiting:
            appearance = .waiting
            accessibilityValue = String(localized: "Waiting")
        case let .running(fraction):
            ring.tintColor = .buttonNormal
            appearance = fraction.map { .progress($0) } ?? .working(0)
            accessibilityValue = String(localized: "Operation in Progress")
        case .done:
            ring.tintColor = .operationSucceeded
            appearance = .glyph("checkmark.circle.fill")
            accessibilityValue = String(localized: "Completed")
        case .failed:
            ring.tintColor = .operationFailed
            appearance = .glyph("info.circle.fill")
            accessibilityValue = String(localized: "Failed")
        }
        ring.set(appearance, animated: window != nil)
        accessibilityLabel = title
    }
}
