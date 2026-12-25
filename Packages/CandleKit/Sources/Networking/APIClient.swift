import Foundation

/// Transport abstraction; tests swap it for a stub.
public protocol HTTPClient: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// URLSession transport with MOEX certificate pinning.
public final class URLSessionHTTPClient: HTTPClient {
    private let session: URLSession
    private let pinning: PinningSessionDelegate?

    public init(session: URLSession, pinning: PinningSessionDelegate? = nil) {
        self.session = session
        self.pinning = pinning
    }

    /// Session with pinning delegate and sane timeouts. URLCache is off: caching is done by the repository.
    public static func pinned(evaluator: TrustEvaluator? = .bundled()) -> URLSessionHTTPClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        configuration.waitsForConnectivity = false
        configuration.urlCache = nil
        configuration.httpAdditionalHeaders = ["Accept": "application/json", "User-Agent": "Candle-iOS/1.0"]
        let delegate = PinningSessionDelegate(evaluator: evaluator)
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        return URLSessionHTTPClient(session: session, pinning: delegate)
    }

    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let box = TaskBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let task = session.dataTask(with: request) { [pinning] data, response, error in
                    if let error {
                        let identifier = box.task?.taskIdentifier ?? -1
                        if pinning?.consumeRejection(taskIdentifier: identifier) == true {
                            continuation.resume(throwing: NetworkError.untrustedServer)
                        } else {
                            let nsError = error as NSError
                            networkLog.error("""
                                Request failed: \(nsError.domain, privacy: .public) \(nsError.code, privacy: .public) \
                                \(nsError.userInfo.description, privacy: .private)
                                """)
                            continuation.resume(throwing: error)
                        }
                        return
                    }
                    guard let data, let http = response as? HTTPURLResponse else {
                        continuation.resume(throwing: NetworkError.transport(code: -1))
                        return
                    }
                    continuation.resume(returning: (data, http))
                }
                box.task = task
                task.resume()
            }
        } onCancel: {
            box.task?.cancel()
        }
    }
}

/// Holds the data task so the cancellation handler and completion can reach it.
private final class TaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _task: URLSessionDataTask?
    var task: URLSessionDataTask? {
        get { lock.withLock { _task } }
        set { lock.withLock { _task = newValue } }
    }
}

/// ISS endpoint description.
public struct Endpoint: Sendable, Equatable {
    public let path: String
    public let query: [URLQueryItem]

    public init(path: String, query: [URLQueryItem] = []) {
        self.path = path
        self.query = query
    }

    public func url(base: URL) -> URL {
        let full = base.appendingPathComponent(path)
        guard var components = URLComponents(url: full, resolvingAgainstBaseURL: false) else { return full }
        components.queryItems = [URLQueryItem(name: "iss.meta", value: "off")] + query
        return components.url ?? full
    }
}

/// Sends ISS requests with retries and maps every failure to `NetworkError`.
public final class APIClient: Sendable {
    public static let defaultBaseURL: URL = {
        guard let url = URL(string: "https://iss.moex.com/iss") else { preconditionFailure("Invalid ISS base URL") }
        return url
    }()

    private let http: HTTPClient
    private let baseURL: URL
    private let retryPolicy: RetryPolicy
    private let sleeper: Sleeper

    public init(http: HTTPClient, baseURL: URL = APIClient.defaultBaseURL, retryPolicy: RetryPolicy = .default, sleeper: Sleeper = TaskSleeper()) {
        self.http = http
        self.baseURL = baseURL
        self.retryPolicy = retryPolicy
        self.sleeper = sleeper
    }

    public func document(_ endpoint: Endpoint) async throws -> ISSDocument {
        let data = try await send(endpoint)
        do {
            return try JSONDecoder().decode(ISSDocument.self, from: data)
        } catch {
            throw NetworkError.decoding(String(describing: error))
        }
    }

    public func send(_ endpoint: Endpoint) async throws -> Data {
        let request = URLRequest(url: endpoint.url(base: baseURL))
        var attempt = 1
        while true {
            do {
                try Task.checkCancellation()
                let (data, response) = try await http.data(for: request)
                switch response.statusCode {
                case 200..<300: return data
                case 400..<500 where response.statusCode != 429: throw NetworkError.client(status: response.statusCode)
                default: throw NetworkError.server(status: response.statusCode)
                }
            } catch {
                let mapped = NetworkError.from(error)
                guard retryPolicy.shouldRetry(mapped, attempt: attempt) else { throw mapped }
                try await sleeper.sleep(seconds: retryPolicy.delay(forAttempt: attempt))
                attempt += 1
            }
        }
    }
}
