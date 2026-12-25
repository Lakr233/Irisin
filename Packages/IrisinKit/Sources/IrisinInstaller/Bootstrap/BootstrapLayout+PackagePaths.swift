import Foundation
import IrisinProtocol

extension BootstrapLayout {
    /// A shebang may already name a prefix-compiled rootless interpreter.
    /// Resolve it once; an unprefixed interpreter belongs to the bootstrap too.
    func interpreterPath(_ path: String) -> String {
        if case let .rootless(prefix) = kind, path.utf8.starts(with: "\(prefix)/".utf8) {
            return path
        }
        return tool(path)
    }

    /// The text a package's symbolic link is written with. roothide's vroot
    /// writes an absolute target as the kernel path it means, in the jbroot
    /// unless it says `/rootfs`, and reads it back as the archive spelled it.
    /// Written verbatim, the link would leave the jbroot for every reader:
    /// ElleKit's loader links pointed at the system volume.
    ///
    /// The text is read in bytes, as the kernel reads it: a combining mark
    /// after a `/` is one character with it, and the link would not be
    /// absolute to `String`.
    ///
    /// Contained, an absolute target becomes the way there from `path`, the
    /// link's own as it lies under the root: the root may move. Nothing else
    /// asks for `path`.
    func linkText(_ target: String, at path: @autoclosure () -> String) -> String {
        if case .contained = kind, target.utf8.first == 0x2F {
            return Self.relativePath(to: target, from: path())
        }
        guard case let .roothide(jbroot) = kind, target.utf8.first == 0x2F else { return target }
        if target == "/rootfs" {
            return "/"
        }
        if target.utf8.starts(with: "/rootfs/".utf8) {
            return String(decoding: target.utf8.dropFirst("/rootfs".utf8.count), as: UTF8.self)
        }
        return jbroot + target
    }

    /// `target` from the directory `path` is in, both absolute. Split at
    /// every `/` byte, as the kernel splits.
    static func relativePath(to target: String, from path: String) -> String {
        func components(_ path: String) -> [String] {
            path.utf8.split(separator: 0x2F).map { String(decoding: $0, as: UTF8.self) }
        }
        let destination = components(target)
        let directory = components(path).dropLast()
        let shared = zip(destination, directory).prefix { $0 == $1 }.count
        let way = Array(repeating: "..", count: directory.count - shared) + destination.dropFirst(shared)
        return way.isEmpty ? "." : way.joined(separator: "/")
    }

    /// The text an archive spells a link with, from what `linkText` left on
    /// disk: the reverse of it. A link another run wrote may name the jbroot
    /// by another spelling (`/var` for `/private/var`), or the name it had
    /// before RootHide renamed it, so a root's name counts as well as this
    /// one's path.
    func archivedLinkText(_ text: String) -> String {
        guard case let .roothide(jbroot) = kind, text.utf8.first == 0x2F else { return text }
        let root = text == jbroot || text.utf8.starts(with: "\(jbroot)/".utf8)
            ? jbroot
            : RoothideRoot.root(ofPath: text)
        guard let root else {
            return text == "/" ? "/rootfs" : "/rootfs" + text
        }
        let rest = String(decoding: text.utf8.dropFirst(root.utf8.count), as: UTF8.self)
        return rest.isEmpty ? "/" : rest
    }

    /// The kernel path a link's text names. The text is one everywhere but
    /// in the simulator, whose links keep the rootless prefix of a mount the
    /// Mac does not have.
    func linkedPath(_ text: String) -> String {
        guard case .rootless = kind, text.utf8.first == 0x2F else { return text }
        return resolve(text)
    }

    /// Convert a kernel pathname to the vocabulary read by bootstrap programs.
    /// Installed control files live inside jbroot; staged scripts in the app's
    /// container live outside it and need roothide's rootfs bridge.
    func scriptPath(_ kernelPath: String) -> String {
        guard case let .roothide(jbroot) = kind else { return kernelPath }
        let root = URL(fileURLWithPath: jbroot).standardizedFileURL.path
        let path = URL(fileURLWithPath: kernelPath).standardizedFileURL.path
        if path == root {
            return "/"
        }
        if path.hasPrefix(root + "/") {
            return String(path.dropFirst(root.count))
        }
        return systemPath(path)
    }
}
