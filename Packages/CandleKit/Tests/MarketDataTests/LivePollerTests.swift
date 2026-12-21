import XCTest
import UIKit
@testable import MarketData

@MainActor
final class LivePollerTests: XCTestCase {
    private func wait(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
    }

    func testTicksWhileRunningAndStopsAfterStop() async {
        var ticks = 0
        let poller = LivePoller(interval: { 0.03 }, networkStatus: nil, action: { ticks += 1 })
        poller.start()
        await wait(0.2)
        XCTAssertGreaterThanOrEqual(ticks, 3)
        poller.stop()
        let stopped = ticks
        await wait(0.12)
        XCTAssertEqual(ticks, stopped)
        XCTAssertFalse(poller.isRunning)
    }

    func testImmediateStart() async {
        var ticks = 0
        let poller = LivePoller(interval: { 10 }, networkStatus: nil, action: { ticks += 1 })
        poller.start(immediately: true)
        await wait(0.05)
        XCTAssertEqual(ticks, 1)
        poller.stop()
    }

    func testPausesOfflineAndRefreshesImmediatelyOnReconnect() async {
        var ticks = 0
        let status = StaticNetworkStatus(isOnline: false)
        let poller = LivePoller(interval: { 0.03 }, networkStatus: status, action: { ticks += 1 })
        poller.start()
        await wait(0.15)
        XCTAssertEqual(ticks, 0)
        status.set(true)
        await wait(0.01)
        XCTAssertEqual(ticks, 1, "reconnect triggers an immediate refresh")
        status.set(false)
        let paused = ticks
        await wait(0.12)
        XCTAssertEqual(ticks, paused)
        poller.stop()
    }

    func testPausesInBackground() async {
        var ticks = 0
        let center = NotificationCenter()
        let poller = LivePoller(interval: { 0.03 }, networkStatus: nil, notificationCenter: center, action: { ticks += 1 })
        poller.start()
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        let paused = ticks
        await wait(0.15)
        XCTAssertEqual(ticks, paused)
        center.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        await wait(0.02)
        XCTAssertEqual(ticks, paused + 1)
        poller.stop()
    }

    func testRefreshesDoNotOverlap() async {
        var running = 0
        var maxConcurrent = 0
        let poller = LivePoller(interval: { 0.01 }, networkStatus: nil, action: {
            running += 1
            maxConcurrent = max(maxConcurrent, running)
            try? await Task.sleep(nanoseconds: 50_000_000)
            running -= 1
        })
        poller.start()
        await wait(0.3)
        poller.stop()
        XCTAssertEqual(maxConcurrent, 1)
    }
}
