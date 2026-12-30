import Foundation

/// What an age public key is, judged by its Bech32 checksum and length. A key that was cut off or mistyped fails here
/// instead of after encryption has started.
enum AgeRecipientKind: Equatable, Sendable {
    case classic
    case postQuantum
    /// Correct checksum, but a type only age or one of its plugins can judge.
    case other

    /// Nil when the text cannot be a public key. Uppercase is rejected because age does so too.
    init?(_ text: String) {
        guard let (prefix, byteCount) = Self.decode(text) else { return nil }
        switch prefix {
        case "age":
            guard byteCount == 32 else { return nil }
            self = .classic
        case "age1pq":
            // ML-KEM-768 key followed by an X25519 key.
            guard byteCount == 1184 + 32 else { return nil }
            self = .postQuantum
        case _ where prefix.hasPrefix("age1"):
            self = .other
        default:
            return nil
        }
    }

    private static let alphabet = Array("qpzry9x8gf2tvdw0s3jn54khce6mua7l".utf8)

    /// Bech32 (BIP-173) without its limit of 90 characters, which age does not apply either.
    private static func decode(_ text: String) -> (prefix: String, byteCount: Int)? {
        let bytes = Array(text.utf8)
        guard bytes.allSatisfy({ (0x21 ... 0x7E).contains($0) && !(0x41 ... 0x5A).contains($0) }),
              let separator = bytes.lastIndex(of: UInt8(ascii: "1")) else { return nil }
        let prefix = bytes[..<separator]
        let values = bytes[(separator + 1)...].compactMap { alphabet.firstIndex(of: $0) }
        guard !prefix.isEmpty, values.count == bytes.count - separator - 1, values.count > 6 else { return nil }

        var checksum = 1
        for value in prefix.map({ Int($0 >> 5) }) + [0] + prefix.map({ Int($0 & 31) }) + values {
            let top = checksum >> 25
            checksum = (checksum & 0x1FFFFFF) << 5 ^ value
            for (bit, generator) in [0x3B6A_57B2, 0x2650_8E6D, 0x1EA1_19FA, 0x3D42_33DD, 0x2A14_62B3].enumerated() where top >> bit & 1 == 1 {
                checksum ^= generator
            }
        }
        // Five bits per character rarely fill whole bytes; the bits left over must be zero.
        let payload = values.dropLast(6)
        let unusedBits = payload.count * 5 % 8
        guard checksum == 1, unusedBits < 5, (payload.last ?? 0) & (1 << unusedBits - 1) == 0 else { return nil }
        return (String(decoding: prefix, as: UTF8.self), payload.count * 5 / 8)
    }
}
