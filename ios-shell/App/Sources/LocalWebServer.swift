import Foundation
import Network

final class LocalWebServer {
    private static let preferredPort: UInt16 = 43330

    private let queue = DispatchQueue(label: "org.tvshell.iptvnator.webserver")
    private var listener: NWListener?
    private(set) var port: UInt16 = LocalWebServer.preferredPort

    func start() -> URL {
        let ports: [UInt16] = (0...9).map { LocalWebServer.preferredPort + $0 }
        for candidate in ports {
            if let url = start(on: candidate) { return url }
        }
        return URL(string: "about:blank")!
    }

    private func start(on port: UInt16) -> URL? {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: .ipv4(.loopback),
            port: NWEndpoint.Port(rawValue: port)!
        )
        guard let listener = try? NWListener(using: parameters) else { return nil }
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        listener.stateUpdateHandler = { [weak self] state in
            if case .failed = state { self?.listener?.cancel() }
        }
        listener.start(queue: queue)
        self.listener = listener
        self.port = port
        return URL(string: "http://127.0.0.1:\(port)/")
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveHead(connection, buffer: Data())
    }

    private func receiveHead(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, _, error in
            guard let self, error == nil else { connection.cancel(); return }
            var buffer = buffer
            if let data { buffer.append(data) }
            guard let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8)) else {
                if buffer.count > 64 * 1024 { connection.cancel() } else { self.receiveHead(connection, buffer: buffer) }
                return
            }
            let head = String(decoding: buffer[..<headerEnd.lowerBound], as: UTF8.self)
            let contentLength = Self.headerValue(head, "Content-Length").flatMap(Int.init) ?? 0
            let received = buffer.count - headerEnd.upperBound
            let bodyStart = buffer.distance(from: buffer.startIndex, to: headerEnd.upperBound)
            let body = received > 0 ? buffer.subdata(in: bodyStart..<buffer.count) : Data()
            if received < contentLength {
                self.receiveBody(connection, head: head, body: body, remaining: contentLength - received)
            } else {
                self.respond(connection, head: head)
            }
        }
    }

    private func receiveBody(_ connection: NWConnection, head: String, body: Data, remaining: Int) {
        guard remaining > 0 else { respond(connection, head: head); return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self, error == nil, let data, !data.isEmpty else { connection.cancel(); return }
            var body = body
            body.append(data)
            if isComplete && remaining > data.count { connection.cancel(); return }
            self.receiveBody(connection, head: head, body: body, remaining: remaining - data.count)
        }
    }

    private func respond(_ connection: NWConnection, head: String) {
        let requestLine = head.split(separator: "\r\n").first.map(String.init) ?? ""
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET" || parts[0] == "HEAD" else {
            send(connection, status: "405 Method Not Allowed", contentType: "text/plain", body: Data())
            return
        }
        let isHead = parts[0] == "HEAD"
        guard let path = Self.cleanPath(String(parts[1])) else {
            send(connection, status: "400 Bad Request", contentType: "text/plain", body: Data(), isHead: isHead)
            return
        }
        if path.hasPrefix("api/") {
            send(connection, status: "404 Not Found", contentType: "application/json", body: Data("{}".utf8), isHead: isHead)
            return
        }
        if !serveAsset(connection, path: path, isHead: isHead),
           !serveAsset(connection, path: "index.html", isHead: isHead) {
            send(connection, status: "404 Not Found", contentType: "text/plain", body: Data(), isHead: isHead)
        }
    }

    private func serveAsset(_ connection: NWConnection, path: String, isHead: Bool) -> Bool {
        guard let www = Bundle.main.url(forResource: "www", withExtension: nil),
              let data = try? Data(contentsOf: www.appendingPathComponent(path)) else { return false }
        send(connection, status: "200 OK", contentType: Self.contentType(path), body: data, isHead: isHead)
        return true
    }

    private func send(_ connection: NWConnection, status: String, contentType: String, body: Data, isHead: Bool = false) {
        let head = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\n"
            + "Cache-Control: no-cache\r\nConnection: close\r\n\r\n"
        var payload = Data(head.utf8)
        if !isHead { payload.append(body) }
        connection.send(content: payload, completion: .contentProcessed { _ in connection.cancel() })
    }

    private static func headerValue(_ head: String, _ name: String) -> String? {
        head.split(separator: "\r\n").first { $0.lowercased().hasPrefix("\(name.lowercased()):") }?
            .split(separator: ":", maxSplits: 1).last.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func cleanPath(_ rawPath: String) -> String? {
        var path = String(rawPath.split(separator: "?").first ?? "")
        path = path.removingPercentEncoding ?? path
        guard path.hasPrefix("/") else { return nil }
        path.removeFirst()
        if path.isEmpty { return "index.html" }
        var components: [String] = []
        for component in path.split(separator: "/") {
            if component == ".." { return nil }
            if component != "." { components.append(String(component)) }
        }
        guard !components.isEmpty else { return "index.html" }
        let joined = components.joined(separator: "/")
        return joined.contains(".") ? joined : joined + "/index.html"
    }

    private static func contentType(_ path: String) -> String {
        let types = [
            "html": "text/html", "js": "text/javascript", "mjs": "text/javascript", "css": "text/css",
            "json": "application/json", "txt": "text/plain", "wasm": "application/wasm",
            "png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "gif": "image/gif",
            "svg": "image/svg+xml", "webp": "image/webp", "ico": "image/x-icon",
            "woff": "font/woff", "woff2": "font/woff2", "ttf": "font/ttf",
            "mp4": "video/mp4", "webm": "video/webm", "mpd": "application/dash+xml", "m3u8": "application/vnd.apple.mpegurl",
        ]
        let ext = path.split(separator: ".").last.map(String.init)?.lowercased() ?? ""
        return types[ext] ?? "application/octet-stream"
    }
}
