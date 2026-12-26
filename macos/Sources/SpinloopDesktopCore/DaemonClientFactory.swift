import Foundation

/// Builds the existing daemon client with the transport selected by resolved
/// connection settings. UDS uses a logical loopback URL only for request
/// construction; the injected transport always dials the filesystem socket.
public enum DaemonClientFactory {
    public static func makeClient(
        connection: ResolvedDaemonConnection,
        token: String? = nil,
        tokenProvider: (any DaemonTokenProviding)? = nil,
        transport: (any HTTPTransport)? = nil
    ) throws -> URLSessionDaemonClient {
        switch connection.endpoint {
        case .http(let baseURL):
            return URLSessionDaemonClient(
                baseURL: baseURL,
                token: token,
                tokenProvider: tokenProvider,
                transport: transport ?? URLSessionHTTPTransport()
            )
        case .unix(let socketPath):
            let udsTransport = try UnixDomainSocketHTTPTransport(socketPath: socketPath)
            return URLSessionDaemonClient(
                baseURL: URL(string: "http://localhost")!,
                token: token,
                tokenProvider: tokenProvider,
                transport: transport ?? udsTransport
            )
        }
    }
}
