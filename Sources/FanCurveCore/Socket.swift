import Foundation
import Darwin

public enum SocketError: Error, CustomStringConvertible {
    case message(String)
    case connectFailed(String)
    public var description: String {
        switch self {
        case .message(let m), .connectFailed(let m): return m
        }
    }
}

private func withSockaddrUn<R>(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) throws -> R) throws -> R {
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let maxPath = MemoryLayout.size(ofValue: addr.sun_path)
    guard path.utf8.count < maxPath else {
        throw SocketError.message("socket path too long: \(path)")
    }
    withUnsafeMutablePointer(to: &addr.sun_path) { pointer in
        pointer.withMemoryRebound(to: CChar.self, capacity: maxPath) { dst in
            memset(dst, 0, maxPath)
            _ = path.withCString { strncpy(dst, $0, maxPath - 1) }
        }
    }
    return try withUnsafePointer(to: &addr) { pointer in
        try pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
            try body(sa, socklen_t(MemoryLayout<sockaddr_un>.size))
        }
    }
}

private func configureSocket(_ fd: Int32, timeoutSeconds: Double = 3.0) throws {
    var tv = timeval(tv_sec: Int(timeoutSeconds.rounded()), tv_usec: 0)
    var one: Int32 = 1
    guard setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size)) == 0,
          setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size)) == 0,
          setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
        throw SocketError.message("setsockopt(\(fd)) failed: \(errno)")
    }
}

private func readFrame(_ fd: Int32) throws -> Data {
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while data.count < 1_048_576 {
        let n = recv(fd, &buffer, buffer.count, 0)
        if n < 0 { throw SocketError.message("recv failed: \(errno)") }
        if n == 0 { break }
        data.append(buffer, count: n)
        if data.contains(0x0a) { break }
    }
    return data
}

public final class UnixSocketServer: @unchecked Sendable {
    private let path: String
    private let queue = DispatchQueue(label: "mac_openfan.socket.server")
    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private var running = false

    public init(path: String) {
        self.path = path
    }

    public func start(handler: @escaping @Sendable (Data) -> Data) throws {
        try lock.withLock {
            if running { return }
            unlink(path)
            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
            if fd < 0 { throw SocketError.message("socket() failed: \(errno)") }
            do {
                try withSockaddrUn(path) { sa, length in
                    if Darwin.bind(fd, sa, length) != 0 {
                        throw SocketError.message("bind(\(path)) failed: \(errno)")
                    }
                }
                if chmod(path, 0o666) != 0 {
                    throw SocketError.message("chmod(\(path)) failed: \(errno)")
                }
                if Darwin.listen(fd, 8) != 0 {
                    throw SocketError.message("listen(\(path)) failed: \(errno)")
                }
            } catch {
                close(fd)
                throw error
            }
            listenFD = fd
            running = true
        }
        queue.async { [weak self] in
            self?.acceptLoop(handler: handler)
        }
    }

    public func stop() {
        let fd = lock.withLock { () -> Int32 in
            running = false
            let current = listenFD
            listenFD = -1
            return current
        }
        if fd >= 0 { close(fd) }
        unlink(path)
    }

    private func acceptLoop(handler: @escaping @Sendable (Data) -> Data) {
        while true {
            let fd = lock.withLock { running ? listenFD : -1 }
            if fd < 0 { break }
            var clientAddr = sockaddr_un()
            var length = socklen_t(MemoryLayout<sockaddr_un>.size)
            let client = withUnsafeMutablePointer(to: &clientAddr) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    Darwin.accept(fd, sa, &length)
                }
            }
            if client < 0 {
                if !lock.withLock({ running }) { break }
                if errno == EINTR || errno == ECONNABORTED { continue }
                Thread.sleep(forTimeInterval: 0.02)
                continue
            }
            handle(client: client, handler: handler)
        }
    }

    private func handle(client: Int32, handler: @Sendable (Data) -> Data) {
        defer { close(client) }
        // 短于客户端 3s 超时，避免异常空连接拖慢其它客户端。
        try? configureSocket(client, timeoutSeconds: 0.8)
        guard let request = try? readFrame(client), !request.isEmpty else { return }
        var out = handler(request)
        out.append(0x0a)
        out.withUnsafeBytes { raw in
            guard let base = raw.baseAddress, !raw.isEmpty else { return }
            var sent = 0
            while sent < raw.count {
                let n = Darwin.send(client, base.advanced(by: sent), raw.count - sent, MSG_NOSIGNAL)
                if n <= 0 { break }
                sent += n
            }
        }
    }
}

public enum UnixSocketClient {
    public static func request(path: String, requestData: Data, timeoutSeconds: Double = 3.0) throws -> Data {
        guard timeoutSeconds.isFinite && timeoutSeconds > 0 else {
            throw SocketError.message("invalid timeout: \(timeoutSeconds)")
        }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        if fd < 0 { throw SocketError.message("socket() failed: \(errno)") }
        defer { close(fd) }
        try configureSocket(fd, timeoutSeconds: timeoutSeconds)

        try withSockaddrUn(path) { sa, length in
            if Darwin.connect(fd, sa, length) != 0 {
                throw SocketError.connectFailed("connect(\(path)) failed: \(errno)")
            }
        }

        var payload = requestData
        if !payload.isEmpty && payload.last != 0x0a { payload.append(0x0a) }
        try payload.withUnsafeBytes { raw in
            guard let base = raw.baseAddress, !raw.isEmpty else {
                throw SocketError.message("empty request")
            }
            var sent = 0
            while sent < raw.count {
                let n = Darwin.send(fd, base.advanced(by: sent), raw.count - sent, MSG_NOSIGNAL)
                if n <= 0 { throw SocketError.message("send failed: \(errno)") }
                sent += n
            }
        }
        return try readFrame(fd)
    }
}
