import Foundation

/// A TCP port that turns away every device but this one.
nonisolated final class LocalListener {
    let port: UInt16
    private let socket: FileHandle

    init() throws {
        let descriptor = Darwin.socket(AF_INET6, SOCK_STREAM, IPPROTO_TCP)
        socket = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var acceptsOnlyIPv6: Int32 = 0
        var address = sockaddr_in6()
        address.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        address.sin6_family = sa_family_t(AF_INET6)
        let isBound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in6>.size)) == 0
            }
        }
        guard setsockopt(descriptor, IPPROTO_IPV6, IPV6_V6ONLY, &acceptsOnlyIPv6, socklen_t(MemoryLayout<Int32>.size)) == 0,
              isBound,
              fcntl(descriptor, F_SETFL, O_NONBLOCK) == 0,
              listen(descriptor, 4) == 0,
              let bound = Self.address(of: descriptor, getsockname)
        else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        port = UInt16(bigEndian: bound.sin6_port)
    }

    func acceptFromThisDevice() -> FileHandle? {
        let descriptor = accept(socket.fileDescriptor, nil, nil)
        guard descriptor >= 0 else { return nil }
        let client = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        guard var ours = Self.address(of: descriptor, getsockname)?.sin6_addr,
              var theirs = Self.address(of: descriptor, getpeername)?.sin6_addr,
              memcmp(&ours, &theirs, MemoryLayout<in6_addr>.size) == 0
        else { return nil }
        return client
    }

    private static func address(
        of descriptor: Int32,
        _ read: (Int32, UnsafeMutablePointer<sockaddr>, UnsafeMutablePointer<socklen_t>) -> Int32
    ) -> sockaddr_in6? {
        var address = sockaddr_in6()
        var length = socklen_t(MemoryLayout<sockaddr_in6>.size)
        let result = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { read(descriptor, $0, &length) }
        }
        return result == 0 ? address : nil
    }
}
