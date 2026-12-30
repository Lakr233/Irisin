/// An account of the bootstrap's that a person signs in as, over SSH or
/// with `su` and `sudo`.
public enum SystemAccount: String, Codable, CaseIterable, Sendable {
    case root
    case mobile

    /// What a bootstrap sets for both, and everyone knows.
    public static let defaultPassword = "alpine"

    /// Whether `password` can replace the default one. The bootstrap's `pw`
    /// reads a single line and keeps 128 bytes of it, the newline included.
    public static func accepts(_ password: String) -> Bool {
        password != defaultPassword
            && (1 ... 127).contains(password.utf8.count)
            && password.utf8.allSatisfy { $0 >= 0x20 && $0 != 0x7F }
    }
}
