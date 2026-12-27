import Foundation

struct IPv4Packet {
    private static let headerLength = 20
    private static let source = 12..<16
    private static let destination = 16..<20
    private static let computer = Data([10, 7, 0, 2])
    private static let phone = Data([10, 7, 0, 1])

    private let bytes: Data

    init?(_ bytes: Data) {
        guard bytes.count >= Self.headerLength, bytes[bytes.startIndex] >> 4 == 4 else { return nil }
        self.bytes = Data(bytes)
    }

    /// The same packet the other way around. Swapping the addresses leaves every checksum valid.
    var reflected: Data? {
        guard bytes[Self.source] == Self.computer, bytes[Self.destination] == Self.phone else { return nil }
        var reflected = bytes
        reflected.replaceSubrange(Self.source, with: Self.phone)
        reflected.replaceSubrange(Self.destination, with: Self.computer)
        return reflected
    }
}
