import Foundation
import Combine
import Network

/// Connectivity status for the UI (offline banner, pausing live quotes).
@MainActor
public protocol NetworkStatusProviding: AnyObject {
    var isOnline: Bool { get }
    var isOnlinePublisher: AnyPublisher<Bool, Never> { get }
}

/// `NWPathMonitor` wrapper that publishes on the main actor.
@MainActor
public final class NetworkMonitor: NetworkStatusProviding {
    private let subject = CurrentValueSubject<Bool, Never>(true)
    private let monitor = NWPathMonitor()

    public var isOnline: Bool { subject.value }
    public var isOnlinePublisher: AnyPublisher<Bool, Never> { subject.removeDuplicates().eraseToAnyPublisher() }

    public init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.subject.send(online) }
        }
        monitor.start(queue: DispatchQueue(label: "com.maksimova.candle.network-monitor"))
    }

    deinit {
        monitor.cancel()
    }
}

/// Manually controlled status for tests and UI-test mode.
@MainActor
public final class StaticNetworkStatus: NetworkStatusProviding {
    private let subject: CurrentValueSubject<Bool, Never>

    public init(isOnline: Bool = true) {
        subject = CurrentValueSubject(isOnline)
    }

    public var isOnline: Bool { subject.value }
    public var isOnlinePublisher: AnyPublisher<Bool, Never> { subject.removeDuplicates().eraseToAnyPublisher() }

    public func set(_ online: Bool) {
        subject.send(online)
    }
}
