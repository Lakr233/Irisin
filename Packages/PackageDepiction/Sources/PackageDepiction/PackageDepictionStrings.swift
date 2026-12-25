import Foundation

/// Where this package's strings are looked up: the app's own catalog, unless
/// the app says otherwise before the first view is made.
public enum PackageDepictionStrings {
    public nonisolated(unsafe) static var bundle: Bundle?
}
