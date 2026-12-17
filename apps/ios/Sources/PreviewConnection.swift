import Foundation
import Network

/// WebKit and URLSession would look the name up again after we checked
/// it. Give them one route, to the exact public address we checked.
/// They still perform TLS and verify the site's certificate themselves.
@MainActor
final class PreviewConnection {
    private let listener: NWListener
    private let destination: NWEndpoint
    private let authority: String
    private var stopped = false
    private var connections: [NWConnection] = []

    init?(url: URL, ip: String) {
        guard RemotePicture.routable(ip), let host = url.host(), (url.port ?? 443) == 443 else { return nil }
        authority = host.lowercased() + ":443"
        destination = .hostPort(host: NWEndpoint.Host(ip), port: .https)
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        guard let made = try? NWListener(using: parameters) else { return nil }
        listener = made
    }

    func start() async -> ProxyConfiguration? {
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in
                guard let self, !self.stopped, self.connections.count < 24 else { connection.cancel(); return }
                self.track(connection)
                self.accept(connection, header: Data())
            }
        }
        listener.start(queue: .main)
        for _ in 0..<40 {
            if let port = listener.port, port != .any {
                var proxy = ProxyConfiguration(httpCONNECTProxy: .hostPort(host: .ipv4(.loopback), port: port))
                proxy.allowFailover = false
                return proxy
            }
            do { try await Task.sleep(for: .milliseconds(25)) } catch { break }
        }
        stop()
        return nil
    }

    private func track(_ connection: NWConnection) {
        connections.append(connection)
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            switch state {
            case .cancelled, .failed:
                Task { @MainActor in self?.connections.removeAll { $0 === connection } }
            default: break
            }
        }
        connection.start(queue: .main)
    }

    func stop() {
        stopped = true
        listener.cancel()
        for connection in connections { connection.cancel() }
        connections.removeAll()
    }

    private func accept(_ client: NWConnection, header: Data) {
        client.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, done, error in
            Task { @MainActor in
                guard let self, !self.stopped, !done, error == nil, let data, header.count + data.count <= 8192 else {
                    client.cancel()
                    return
                }
                let next = header + data
                guard next.suffix(4) == Data("\r\n\r\n".utf8) else {
                    self.accept(client, header: next)
                    return
                }
                let fields = String(decoding: next.prefix(while: { $0 != 13 }), as: UTF8.self).split(separator: " ")
                guard fields.count == 3, fields[0] == "CONNECT", fields[1].lowercased() == self.authority else {
                    client.cancel()
                    return
                }
                let server = NWConnection(to: self.destination, using: .tcp)
                self.track(server)
                client.send(content: Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8), completion: .idempotent)
                Self.copy(client, to: server)
                Self.copy(server, to: client)
            }
        }
    }

    private nonisolated static func copy(_ source: NWConnection, to target: NWConnection) {
        source.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, done, error in
            guard let data, error == nil else { source.cancel(); target.cancel(); return }
            target.send(content: data, completion: .contentProcessed { error in
                if done || error != nil { source.cancel(); target.cancel() }
                else { copy(source, to: target) }
            })
        }
    }
}
