import CryptoKit
import Foundation

/// SHA-512 crypt, `$6$<salt>$<hash>`, from Ulrich Drepper's public
/// specification ("Unix crypt using SHA-256 and SHA-512"). libSystem's
/// crypt(3) does not know it. Only the default 5000 rounds: a bootstrap's
/// tools write no `rounds=`.
enum SHA512Crypt {
    static let prefix = "$6$"

    static func matches(_ password: String, hash: String) -> Bool {
        let fields = hash.split(separator: "$", omittingEmptySubsequences: false)
        guard hash.hasPrefix(prefix), fields.count == 4 else { return false }
        return encode(digest(Array(password.utf8), salt: Array(fields[2].utf8.prefix(16)))) == fields[3]
    }

    private static func digest(_ password: [UInt8], salt: [UInt8]) -> [UInt8] {
        let alternate = sha512(password + salt + password)
        var initial = password + salt + stretch(alternate, to: password.count)
        var length = password.count
        while length > 0 {
            initial += length & 1 == 1 ? alternate : password
            length >>= 1
        }
        var result = sha512(initial)

        let passwordBytes = stretch(sha512(repeated(password, password.count)), to: password.count)
        let saltBytes = stretch(sha512(repeated(salt, 16 + Int(result[0]))), to: salt.count)
        for round in 0 ..< 5000 {
            let isOdd = round & 1 == 1
            var input = isOdd ? passwordBytes : result
            if round % 3 != 0 {
                input += saltBytes
            }
            if round % 7 != 0 {
                input += passwordBytes
            }
            input += isOdd ? result : passwordBytes
            result = sha512(input)
        }
        return result
    }

    private static func sha512(_ bytes: [UInt8]) -> [UInt8] {
        Array(SHA512.hash(data: bytes))
    }

    private static func repeated(_ bytes: [UInt8], _ count: Int) -> [UInt8] {
        Array(repeatElement(bytes, count: count).joined())
    }

    private static func stretch(_ digest: [UInt8], to count: Int) -> [UInt8] {
        (0 ..< count).map { digest[$0 % digest.count] }
    }

    /// Three bytes at a time in the specification's order, each group's
    /// first index 21 before its second and 42 before its third, turned one
    /// place per group; the last byte stands alone.
    private static func encode(_ digest: [UInt8]) -> String {
        let alphabet = Array("./0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz")
        var text = ""
        func append(_ value: UInt32, characters: Int) {
            for index in 0 ..< characters {
                text.append(alphabet[Int(value >> (6 * index) & 0x3F)])
            }
        }
        for index in 0 ..< 21 {
            let columns = [index, index + 21, index + 42]
            let group = (0 ..< 3).reduce(UInt32(0)) { $0 << 8 | UInt32(digest[columns[($1 + index) % 3]]) }
            append(group, characters: 4)
        }
        append(UInt32(digest[63]), characters: 2)
        return text
    }
}
