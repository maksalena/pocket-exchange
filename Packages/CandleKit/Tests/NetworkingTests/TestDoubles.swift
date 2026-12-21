import Foundation
@testable import Networking

/// Scripted HTTP transport: returns queued results in order and records requests.
final class StubHTTPClient: HTTPClient, @unchecked Sendable {
    enum Reply {
        case status(Int, Data = Data())
        case failure(Error)
    }

    private let lock = NSLock()
    private var replies: [Reply]
    private var handler: ((URLRequest) -> Reply)?
    private(set) var requests: [URLRequest] = []

    init(_ replies: [Reply] = []) {
        self.replies = replies
    }

    init(handler: @escaping (URLRequest) -> Reply) {
        self.replies = []
        self.handler = handler
    }

    var requestCount: Int { lock.withLock { requests.count } }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let reply: Reply = lock.withLock {
            requests.append(request)
            if let handler { return handler(request) }
            return replies.isEmpty ? .status(500) : replies.removeFirst()
        }
        switch reply {
        case .status(let code, let data):
            return (data, HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
        case .failure(let error):
            throw error
        }
    }
}

/// Records requested delays instead of sleeping.
final class RecordingSleeper: Sleeper, @unchecked Sendable {
    private let lock = NSLock()
    private var _delays: [TimeInterval] = []
    var delays: [TimeInterval] { lock.withLock { _delays } }

    func sleep(seconds: TimeInterval) async throws {
        lock.withLock { _delays.append(seconds) }
    }
}

enum Fixture {
    static func data(_ name: String) -> Data {
        let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!
        return try! Data(contentsOf: url)
    }
}

extension URLRequest {
    func queryValue(_ name: String) -> String? {
        URLComponents(url: url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }
}
