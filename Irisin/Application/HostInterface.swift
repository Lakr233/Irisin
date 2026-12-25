//
//  HostInterface.swift
//  Irisin
//

import UIKit

/// What the interface asks of the app it is in. Here it is the app: the
/// appearance is set for the whole process at launch, and there is nothing to
/// leave for.
///
/// `IrisinKit` compiles `IrisinFramework/Host/HostInterface.swift` in place
/// of this file, with the same names.
enum HostInterface {
    /// A container at the top of a presentation is about to load its view.
    static func adopt(_: UIViewController) {}

    /// A bar button that is its page's main action.
    static func adopt(prominent _: UIBarButtonItem) {}

    /// A page a user can leave the whole interface from.
    static func addExit(to _: UIViewController?) {}
}
