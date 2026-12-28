import Foundation
import Testing
import Darwin
@testable import SpinloopDesktopCore

private final class TestUnixServer: @unchecked Sendable {
    let socketPath: String
    private let directory: URL
    private let listener: Int32
    private let response: String
    private let responseHandler: ((String) -> String)?
    private let responseDelay: TimeInterval
    private let lock = NSLock()
    private var stopped = false
    private var clients: [Int32] = []
    private var recordedRequests: [String] = []

    init(response: String = "", responseDelay: TimeInterval = 0, responseHandler: ((String) -> String)? = nil) throws {
        self.response = response
        self.responseHandler = responseHandler
        self.responseDelay = responseDelay
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        socketPath = directory.appendingPathComponent("daemon.sock").path
        listener = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard listener >= 0 else { throw NSError(domain: "TestUnixServer", code: 1) }

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let path = Array(socketPath.utf8)
        withUnsafeMutableBytes(of: &address.sun_path) { destination in
            memset(destination.baseAddress, 0, destination.count)
            path.withUnsafeBytes { source in
                if let destinationAddress = destination.baseAddress, let sourceAddress = source.baseAddress {
                    memcpy(destinationAddress, sourceAddress, source.count)
                }
            }
        }
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                Darwin.bind(listener, socketAddress, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, Darwin.listen(listener, 1) == 0 else {
            Darwin.close(listener)
            try? FileManager.default.removeItem(at: directory)
            throw NSError(domain: "TestUnixServer", code: 2)
        }
        chmod(socketPath, 0o600)
        DispatchQueue.global().async { self.acceptLoop() }
    }

    deinit {
        stop()
    }

    var requests: [String] {
        lock.lock()
        defer { lock.unlock() }
        return recordedRequests
    }

    func stop() {
        lock.lock()
        if stopped {
            lock.unlock()
            return
        }
        stopped = true
        let openClients = clients
        clients.removeAll()
        lock.unlock()
        _ = Darwin.close(listener)
        for client in openClients { _ = Darwin.close(client) }
        _ = Darwin.unlink(socketPath)
        try? FileManager.default.removeItem(at: directory)
    }

    private func acceptLoop() {
        while true {
            lock.lock()
            let isStopped = stopped
            lock.unlock()
            if isStopped { return }
            let client = Darwin.accept(listener, nil, nil)
            if client < 0 {
                lock.lock()
                let shouldStop = stopped
                lock.unlock()
                if shouldStop { return }
                continue
            }
            lock.lock()
            if stopped {
                lock.unlock()
                _ = Darwin.close(client)
                return
            }
            clients.append(client)
            lock.unlock()
            handle(client: client)
        }
    }

    private func handle(client: Int32) {
        defer {
            lock.lock()
            clients.removeAll { $0 == client }
            lock.unlock()
            _ = Darwin.close(client)
        }
        var request = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = buffer.withUnsafeMutableBytes { raw in Darwin.read(client, raw.baseAddress, raw.count) }
            if count <= 0 { return }
            request.append(contentsOf: buffer[0..<count])
            if requestComplete(request) { break }
            if request.count > 1_048_576 { return }
        }
        let requestText = String(decoding: request, as: UTF8.self)
        lock.lock()
        recordedRequests.append(requestText)
        lock.unlock()
        if responseDelay > 0 { Thread.sleep(forTimeInterval: responseDelay) }
        lock.lock()
        let shouldStop = stopped
        lock.unlock()
        if shouldStop { return }
        let responseText = responseHandler?(requestText) ?? response
        let responseData = Data(responseText.utf8)
        responseData.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            while offset < responseData.count {
                let written = Darwin.send(client, base.advanced(by: offset), responseData.count - offset, Int32(MSG_NOSIGNAL))
                if written <= 0 { return }
                offset += written
            }
        }
    }

    private func requestComplete(_ data: Data) -> Bool {
        let bytes = [UInt8](data)
        guard bytes.count >= 4 else { return false }
        var boundary: Int?
        for index in 0...(bytes.count - 4) {
            if bytes[index] == 13, bytes[index + 1] == 10, bytes[index + 2] == 13, bytes[index + 3] == 10 {
                boundary = index
                break
            }
        }
        guard let boundary else { return false }
        let header = String(decoding: bytes[..<boundary], as: UTF8.self)
        let length = header.components(separatedBy: "\r\n").first {
            $0.lowercased().hasPrefix("content-length:")
        }.flatMap { Int($0.split(separator: ":").last?.trimmingCharacters(in: .whitespaces) ?? "") } ?? 0
        return bytes.count >= boundary + 4 + length
    }
}

