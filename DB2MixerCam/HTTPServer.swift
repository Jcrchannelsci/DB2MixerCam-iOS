import Foundation
import Network

/// Mini serveur HTTP local (port 8088) pour la télécommande tablette de DB2MixerCam, basé sur Network.framework.
final class HTTPServer {
    struct Request {
        let method: String
        let path: String
        let query: [String: String]
        let body: String
    }

    struct Response {
        let status: Int
        let contentType: String
        let body: Data
    }

    var handler: ((Request) -> Response)?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "db2mixercam.http")
    private let port: UInt16

    init(port: UInt16) {
        self.port = port
    }

    func start() throws {
        guard listener == nil else { return }
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let l = try NWListener(using: params, on: nwPort)
        l.newConnectionHandler = { [weak self] conn in
            self?.accept(conn)
        }
        l.start(queue: queue)
        listener = l
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func accept(_ conn: NWConnection) {
        conn.start(queue: queue)
        receive(conn, buffer: Data())
    }

    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self = self else {
                conn.cancel()
                return
            }
            var buf = buffer
            if let d = data { buf.append(d) }
            if let headerEnd = buf.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buf.subdata(in: 0..<headerEnd.lowerBound), as: UTF8.self)
                var contentLength = 0
                for line in head.split(separator: "\r\n") {
                    let parts = line.split(separator: ":", maxSplits: 1)
                    if parts.count == 2 && parts[0].lowercased() == "content-length" {
                        contentLength = Int(parts[1].trimmingCharacters(in: .whitespaces)) ?? 0
                    }
                }
                if contentLength > 65536 { conn.cancel(); return }
                let bodyStart = headerEnd.upperBound
                if buf.count - bodyStart >= contentLength {
                    let bodyData = buf.subdata(in: bodyStart..<(bodyStart + contentLength))
                    self.process(conn, head: head, body: String(decoding: bodyData, as: UTF8.self))
                    return
                }
            }
            if error != nil || isComplete {
                conn.cancel()
                return
            }
            self.receive(conn, buffer: buf)
        }
    }

    private func process(_ conn: NWConnection, head: String, body: String) {
        let lines = head.split(separator: "\r\n", omittingEmptySubsequences: false)
        let first = lines.first.map(String.init) ?? ""
        let parts = first.split(separator: " ")
        let method = parts.count > 0 ? String(parts[0]) : "GET"
        let target = parts.count > 1 ? String(parts[1]) : "/"
        var path = target
        var queryStr = ""
        if let q = target.firstIndex(of: "?") {
            path = String(target[..<q])
            queryStr = String(target[target.index(after: q)...])
        }
        var query: [String: String] = [:]
        parseForm(queryStr, into: &query)
        if method == "POST" {
            parseForm(body, into: &query)
        }
        let req = Request(method: method, path: path, query: query, body: body)
        let resp = handler?(req) ?? Response(status: 404, contentType: "text/plain; charset=utf-8", body: Data("introuvable".utf8))
        let statusText = resp.status == 200 ? "OK" : "Error"
        let headStr = "HTTP/1.1 \(resp.status) \(statusText)\r\n" +
            "Content-Type: \(resp.contentType)\r\n" +
            "Cache-Control: no-store\r\n" +
            "X-Content-Type-Options: nosniff\r\n" +
            "Content-Length: \(resp.body.count)\r\n" +
            "Connection: close\r\n\r\n"
        var out = Data(headStr.utf8)
        out.append(resp.body)
        conn.send(content: out, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private func parseForm(_ s: String, into out: inout [String: String]) {
        if s.isEmpty { return }
        for kv in s.split(separator: "&") {
            let p = kv.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard p.count == 2 else { continue }
            let rawKey = String(p[0]).replacingOccurrences(of: "+", with: " ")
            let rawVal = String(p[1]).replacingOccurrences(of: "+", with: " ")
            if let k = rawKey.removingPercentEncoding, let v = rawVal.removingPercentEncoding {
                out[k] = v
            }
        }
    }
}
