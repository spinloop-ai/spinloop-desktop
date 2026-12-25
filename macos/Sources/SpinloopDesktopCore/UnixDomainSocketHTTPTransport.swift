import Foundation
import Darwin

private enum UnixSocketFailure: Error {
    case invalidRequest
    case invalidResponse
    case timeout
    case transportFailure
}

/// A small HTTP/1.1 transport for the daemon's logical loopback URL. Each
/// request uses a fresh Unix socket and Connection: close, so no connection or
/// credential can be forwarded to a TCP endpoint or a redirect target.
public struct UnixDomainSocketHTTPTransport: HTTPTransport, Sendable {
    public let socketPath: String
    public let timeout: TimeInterval
    public let maximumResponseSize: Int

    public init(
        socketPath: String,
        timeout: TimeInterval = 10,
        maximumResponseSize: Int = 1_048_576
    ) throws {
        self.socketPath = try DaemonConnectionResolver.parseSocketPath(socketPath)
        guard timeout > 0, maximumResponseSize > 0 else {
            throw DaemonConnectionError.invalidSocketPath
        }
        self.timeout = timeout
        self.maximumResponseSize = maximumResponseSize
    }

    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let payload = try Self.makePayload(for: request)
        let cancellation = UnixSocketCancellationState()
        return try await withTaskCancellationHandler(operation: {
            try await Task.detached {
                try Self.execute(
                    payload: payload,
                    socketPath: self.socketPath,
                    timeout: self.timeout,
                    maximumResponseSize: self.maximumResponseSize,
                    cancellation: cancellation
                )
            }.value
        }, onCancel: {
            cancellation.cancel()
        })
    }

    private struct Payload: Sendable {
        let url: URL
        let method: String
        let target: String
        let headers: [String: String]
        let body: Data
    }

    private static func makePayload(for request: URLRequest) throws -> Payload {
        guard let url = request.url,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "http",
              components.user == nil,
              components.password == nil,
              components.fragment == nil,
              let host = components.host,
              Self.isLogicalLoopback(host),
              request.httpBodyStream == nil else {
            throw UnixSocketFailure.invalidRequest
        }
        let method = (request.httpMethod ?? "GET").uppercased()
        guard method == "GET" || method == "POST" else {
            throw UnixSocketFailure.invalidRequest
        }
        var target = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
        if let query = components.percentEncodedQuery {
            target += "?\(query)"
        }
        guard target.hasPrefix("/"), !target.contains(" "), !target.contains("\r"), !target.contains("\n") else {
            throw UnixSocketFailure.invalidRequest
        }

        var headers: [String: String] = [:]
        for (name, value) in request.allHTTPHeaderFields ?? [:] {
            let normalized = name.lowercased()
            if ["host", "connection", "content-length"].contains(normalized) {
                continue
            }
            guard Self.validHeader(name: normalized, value: value) else {
                throw UnixSocketFailure.invalidRequest
            }
            headers[normalized] = value
        }
        headers["host"] = "localhost"
        headers["connection"] = "close"
        let body = request.httpBody ?? Data()
        if request.httpMethod?.uppercased() == "POST" || !body.isEmpty {
            headers["content-length"] = String(body.count)
        }
        return Payload(url: url, method: method, target: target, headers: headers, body: body)
    }

    private static func isLogicalLoopback(_ host: String) -> Bool {
        let value = host.lowercased()
        return value == "localhost" || value == "127.0.0.1" || value == "::1" || value.hasPrefix("127.")
    }

    private static func validHeader(name: String, value: String) -> Bool {
        !name.isEmpty && !value.contains("\r") && !value.contains("\n") && !value.contains("\0")
    }

    private static func execute(
        payload: Payload,
        socketPath: String,
        timeout: TimeInterval,
        maximumResponseSize: Int,
        cancellation: UnixSocketCancellationState
    ) throws -> (Data, URLResponse) {
        guard !cancellation.isCancelled else { throw CancellationError() }
        do {
            try validateBoundary(socketPath)
            let descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
            guard descriptor >= 0 else { throw UnixSocketFailure.transportFailure }
            let connection = UnixSocketConnection(descriptor: descriptor)
            guard cancellation.attach(connection) else { throw CancellationError() }
            defer {
                connection.close()
                cancellation.detach(connection)
            }

            var address = sockaddr_un()
            address.sun_family = sa_family_t(AF_UNIX)
            let pathBytes = Array(socketPath.utf8)
            guard pathBytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
                throw UnixSocketFailure.transportFailure
            }
            withUnsafeMutableBytes(of: &address.sun_path) { destination in
                if let destinationAddress = destination.baseAddress {
                    memset(destinationAddress, 0, destination.count)
                }
                pathBytes.withUnsafeBytes { source in
                    if let destinationAddress = destination.baseAddress, let sourceAddress = source.baseAddress {
                        memcpy(destinationAddress, sourceAddress, source.count)
                    }
                }
            }
            let connected = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                    Darwin.connect(descriptor, socketAddress, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
            guard connected == 0 else { throw UnixSocketFailure.transportFailure }

            var requestData = Data("\(payload.method) \(payload.target) HTTP/1.1\r\n".utf8)
            for (name, value) in payload.headers.sorted(by: { $0.key < $1.key }) {
                requestData.append(Data("\(name): \(value)\r\n".utf8))
            }
            requestData.append(Data("\r\n".utf8))
            requestData.append(payload.body)
            try send(requestData, descriptor: descriptor, timeout: timeout, cancellation: cancellation)
            let responseData = try receive(
                descriptor: descriptor,
                timeout: timeout,
                maximumSize: maximumResponseSize,
                cancellation: cancellation
            )
            return try parseResponse(responseData, url: payload.url, maximumSize: maximumResponseSize)
        } catch {
            if cancellation.isCancelled { throw CancellationError() }
            throw error
        }
    }

    private static func validateBoundary(_ path: String) throws {
        let parent = (path as NSString).deletingLastPathComponent
        try validateDirectory(parent.isEmpty ? "." : parent)
        var info = stat()
        guard path.withCString({ Darwin.lstat($0, &info) }) == 0 else {
            throw UnixSocketFailure.transportFailure
        }
        guard info.st_mode & 0o170000 == 0o140000,
              info.st_uid == getuid(),
              info.st_mode & 0o077 == 0 else {
            throw UnixSocketFailure.transportFailure
        }
    }

    private static func validateDirectory(_ path: String) throws {
        var info = stat()
        guard path.withCString({ Darwin.lstat($0, &info) }) == 0 else {
            throw UnixSocketFailure.transportFailure
        }
        guard info.st_mode & 0o170000 == 0o040000,
              info.st_uid == getuid(),
              info.st_mode & 0o077 == 0 else {
            throw UnixSocketFailure.transportFailure
        }
    }

    private static func send(
        _ data: Data,
        descriptor: Int32,
        timeout: TimeInterval,
        cancellation: UnixSocketCancellationState
    ) throws {
        let bytes = [UInt8](data)
        var offset = 0
        while offset < bytes.count {
            if cancellation.isCancelled { throw CancellationError() }
            try waitFor(descriptor: descriptor, events: Int16(POLLOUT), timeout: timeout)
            let result = bytes.withUnsafeBytes { buffer -> Int in
                guard let base = buffer.baseAddress else { return -1 }
                return Darwin.send(
                    descriptor,
                    base.advanced(by: offset),
                    bytes.count - offset,
                    Int32(MSG_NOSIGNAL)
                )
            }
            if result > 0 {
                offset += result
            } else if result < 0 && errno == EINTR {
                continue
            } else {
                throw UnixSocketFailure.transportFailure
            }
        }
    }

    private static func receive(
        descriptor: Int32,
        timeout: TimeInterval,
        maximumSize: Int,
        cancellation: UnixSocketCancellationState
    ) throws -> Data {
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while true {
            if cancellation.isCancelled { throw CancellationError() }
            try waitFor(descriptor: descriptor, events: Int16(POLLIN), timeout: timeout)
            let count = buffer.withUnsafeMutableBytes { raw -> Int in
                Darwin.read(descriptor, raw.baseAddress, raw.count)
            }
            if count == 0 { return result }
            if count < 0 {
                if errno == EINTR { continue }
                throw UnixSocketFailure.transportFailure
            }
            result.append(contentsOf: buffer[0..<count])
            if result.count > maximumSize { throw UnixSocketFailure.invalidResponse }
        }
    }

    private static func waitFor(descriptor: Int32, events: Int16, timeout: TimeInterval) throws {
        var descriptorValue = pollfd()
        descriptorValue.fd = descriptor
        descriptorValue.events = events
        descriptorValue.revents = 0
        let milliseconds = Int32(min(max(timeout * 1000, 1), Double(Int32.max)))
        let result = Darwin.poll(&descriptorValue, 1, milliseconds)
        if result == 0 { throw UnixSocketFailure.timeout }
        guard result > 0 else {
            if errno == EINTR { return }
            throw UnixSocketFailure.transportFailure
        }
    }

    private static func parseResponse(
        _ data: Data,
        url: URL,
        maximumSize: Int
    ) throws -> (Data, URLResponse) {
        let bytes = [UInt8](data)
        guard let boundary = Self.headerBoundary(in: bytes) else {
            throw UnixSocketFailure.invalidResponse
        }
        let headerText = String(decoding: bytes[..<boundary], as: UTF8.self)
        let lines = headerText.components(separatedBy: "\r\n")
        guard let statusLine = lines.first else { throw UnixSocketFailure.invalidResponse }
        let statusParts = statusLine.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard statusParts.count >= 2,
              statusParts[0].hasPrefix("HTTP/"),
              let status = Int(statusParts[1]),
              (100..<600).contains(status) else {
            throw UnixSocketFailure.invalidResponse
        }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { throw UnixSocketFailure.invalidResponse }
            let name = String(line[..<colon]).lowercased()
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            guard Self.validHeader(name: name, value: value) else { throw UnixSocketFailure.invalidResponse }
            if let existing = headers[name], existing != value, name == "content-length" {
                throw UnixSocketFailure.invalidResponse
            }
            headers[name] = value
        }

        let bodyBytes = Array(bytes[(boundary + 4)...])
        let body: Data
        if let transferEncoding = headers["transfer-encoding"]?.lowercased(),
           transferEncoding.contains("chunked") {
            body = try decodeChunked(bodyBytes, maximumSize: maximumSize)
        } else if let lengthValue = headers["content-length"] {
            guard let length = Int(lengthValue), length >= 0, length <= maximumSize,
                  bodyBytes.count == length else {
                throw UnixSocketFailure.invalidResponse
            }
            body = Data(bodyBytes)
        } else {
            body = Data(bodyBytes)
        }
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        ) else {
            throw UnixSocketFailure.invalidResponse
        }
        return (body, response)
    }

    private static func headerBoundary(in bytes: [UInt8]) -> Int? {
        guard bytes.count >= 4 else { return nil }
        for index in 0...(bytes.count - 4) {
            if bytes[index] == 13, bytes[index + 1] == 10,
               bytes[index + 2] == 13, bytes[index + 3] == 10 {
                return index
            }
        }
        return nil
    }

    private static func lineBoundary(in bytes: [UInt8], from start: Int) -> Int? {
        guard start >= 0, start + 1 < bytes.count else { return nil }
        for index in start...(bytes.count - 2) {
            if bytes[index] == 13, bytes[index + 1] == 10 { return index }
        }
        return nil
    }

    private static func decodeChunked(_ bytes: [UInt8], maximumSize: Int) throws -> Data {
        var output: [UInt8] = []
        var index = 0
        while true {
            guard let boundary = lineBoundary(in: bytes, from: index) else {
                throw UnixSocketFailure.invalidResponse
            }
            let line = String(decoding: bytes[index..<boundary], as: UTF8.self)
            let sizeText = line.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: true).first
            guard let sizeText, let size = Int(sizeText, radix: 16), size >= 0 else {
                throw UnixSocketFailure.invalidResponse
            }
            index = boundary + 2
            if size == 0 {
                // A zero chunk may be followed by trailers. The bounded read
                // has already ended at connection close; accept either the
                // immediate final CRLF or a trailer section.
                if index + 1 < bytes.count, bytes[index] == 13, bytes[index + 1] == 10 {
                    return Data(output)
                }
                guard headerBoundary(in: Array(bytes[index...])) != nil else {
                    throw UnixSocketFailure.invalidResponse
                }
                return Data(output)
            }
            guard size <= maximumSize - output.count,
                  index + size + 2 <= bytes.count else {
                throw UnixSocketFailure.invalidResponse
            }
            output.append(contentsOf: bytes[index..<(index + size)])
            index += size
            guard index + 1 < bytes.count, bytes[index] == 13, bytes[index + 1] == 10 else {
                throw UnixSocketFailure.invalidResponse
            }
            index += 2
        }
    }
}

private final class UnixSocketConnection: @unchecked Sendable {
    private let descriptor: Int32
    private let lock = NSLock()
    private var closed = false

    init(descriptor: Int32) {
        self.descriptor = descriptor
    }

    func close() {
        lock.lock()
        if !closed {
            closed = true
            _ = Darwin.close(descriptor)
        }
        lock.unlock()
    }
}

private final class UnixSocketCancellationState: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var connection: UnixSocketConnection?

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let current = connection
        connection = nil
        lock.unlock()
        current?.close()
    }

    func attach(_ connection: UnixSocketConnection) -> Bool {
        lock.lock()
        if cancelled {
            lock.unlock()
            connection.close()
            return false
        }
        self.connection = connection
        lock.unlock()
        return true
    }

    func detach(_ connection: UnixSocketConnection) {
        lock.lock()
        if self.connection === connection { self.connection = nil }
        lock.unlock()
    }
}
