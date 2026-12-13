import Foundation

enum ChatworkAPIError: LocalizedError, Equatable, Sendable {
    case emptyToken
    case unauthorized
    case rateLimited
    case httpError(Int)
    case networkError(String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .emptyToken:
            return String(localized: "Please enter your Chatwork API token.")
        case .unauthorized:
            return String(localized: "Invalid API token. Please check your token in Settings.")
        case .rateLimited:
            return String(localized: "Rate limit exceeded. Will retry automatically.")
        case .httpError(let code):
            return String(localized: "Chatwork returned an error (HTTP \(code)).")
        case .networkError(let detail):
            return String(localized: "Network error: \(detail)")
        case .invalidResponse:
            return String(localized: "Unexpected response from Chatwork.")
        }
    }
}

protocol ChatworkAPIClientProtocol: Sendable {
    func validateToken(_ token: String) async throws -> ChatworkMe
    func fetchRooms(token: String) async throws -> [ChatworkRoom]
    func fetchLatestMessage(roomId: Int, token: String) async throws -> ChatworkMessage?
}

extension ChatworkAPIClientProtocol {
    func fetchLatestMessage(roomId: Int, token: String) async throws -> ChatworkMessage? {
        nil
    }
}

struct ChatworkAPIClient: ChatworkAPIClientProtocol {
    static let defaultBaseURL = URL(string: "https://api.chatwork.com/v2")!

    private let baseURL: URL
    private let session: URLSession

    init(baseURL: URL = defaultBaseURL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    func validateToken(_ token: String) async throws -> ChatworkMe {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ChatworkAPIError.emptyToken }
        let data = try await request(path: "me", token: trimmed)
        do {
            return try JSONDecoder().decode(ChatworkMe.self, from: data)
        } catch {
            throw ChatworkAPIError.invalidResponse
        }
    }

    func fetchRooms(token: String) async throws -> [ChatworkRoom] {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ChatworkAPIError.emptyToken }
        let data = try await request(path: "rooms", token: trimmed)
        // Chatwork returns 204 No Content when there are no rooms.
        if data.isEmpty {
            return []
        }
        do {
            return try JSONDecoder().decode([ChatworkRoom].self, from: data)
        } catch {
            throw ChatworkAPIError.invalidResponse
        }
    }

    func fetchLatestMessage(roomId: Int, token: String) async throws -> ChatworkMessage? {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ChatworkAPIError.emptyToken }
        let data = try await request(
            path: "rooms/\(roomId)/messages",
            queryItems: [URLQueryItem(name: "force", value: "1")],
            token: trimmed
        )
        // Chatwork returns 204 No Content when there are no messages.
        if data.isEmpty {
            return nil
        }
        do {
            let messages = try JSONDecoder().decode([ChatworkMessage].self, from: data)
            return messages.last
        } catch {
            throw ChatworkAPIError.invalidResponse
        }
    }

    private func request(
        path: String,
        queryItems: [URLQueryItem] = [],
        token: String
    ) async throws -> Data {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        if !queryItems.isEmpty {
            components?.queryItems = queryItems
        }
        guard let url = components?.url else {
            throw ChatworkAPIError.invalidResponse
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(token, forHTTPHeaderField: "x-chatworktoken")
        req.timeoutInterval = 20

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw ChatworkAPIError.networkError(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw ChatworkAPIError.invalidResponse
        }

        switch http.statusCode {
        case 200:
            return data
        case 204:
            return Data()
        case 401:
            throw ChatworkAPIError.unauthorized
        case 429:
            throw ChatworkAPIError.rateLimited
        default:
            throw ChatworkAPIError.httpError(http.statusCode)
        }
    }
}
