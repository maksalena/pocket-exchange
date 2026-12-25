import Foundation
import Security
import CryptoKit
import os

let networkLog = Logger(subsystem: "com.maksimova.candle.app", category: "network")

/// Certificate pinning for MOEX hosts.
///
/// iss.moex.com is signed by the Russian Trusted Root CA, which is not in Apple's trust store.
/// Instead of disabling TLS validation, the app ships that root and trusts it — and only it —
/// for `*.moex.com`. Every other host goes through the default system evaluation.
///
/// `@unchecked`: the only state is an immutable array of certificates created once in `init`.
/// `SecCertificate` is immutable and thread-safe, but only the iOS 26 SDK marks it `Sendable`.
public final class TrustEvaluator: @unchecked Sendable {
    /// SHA-256 of the bundled root (DER). Protects against a swapped resource.
    public static let pinnedRootSHA256 = "d26d2d0231b7c39f92cc738512ba54103519e4405d68b5bd703e9788ca8ecf31"
    public static let pinnedHostSuffix = "moex.com"

    private let anchors: [SecCertificate]

    public init(anchors: [SecCertificate]) {
        self.anchors = anchors
    }

    /// Loads the bundled root and checks its fingerprint. Returns nil if the resource is missing or altered.
    public static func bundled() -> TrustEvaluator? {
        guard let url = Bundle.module.url(forResource: "RussianTrustedRootCA", withExtension: "cer"),
              let data = try? Data(contentsOf: url),
              sha256Hex(data) == pinnedRootSHA256,
              let certificate = SecCertificateCreateWithData(nil, data as CFData) else {
            networkLog.fault("Pinned root certificate is missing or altered")
            return nil
        }
        return TrustEvaluator(anchors: [certificate])
    }

    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func isPinnedHost(_ host: String) -> Bool {
        let host = host.lowercased()
        return host == pinnedHostSuffix || host.hasSuffix("." + pinnedHostSuffix)
    }

    /// `true` when the chain validates against the pinned root only.
    public func evaluate(_ trust: SecTrust, host: String) -> Bool {
        SecTrustSetPolicies(trust, SecPolicyCreateSSL(true, host as CFString))
        SecTrustSetAnchorCertificates(trust, anchors as CFArray)
        SecTrustSetAnchorCertificatesOnly(trust, true)
        var error: CFError?
        let trusted = SecTrustEvaluateWithError(trust, &error)
        if !trusted {
            networkLog.error("Pinning rejected \(host, privacy: .public): \(error.map { String(describing: $0) } ?? "unknown", privacy: .public)")
        }
        return trusted
    }
}

/// URLSession delegate that applies `TrustEvaluator` to MOEX hosts.
///
/// Implemented at task level so a rejected handshake can be told apart from a user cancellation:
/// URLSession reports both as `NSURLErrorCancelled`.
public final class PinningSessionDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let evaluator: TrustEvaluator?
    private let lock = NSLock()
    private var rejectedTasks: Set<Int> = []

    public init(evaluator: TrustEvaluator?) {
        self.evaluator = evaluator
    }

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              TrustEvaluator.isPinnedHost(space.host) else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        guard let trust = space.serverTrust, let evaluator, evaluator.evaluate(trust, host: space.host) else {
            lock.withLock { _ = rejectedTasks.insert(task.taskIdentifier) }
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    /// Returns (and forgets) whether the task was cancelled because pinning failed.
    func consumeRejection(taskIdentifier: Int) -> Bool {
        lock.withLock { rejectedTasks.remove(taskIdentifier) != nil }
    }
}