private final class TestTCPServer: @unchecked Sendable {
    var port: Int = 0
    private let listener: Int32
    private let lock = NSLock()
    private var stopped = false
    private var connections = 0

    init() throws {
        listener = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard listener >= 0 else { throw NSError(domain: "TestTCPServer", code: 1) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                Darwin.bind(listener, socketAddress, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, Darwin.listen(listener, 1) == 0 else {
            Darwin.close(listener)
            throw NSError(domain: "TestTCPServer", code: 2)
        }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                Darwin.getsockname(listener, socketAddress, &length)
            }
        }
        guard named == 0 else {
            Darwin.close(listener)
            throw NSError(domain: "TestTCPServer", code: 3)
        }
        port = Int(UInt16(bigEndian: address.sin_port))
        DispatchQueue.global().async { self.acceptLoop() }
    }

    deinit { stop() }

    var connectionCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return connections
    }

    func stop() {
        lock.lock()
        if stopped {
            lock.unlock()
            return
        }
        stopped = true
        lock.unlock()
        _ = Darwin.close(listener)
    }

    private func acceptLoop() {
        while true {
            lock.lock()
            let shouldStop = stopped
            lock.unlock()
            if shouldStop { return }
            let client = Darwin.accept(listener, nil, nil)
            if client < 0 {
                lock.lock()
                let shouldStop = stopped
                lock.unlock()
                if shouldStop { return }
                continue
            }
            lock.lock()
            connections += 1
            lock.unlock()
            _ = Darwin.close(client)
        }
    }
}

@Suite(.serialized)
struct UnixDomainSocketHTTPTransportTests {
    private func request(
        _ path: String = "/v1/engines",
        method: String = "GET",
        body: Data? = nil,
        token: String? = nil
    ) -> URLRequest {
        var request = URLRequest(url: URL(string: "http://localhost\(path)")!)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return request
    }

    @Test func testAuthenticatedEscapedRequestAndContentLengthResponse() async throws {
        let server = try TestUnixServer(response: "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n{}")
        defer { server.stop() }
        let transport = try UnixDomainSocketHTTPTransport(socketPath: server.socketPath, timeout: 1)

        let (data, response) = try await transport.data(for: request("/v1/engines/engine%2Fone", token: "secret"))

        #expect(data == Data("{}".utf8))
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        let raw = try #require(server.requests.first)
        #expect(raw.contains("GET /v1/engines/engine%2Fone HTTP/1.1"))
        #expect(raw.contains("authorization: Bearer secret"))
        #expect(raw.contains("connection: close"))
    }

    @Test func testChunkedResponseAndPostBody() async throws {
        let server = try TestUnixServer(response: "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n4\r\ntest\r\n3\r\n123\r\n0\r\n\r\n")
        defer { server.stop() }
        let transport = try UnixDomainSocketHTTPTransport(socketPath: server.socketPath, timeout: 1)
        let body = Data("{\"x\":1}".utf8)

        let (data, _) = try await transport.data(for: request("/v1/start", method: "POST", body: body))

        #expect(data == Data("test123".utf8))
        let raw = try #require(server.requests.first)
        #expect(raw.contains("content-length: 7"))
        #expect(raw.hasSuffix("{\"x\":1}"))
    }

    @Test func testRedirectIsReturnedNotFollowed() async throws {
        let server = try TestUnixServer(response: "HTTP/1.1 307 Temporary Redirect\r\nLocation: http://example.com/\r\nContent-Length: 0\r\n\r\n")
        defer { server.stop() }
        let transport = try UnixDomainSocketHTTPTransport(socketPath: server.socketPath, timeout: 1)

        let (_, response) = try await transport.data(for: request())

        #expect((response as? HTTPURLResponse)?.statusCode == 307)
        #expect(server.requests.count == 1)
    }

