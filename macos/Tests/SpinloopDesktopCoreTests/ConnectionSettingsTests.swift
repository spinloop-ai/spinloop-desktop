import Foundation
import Testing
@testable import SpinloopDesktopCore

@Suite
struct ConnectionSettingsTests {
    @Test func testDefaultConnectionUsesConfigurationSocket() throws {
        let resolved = try DaemonConnectionResolver.resolve(
            settings: DaemonConnectionSettings(cliPath: " /opt/spinloop/bin/spinloop "),
            environment: ["SPINLOOP_CONFIG_DIR": "/tmp/spinloop-config"]
        )

        #expect(resolved.configurationDirectory == "/tmp/spinloop-config")
        #expect(resolved.cliPath == "/opt/spinloop/bin/spinloop")
        #expect(resolved.socketPath == "/tmp/spinloop-config/daemon/spinloop.sock")
        #expect(resolved.endpoint == .unix(socketPath: "/tmp/spinloop-config/daemon/spinloop.sock"))
    }

    @Test func testExplicitSocketAndHTTPOverride() throws {
        let socket = try DaemonConnectionResolver.resolve(
            settings: DaemonConnectionSettings(socketPath: "unix:/tmp/custom.sock"),
            environment: [:],
            home: "/tmp/home"
        )
        #expect(socket.socketPath == "/tmp/custom.sock")
        #expect(socket.endpoint == .unix(socketPath: "/tmp/custom.sock"))

        let http = try DaemonConnectionResolver.resolve(
            settings: DaemonConnectionSettings(
                configurationDirectory: "/tmp/config",
                socketPath: "/tmp/custom.sock",
                daemonURL: "https://daemon.example.com:4242"
            ),
            environment: [:]
        )
        #expect(http.socketPath == "/tmp/custom.sock")
        #expect(http.endpoint == .http(baseURL: URL(string: "https://daemon.example.com:4242")!))
    }

    @Test func testSocketEndpointFormsMatchCoreClient() throws {
        let cases = [
            "/tmp/daemon.sock": "/tmp/daemon.sock",
            "unix:/tmp/daemon.sock": "/tmp/daemon.sock",
            "unix:///tmp/daemon.sock": "/tmp/daemon.sock",
            "unix:socket/daemon.sock": "socket/daemon.sock",
            "unix://socket/daemon.sock": "socket/daemon.sock"
        ]
        for (input, expected) in cases {
            #expect(try DaemonConnectionResolver.parseSocketPath(input) == expected)
        }
    }

    @Test func testHTTPFactoryRetainsConfiguredURL() throws {
        let url = URL(string: "https://daemon.example.com:4242")!
        let connection = ResolvedDaemonConnection(
            configurationDirectory: "/tmp/config",
            cliPath: nil,
            socketPath: "/tmp/config/daemon/spinloop.sock",
            endpoint: .http(baseURL: url)
        )
        let client = try DaemonClientFactory.makeClient(connection: connection)
        #expect(client.baseURL == url)
    }

    @Test func testUnsafeSocketAndHTTPValuesAreRejected() {
        for value in ["", " ", "@abstract", "unix://", "unix://host/path?token=secret", "unix://user@host/path", "https://daemon.example.com"] {
            do {
                _ = try DaemonConnectionResolver.parseSocketPath(value)
                #expect(Bool(false), "Expected invalid socket path: \(value)")
            } catch {
                #expect(error as? DaemonConnectionError == .invalidSocketPath)
            }
        }

        for value in ["not a URL", "https://user:secret@daemon.example.com", "https://daemon.example.com/path?token=secret"] {
            do {
                _ = try DaemonConnectionResolver.resolve(
                    settings: DaemonConnectionSettings(daemonURL: value),
                    environment: ["SPINLOOP_CONFIG_DIR": "/tmp/config"]
                )
                #expect(Bool(false), "Expected invalid daemon URL: \(value)")
            } catch {
                #expect(error as? DaemonConnectionError == .invalidDaemonURL)
            }
        }
    }

    @Test func testRemotePlainHTTPRetainsActionableError() {
        do {
            _ = try DaemonConnectionResolver.resolve(
                settings: DaemonConnectionSettings(daemonURL: "http://daemon.example.com:4242"),
                environment: ["SPINLOOP_CONFIG_DIR": "/tmp/config"]
            )
            #expect(Bool(false), "Expected remote HTTP rejection")
        } catch {
            #expect(error as? DaemonClientError == .remoteHTTPURL)
            #expect(error.localizedDescription.contains("HTTPS"))
        }
    }
}
