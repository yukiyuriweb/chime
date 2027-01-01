import Foundation
import Network

struct HTTPRequest: Equatable, Sendable {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data
}

struct HTTPResponse: Sendable {
    let statusCode: Int
    let reason: String
    let body: Data

    static func json(_ object: some Encodable, statusCode: Int = 200, reason: String = "OK") -> HTTPResponse {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = (try? encoder.encode(object)) ?? Data("{}".utf8)
        return HTTPResponse(statusCode: statusCode, reason: reason, body: data)
    }

    static func status(_ code: Int, reason: String, message: String) -> HTTPResponse {
        struct ErrorBody: Encodable { let error: String }
        return .json(ErrorBody(error: message), statusCode: code, reason: reason)
    }

    func serialize() -> Data {
        var header = "HTTP/1.1 \(statusCode) \(reason)\r\n"
        header += "Content-Type: application/json; charset=utf-8\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Connection: close\r\n"
        header += "\r\n"
        var data = Data(header.utf8)
        data.append(body)
        return data
    }
}

enum HTTPRequestParser {
    static let maxRequestBytes = 256 * 1024

    enum ParseResult: Sendable {
        case needMoreData
        case request(HTTPRequest)
        case invalid
    }

    static func parse(_ buffer: Data) -> ParseResult {
        if buffer.count > maxRequestBytes {
            return .invalid
        }

        let separator = Data([13, 10, 13, 10]) // \r\n\r\n
        guard let headerEndRange = buffer.range(of: separator) else {
            return .needMoreData
        }

        let headerData = buffer[..<headerEndRange.lowerBound]
        guard let headerString = String(data: headerData, encoding: .utf8) else {
            return .invalid
        }

        let lines = headerString.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            return .invalid
        }

        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else {
            return .invalid
        }

        let method = String(parts[0]).uppercased()
        let rawTarget = String(parts[1])
        let path = rawTarget.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? rawTarget

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colonIndex = line.firstIndex(of: ":") else { continue }
            let key = line[..<colonIndex].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }

        let contentLength: Int
        if let rawLength = headers["content-length"] {
            guard let parsed = Int(rawLength), parsed >= 0, parsed <= maxRequestBytes else {
                return .invalid
            }
            contentLength = parsed
        } else {
            contentLength = 0
        }

        let headerEndOffset = buffer.distance(from: buffer.startIndex, to: headerEndRange.upperBound)
        if contentLength > maxRequestBytes - headerEndOffset {
            return .invalid
        }

        let bodySlice = buffer[headerEndRange.upperBound...]
        if bodySlice.count < contentLength {
            return .needMoreData
        }

        let body = Data(bodySlice.prefix(contentLength))
        return .request(HTTPRequest(method: method, path: path, headers: headers, body: body))
    }
}

final class NotificationServer: @unchecked Sendable {
    static let defaultPort: UInt16 = 47321

    struct Handlers: Sendable {
        let onList: @Sendable () async -> [NotificationItem]
        let onReceive: @Sendable (NotificationItem) async -> Void
        let onDismiss: @Sendable (String) async -> Bool
        let onClearAll: @Sendable () async -> Void
        let onHealthCount: @Sendable () async -> Int
    }

    private let port: UInt16
    private let handlers: Handlers
    private let onStateChange: @Sendable (Bool, UInt16?, String?) -> Void
    private let queue = DispatchQueue(label: "local.chime.http-server")
    private var listener: NWListener?

    init(
        port: UInt16 = defaultPort,
        handlers: Handlers,
        onStateChange: @escaping @Sendable (Bool, UInt16?, String?) -> Void = { _, _, _ in }
    ) {
        self.port = port
        self.handlers = handlers
        self.onStateChange = onStateChange
    }

    func start() {
        stop()

        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            onStateChange(false, nil, "Invalid port \(port).")
            return
        }

        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: nwPort)

        do {
            let listener = try NWListener(using: parameters)
            self.listener = listener

            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self else { return }
                switch state {
                case .ready:
                    let actualPort = listener?.port?.rawValue ?? self.port
                    self.onStateChange(true, actualPort, nil)
                case .failed(let error):
                    self.onStateChange(false, nil, error.localizedDescription)
                case .cancelled:
                    self.onStateChange(false, nil, nil)
                default:
                    break
                }
            }

            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection: connection)
            }

            listener.start(queue: queue)
        } catch {
            onStateChange(false, nil, error.localizedDescription)
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(connection: NWConnection) {
        connection.start(queue: queue)
        receiveLoop(connection: connection, buffer: Data())
    }

    private func receiveLoop(connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }

            if error != nil {
                connection.cancel()
                return
            }

            var nextBuffer = buffer
            if let data {
                nextBuffer.append(data)
            }

            switch HTTPRequestParser.parse(nextBuffer) {
            case .needMoreData:
                if isComplete {
                    self.send(response: .status(400, reason: "Bad Request", message: "Incomplete request."), on: connection)
                } else {
                    self.receiveLoop(connection: connection, buffer: nextBuffer)
                }
            case .invalid:
                self.send(response: .status(400, reason: "Bad Request", message: "Malformed HTTP request."), on: connection)
            case .request(let request):
                Task {
                    let response = await self.route(request)
                    self.send(response: response, on: connection)
                }
            }
        }
    }

    private func route(_ request: HTTPRequest) async -> HTTPResponse {
        switch (request.method, request.path) {
        case ("GET", "/health"):
            struct HealthBody: Encodable {
                let status: String
                let count: Int
            }
            let count = await handlers.onHealthCount()
            return .json(HealthBody(status: "ok", count: count))

        case ("GET", "/notifications"):
            let items = await handlers.onList()
            return .json(items)

        case ("POST", "/notify"):
            let contentType = request.headers["content-type"]?.lowercased() ?? ""
            guard contentType.hasPrefix("application/json") else {
                return .status(415, reason: "Unsupported Media Type", message: "Content-Type must be application/json.")
            }

            let payload: IncomingNotificationPayload
            do {
                payload = try JSONDecoder().decode(IncomingNotificationPayload.self, from: request.body)
            } catch {
                return .status(400, reason: "Bad Request", message: NotificationPayloadError.invalidJSON.localizedDescription)
            }

            let item: NotificationItem
            do {
                item = try payload.toNotificationItem()
            } catch {
                return .status(400, reason: "Bad Request", message: error.localizedDescription)
            }

            await handlers.onReceive(item)
            struct CreatedBody: Encodable {
                let id: String
                let status: String
            }
            return .json(CreatedBody(id: item.id, status: "ok"), statusCode: 201, reason: "Created")

        case ("DELETE", "/notifications"):
            await handlers.onClearAll()
            struct StatusBody: Encodable { let status: String }
            return .json(StatusBody(status: "ok"))

        case ("DELETE", let path) where path.hasPrefix("/notifications/"):
            let rawID = String(path.dropFirst("/notifications/".count))
            let id = rawID.removingPercentEncoding ?? rawID
            guard !id.isEmpty else {
                return .status(400, reason: "Bad Request", message: "Notification id is required.")
            }
            let removed = await handlers.onDismiss(id)
            struct DeleteBody: Encodable {
                let id: String
                let removed: Bool
            }
            return .json(DeleteBody(id: id, removed: removed))

        default:
            return .status(404, reason: "Not Found", message: "Unknown endpoint \(request.method) \(request.path).")
        }
    }

    private func send(response: HTTPResponse, on connection: NWConnection) {
        let data = response.serialize()
        connection.send(content: data, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
