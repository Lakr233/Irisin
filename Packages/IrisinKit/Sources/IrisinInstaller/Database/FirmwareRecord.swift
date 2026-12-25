import Foundation

/// What a bootstrap's firmware script does on a device: dpkg hears about iOS
/// itself as an installed package, so `Depends: firmware (>= 15.0)` holds for
/// the installer's own check of the final state and not only for the app's
/// resolver, which would make one up. An install root of the app's own has no
/// such script.
package enum FirmwareRecord {
    /// Writes the record when the status file under `root` has none, and
    /// corrects it when iOS has been updated since. Call it before anything
    /// has read that file. A status file that is there and does not read is
    /// an error: writing one paragraph over it would lose every package.
    package static func write(version: String, architecture: String, under root: String) throws {
        let database = URL(fileURLWithPath: root + "/Library/dpkg")
        let file = database.appendingPathComponent("status")
        let status = FileManager.default.fileExists(atPath: file.path)
            ? try String(contentsOf: file, encoding: .utf8)
            : ""
        let record = """
        Package: firmware
        Essential: yes
        Status: install ok installed
        Priority: required
        Section: System
        Installed-Size: 0
        Maintainer: Irisin
        Architecture: \(architecture)
        Version: \(version)
        Description: virtual package standing for this device's iOS
        """
        var paragraphs = status.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .newlines) }
            .filter { !$0.isEmpty }
        if let place = paragraphs.firstIndex(where: { $0.split(separator: "\n").contains("Package: firmware") }) {
            guard paragraphs[place] != record else { return }
            paragraphs[place] = record
        } else {
            paragraphs.append(record)
        }
        try FileManager.default.createDirectory(at: database, withIntermediateDirectories: true)
        try PackageDatabase.write(Data(paragraphs.map { $0 + "\n" }.joined(separator: "\n").utf8), to: file)
    }
}
