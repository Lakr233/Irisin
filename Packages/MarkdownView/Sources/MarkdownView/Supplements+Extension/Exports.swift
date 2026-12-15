@_exported import CoreGraphics
@_exported import CoreText
@_exported import Foundation
@_exported import Litext
@_exported import UIKit

public enum LinkPayload: Sendable {
    case url(URL)
    case string(String)
}
