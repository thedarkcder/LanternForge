import Foundation
import Network

public struct HTTPResponse {
    public let status: Int
    public let body: Data
    public let headers: [String: String]

    public init(status: Int, body: Data = Data(), headers: [String: String] = [:]) {
        self.status = status
        self.body = body
        self.headers = headers
    }
}

public actor WebhookHTTPServer {
    private let config: ServerConfig
    private let queue: BuildQueue
    private var listener: NWListener?

    public init(config: ServerConfig, queue: BuildQueue) {
        self.config = config
        self.queue = queue
    }

    public func start() throws {
        guard listener == nil else {
            return
        }

        let parameters = NWParameters.tcp
        let port = NWEndpoint.Port(rawValue: config.port) ?? .init(integerLiteral: 8787)
        let listener = try NWListener(using: parameters, on: port)
        let allowLAN = config.allowLAN

        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .global(qos: .utility))
            self?.handle(connection: connection, allowLAN: allowLAN)
        }

        listener.start(queue: .global(qos: .userInitiated))
        self.listener = listener
    }

    public func stop() {
        listener?.cancel()
        listener = nil
    }

    public func isRunning() -> Bool {
        listener != nil
    }

    private nonisolated func handle(connection: NWConnection, allowLAN: Bool) {
        if !allowLAN, !Self.isLoopback(connection.endpoint) {
            connection.cancel()
            return
        }
        readRequest(connection: connection, buffer: Data())
    }

    private nonisolated func readRequest(connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            var merged = buffer
            if let data {
                merged.append(data)
            }

            if let error {
                print("HTTP receive error: \(error)")
                connection.cancel()
                return
            }

            if isComplete || data?.isEmpty == true {
                Task { [weak self] in
                    guard let self else { return }
                    let response = await self.route(rawRequest: merged)
                    self.send(response: response, over: connection)
                }
                return
            }

            self?.readRequest(connection: connection, buffer: merged)
        }
    }

    private nonisolated func send(response: HTTPResponse, over connection: NWConnection) {
        var header = "HTTP/1.1 \(response.status) \(reasonPhrase(for: response.status))\r\n"
        var allHeaders = response.headers
        allHeaders["Content-Length"] = "\(response.body.count)"
        if allHeaders["Content-Type"] == nil {
            allHeaders["Content-Type"] = "application/json"
        }

        for (k, v) in allHeaders {
            header += "\(k): \(v)\r\n"
        }
        header += "Connection: close\r\n\r\n"

        let headerData = Data(header.utf8)
        var packet = Data()
        packet.append(headerData)
        packet.append(response.body)

        connection.send(content: packet, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func route(rawRequest: Data) async -> HTTPResponse {
        guard let request = parse(rawRequest: rawRequest) else {
            return json(status: 400, payload: ["error": "invalid_http_request"])
        }

        switch (request.method, request.path) {
        case ("GET", "/health"):
            return json(status: 200, payload: ["status": "ok"])
        case ("GET", "/status"):
            let running = isRunning()
            let queueDepth = await queue.queueDepth()
            let active = await queue.activeBuildID()
            let payload = ListenerStatusResponse(
                listener: running ? ListenerState.running.rawValue : ListenerState.stopped.rawValue,
                activeBuildID: active,
                queueDepth: queueDepth
            )
            return json(status: 200, payload: payload)
        case ("POST", "/build"):
            return await handleBuild(request)
        default:
            return json(status: 404, payload: ["error": "not_found"])
        }
    }

    private func handleBuild(_ req: ParsedHTTPRequest) async -> HTTPResponse {
        let decoder = JSONDecoder()

        guard let request = try? decoder.decode(BuildRequest.self, from: req.body) else {
            return json(status: 400, payload: ["error": "invalid_json"])
        }

        do {
            let id = try await queue.enqueue(request)
            return json(status: 202, payload: QueueAcceptance(buildID: id, status: "queued"))
        } catch let error as BuildError {
            if error.message == "Queue is full" {
                return json(status: 429, payload: ["error": "queue_full"])
            }
            return json(status: 400, payload: ["error": error.message])
        } catch {
            return json(status: 500, payload: ["error": "internal_error"])
        }
    }

    private func parse(rawRequest: Data) -> ParsedHTTPRequest? {
        guard let raw = String(data: rawRequest, encoding: .utf8) else {
            return nil
        }

        let parts = raw.components(separatedBy: "\r\n\r\n")
        guard let head = parts.first else {
            return nil
        }

        let body = parts.dropFirst().joined(separator: "\r\n\r\n")
        let lines = head.components(separatedBy: "\r\n")

        guard let first = lines.first else {
            return nil
        }

        let firstParts = first.split(separator: " ")
        guard firstParts.count >= 2 else {
            return nil
        }

        let method = String(firstParts[0])
        let path = String(firstParts[1])

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            let pair = line.split(separator: ":", maxSplits: 1)
            guard pair.count == 2 else { continue }
            headers[String(pair[0]).lowercased()] = String(pair[1]).trimmingCharacters(in: .whitespaces)
        }

        return ParsedHTTPRequest(method: method, path: path, headers: headers, body: Data(body.utf8))
    }

    private func json<T: Encodable>(status: Int, payload: T) -> HTTPResponse {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let body = (try? encoder.encode(payload)) ?? Data("{}".utf8)
        return HTTPResponse(status: status, body: body, headers: ["Content-Type": "application/json"])
    }

    private nonisolated func reasonPhrase(for status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 202: return "Accepted"
        case 400: return "Bad Request"
        case 404: return "Not Found"
        case 429: return "Too Many Requests"
        default: return "Internal Server Error"
        }
    }

    private static func isLoopback(_ endpoint: NWEndpoint) -> Bool {
        guard case let .hostPort(host, _) = endpoint else {
            return false
        }

        switch host {
        case .ipv4(let ip):
            return ip.debugDescription == "127.0.0.1"
        case .ipv6(let ip):
            return ip.debugDescription == "::1"
        case .name(let name, _):
            return name == "localhost"
        @unknown default:
            return false
        }
    }
}

private struct ParsedHTTPRequest {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data
}
