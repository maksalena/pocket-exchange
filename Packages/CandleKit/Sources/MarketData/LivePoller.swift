import Foundation
import Combine
import UIKit

/// Periodically runs an async refresh while a screen is visible.
///
/// - pauses while offline and resumes with an immediate refresh when the connection returns;
/// - pauses while the app is in background;
/// - never overlaps refreshes: the next tick is scheduled after the previous one finishes.
@MainActor
public final class LivePoller {
    public private(set) var isRunning = false
    public private(set) var tickCount = 0

    private let interval: () -> TimeInterval
    private let networkStatus: NetworkStatusProviding?
    private let action: @MainActor () async -> Void
    private var loop: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var isOnline = true
    private var isActive = true

    public init(
        interval: @escaping () -> TimeInterval,
        networkStatus: NetworkStatusProviding?,
        notificationCenter: NotificationCenter = .default,
        action: @escaping @MainActor () async -> Void
    ) {
        self.interval = interval
        self.networkStatus = networkStatus
        self.action = action
        isOnline = networkStatus?.isOnline ?? true

        networkStatus?.isOnlinePublisher
            .dropFirst()
            .sink { [weak self] online in self?.setOnline(online) }
            .store(in: &cancellables)
        notificationCenter.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in self?.setActive(false) }
            .store(in: &cancellables)
        notificationCenter.publisher(for: UIApplication.willEnterForegroundNotification)
            .sink { [weak self] _ in self?.setActive(true) }
            .store(in: &cancellables)
    }

    /// Starts polling. The first refresh happens after one interval (the screen just loaded its data).
    public func start(immediately: Bool = false) {
        guard !isRunning else { return }
        isRunning = true
        restartLoop(immediately: immediately)
    }

    public func stop() {
        isRunning = false
        loop?.cancel()
        loop = nil
    }

    private var canTick: Bool { isRunning && isOnline && isActive }

    private func setOnline(_ online: Bool) {
        guard online != isOnline else { return }
        isOnline = online
        restartLoop(immediately: online)
    }

    private func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        restartLoop(immediately: active)
    }

    private func restartLoop(immediately: Bool) {
        loop?.cancel()
        loop = nil
        guard canTick else { return }
        loop = Task { [weak self] in
            var first = true
            while !Task.isCancelled {
                guard let self else { return }
                if !(first && immediately) {
                    let seconds = max(0.01, self.interval())
                    try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                }
                first = false
                guard !Task.isCancelled, self.canTick else { return }
                self.tickCount += 1
                await self.action()
            }
        }
    }
}