    @Test func testUnsafeSocketAndMalformedResponseAreRejected() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("not-a-socket").path
        #expect(FileManager.default.createFile(atPath: path, contents: Data("not a socket".utf8)))
        chmod(path, 0o600)
        let transport = try UnixDomainSocketHTTPTransport(socketPath: path, timeout: 1)
        do {
            _ = try await transport.data(for: request())
            #expect(Bool(false), "Expected unsafe socket rejection")
        } catch {}

        let server = try TestUnixServer(response: "not an HTTP response")
        defer { server.stop() }
        let malformedTransport = try UnixDomainSocketHTTPTransport(socketPath: server.socketPath, timeout: 1)
        do {
            _ = try await malformedTransport.data(for: request())
            #expect(Bool(false), "Expected malformed response rejection")
        } catch {}
    }

    @Test func testClientFactoryUsesUDSForEveryDaemonOperation() async throws {
        func response(_ body: String) -> String {
            "HTTP/1.1 200 OK\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)"
        }
        let server = try TestUnixServer(responseHandler: { request in
            if request.hasPrefix("GET /v1/engines/one/metrics ") {
                return response(#"{"state":"stopped"}"#)
            }
            if request.hasPrefix("GET /v1/engines/one/logs?offset=3 ") {
                return response(#"{"content":" appended","nextOffset":11,"size":11}"#)
            }
            if request.hasPrefix("GET /v1/engines/one/logs ") {
                return response(#"{"content":"log","nextOffset":3,"size":3}"#)
            }
            if request.hasPrefix("GET /v1/engines/one ") {
                return response(#"{"instanceId":"one","state":"stopped"}"#)
            }
            if request.hasPrefix("GET /v1/engines ") {
                return response(#"{"instances":[]}"#)
            }
            if request.hasPrefix("GET /v1/aliases/foo ") {
                return response(#"{"alias":"foo","sourceKind":"local","provider":"llamacpp","model":"org/model"}"#)
            }
            if request.hasPrefix("POST /v1/aliases/foo/start ") {
                return response(#"{"instanceId":"new","state":"running"}"#)
            }
            if request.hasPrefix("POST /v1/stop ") {
                return response("")
            }
            return "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n"
        })
        defer { server.stop() }
        let connection = ResolvedDaemonConnection(
            configurationDirectory: "/tmp/config",
            cliPath: nil,
            socketPath: server.socketPath,
            endpoint: .unix(socketPath: server.socketPath)
        )
        let client = try DaemonClientFactory.makeClient(connection: connection, token: "secret")

        _ = try await client.listInstances()
        _ = try await client.status(instanceId: "one")
        _ = try await client.metrics(instanceId: "one")
        _ = try await client.logs(instanceId: "one")
        let incrementalLogs = try await client.logs(instanceId: "one", offset: 3)
        _ = try await client.aliasMetadata(alias: "foo")
        _ = try await client.startAlias(alias: "foo")
        try await client.stop(StopRequest(instanceId: "one"))

        #expect(client.baseURL == URL(string: "http://localhost")!)
        #expect(incrementalLogs.content == " appended")
        #expect(server.requests.count == 8)
        #expect(server.requests.contains { $0.hasPrefix("GET /v1/engines/one/logs?offset=3 ") })
        #expect(server.requests.allSatisfy { $0.contains("authorization: Bearer secret") })
    }

    @Test func testUDSFailureDoesNotFallBackToTCP() async throws {
        let tcp = try TestTCPServer()
        defer { tcp.stop() }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let transport = try UnixDomainSocketHTTPTransport(
            socketPath: directory.appendingPathComponent("missing.sock").path,
            timeout: 0.2
        )
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(tcp.port)/v1/engines")!)
        request.httpMethod = "GET"

        do {
            _ = try await transport.data(for: request)
            #expect(Bool(false), "Expected UDS connection failure")
        } catch {}
        try? await Task.sleep(nanoseconds: 50_000_000)
        #expect(tcp.connectionCount == 0, "UDS failure must not open a TCP connection")
    }

    @Test func testTimeoutIsBounded() async throws {
        let server = try TestUnixServer(response: "HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n", responseDelay: 0.5)
        defer { server.stop() }
        let transport = try UnixDomainSocketHTTPTransport(socketPath: server.socketPath, timeout: 0.05)
        let start = Date()
        do {
            _ = try await transport.data(for: request())
            #expect(Bool(false), "Expected timeout")
        } catch {
            #expect(Date().timeIntervalSince(start) < 0.4)
        }
    }
}
