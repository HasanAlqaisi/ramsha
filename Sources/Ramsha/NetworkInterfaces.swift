import Foundation
import Darwin

struct IPv4Interface {
    let name: String
    let address: in_addr
    let ip: String
    let flags: Int32

    var supportsMulticast: Bool { (flags & IFF_MULTICAST) != 0 }
}

enum NetworkInterfaces {
    /// Active, non-loopback IPv4 network interfaces on this Mac.
    static func activeIPv4() -> [IPv4Interface] {
        var result: [IPv4Interface] = []
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return result }
        defer { freeifaddrs(pointer) }

        for item in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(item.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_RUNNING != 0, flags & IFF_LOOPBACK == 0,
                  let addr = item.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let sin = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
            var ipBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            var addrCopy = sin.sin_addr
            guard inet_ntop(AF_INET, &addrCopy, &ipBuf, socklen_t(INET_ADDRSTRLEN)) != nil else { continue }
            result.append(IPv4Interface(
                name: String(cString: item.pointee.ifa_name),
                address: sin.sin_addr,
                ip: String(cString: ipBuf),
                flags: flags
            ))
        }
        return result
    }
}
