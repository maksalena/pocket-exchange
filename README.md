# PocketExchange — Moscow Exchange quotes

A minimal iOS app for Moscow Exchange (MOEX) stocks. It has a live market list, candlestick charts, a watchlist, a demo portfolio, and passcode / Face ID protection.

All screens are built in code with UIKit: no storyboards, no SwiftUI, no third-party dependencies. The project and its modules are named `Candle`; users see the app as **PocketExchange**.

| Market | Portfolio | Lock screen | Settings |
|---|---|---|---|
| ![](Packages/CandleKit/Tests/SnapshotTests/__Snapshots__/ScreenSnapshotTests/catalog-light.png) | ![](Packages/CandleKit/Tests/SnapshotTests/__Snapshots__/ScreenSnapshotTests/portfolio-dark.png) | ![](Packages/CandleKit/Tests/SnapshotTests/__Snapshots__/ScreenSnapshotTests/lock-light.png) | ![](Packages/CandleKit/Tests/SnapshotTests/__Snapshots__/ScreenSnapshotTests/settings-dark.png) |

*These images are the snapshot-test references, so the README always shows the UI that the tests check.*

## Features

- **Market**:
  - IMOEX, MOEX10, MOEXFN, MOEXOG and RGBI index cards (horizontal carousel);
  - all TQBR shares, sortable by turnover, gainers, losers or name;
  - prices flash when they change;
  - pull to refresh, swipe to add to the watchlist.
- **Search** across the whole exchange: 350 ms debounce and infinite scroll (server-side pagination).
- **Instrument screen**:
  - chart drawn with CALayer, candles or line, ranges 1D / 1W / 1M / 6M / 1Y / 5Y;
  - pinch to zoom, pan, long-press crosshair with an OHLC tooltip, double tap to reset;
  - 8-cell stats grid.
- **Watchlist**: reorder, swipe to delete, live updates.
- **Portfolio** (demo, no real trading):
  - value, all-time and daily P&L calculated with `Decimal`;
  - allocation bar drawn with CALayer;
  - buy form with lot-size validation, shown as a custom card transition.
- **Security**:
  - 4-digit passcode stored as a salted PBKDF2-SHA256 hash in the Keychain;
  - escalating lockout after 5 wrong attempts (survives app restarts);
  - Face ID / Touch ID;
  - auto-lock after a configurable time in background;
  - privacy blur in the app switcher;
  - certificate pinning.
- **Offline**:
  - network-first repository with a disk cache fallback;
  - an "offline · data from 14:32" caption and a global offline banner;
  - polling pauses with no network and in background.
- Light and dark appearance, VoiceOver labels, Reduce Motion respected.

## Architecture

MVVM + Combine for state, Coordinators for navigation, constructor DI from a single composition root. The code is split into 14 SPM modules inside the local `CandleKit` package. Feature modules never import each other: cross-feature navigation goes through coordinators in the app target.

```mermaid
graph TD
    App["App target<br/>AppDependencies · Coordinators · lock window"]
    subgraph Features
        Catalog[CatalogFeature]
        Watchlist[WatchlistFeature]
        Detail[DetailFeature]
        Portfolio[PortfolioFeature]
        Lock[LockFeature]
        Settings[SettingsFeature]
    end
    subgraph Core
        ChartKit
        DesignSystem
        MarketData["MarketData<br/>repository · poller · reachability"]
        Networking["Networking<br/>APIClient · retry · pinning · ISS decoding"]
        Persistence["Persistence<br/>DiskCache · Keychain · stores"]
        SecurityKit["SecurityKit<br/>PBKDF2 passcode · biometrics · auto-lock"]
        CoreKit["CoreKit<br/>models · Decimal math · formatters"]
    end
    App --> Features
    Catalog & Watchlist & Detail & Portfolio --> MarketData
    Detail --> ChartKit
    Lock & Settings --> SecurityKit
    Features --> DesignSystem
    MarketData --> Networking & Persistence
    SecurityKit --> Persistence
    Networking & Persistence & ChartKit & DesignSystem --> CoreKit
```

Each screen has one view-state struct published by its view model (`@Published var state`). The view controller renders it, and its only other job is to forward user intent back to the view model. View models expose outputs (`onOpenInstrument`, `onAddPosition`, …) that coordinators handle. Because view models know nothing about UIKit navigation, they are fully unit-testable.

## What each part demonstrates

| Topic | Where | Details |
|---|---|---|
| **1. Network layer** | `Networking`, `MarketData` | Typed `Endpoint` + `APIClient`; exponential backoff with jitter, retried only on transient errors (timeouts, 5xx, 429); errors mapped to a typed `NetworkError` with user-facing messages; decoding of the ISS `{columns, data}` table format; candle pagination (500 per page) and search pagination; `DiskCache` actor (memory + disk, file protection); network-first repository that falls back to the cache and marks the data as `.cached(savedAt)`; `NWPathMonitor` reachability. |
| **2. Live updates** | `LivePoller`, diffable `reconfigureItems` | The free MOEX ISS API has **no WebSocket feed**, so live data is an adaptive polling stream (5/10/30 s). Polling never overlaps requests and pauses offline or in background. Only changed cells are reconfigured, and a price flash marks the change. Drawing 1,300 candles takes about 2.5 ms (measured in a test). |
| **3. Complex UI** | `ChartKit`, `CardTransition`, catalog layout | `CAShapeLayer` candlestick / line chart with gradient fill, a "nice" axis tick algorithm and gestures (pinch, pan, long-press, double-tap). Compositional layout with an orthogonal-scrolling index carousel. Custom `UIPresentationController` card with interactive pan-to-dismiss. Unlock zoom transition. |
| **4. Combine + MVVM** | every `*ViewModel` | `@Published` state, `debounce` / `removeDuplicates` search pipeline, async/await + `Task` cancellation of stale chart loads, Swift 6 strict concurrency. |
| **5. Security** | `SecurityKit`, `LockFeature`, `TrustEvaluator` | PBKDF2-SHA256 (120k iterations, 16-byte random salt), constant-time compare, Keychain items `WhenUnlockedThisDeviceOnly`, persistent lockout (30 s → 15 min), LocalAuthentication behind a protocol, a separate lock window, app-switcher privacy cover. **Certificate pinning**: `*.moex.com` must chain to the bundled *Russian Trusted Root CA* (its SHA-256 fingerprint is checked at startup). |
| **6. Modular architecture** | `Packages/CandleKit` | 14 modules, coordinators, a single composition root (`AppDependencies`) with `live()` and `uiTesting()` graphs. |
| **7. Tests** | `Tests/`, `UITests/` | 150+ unit tests (formatters, Decimal math, retry, pinning, ISS decoding, cache, repository, poller, every view model, passcode flows). **Snapshot tests** of 7 screens and components with 17 light and dark reference images, using a small dependency-free helper. 14 **XCUITests** on deterministic demo data, including real Keychain, auto-lock after backgrounding, Face ID success / failure and the full portfolio flow. |

### Notes on the exchange's TLS

`iss.moex.com` uses a certificate issued by the Russian Trusted Root CA, and iOS does not trust that root. Two pieces work together to make the connection still secure:

- **Pinning.** `TrustEvaluator` sets the bundled root as the *only* anchor for `*.moex.com`. Any other chain is rejected and reported as `NetworkError.untrustedServer`.
- **ATS exception.** App Transport Security would reject the chain before the delegate could evaluate it, so `Info.plist` contains an exception for `moex.com`. All requests still use HTTPS; a unit test asserts this.

Market data from the free API is delayed by 15 minutes, and the UI says so.

## Running

Requirements: Xcode 16+ (developed with Xcode 26), iOS 17+, [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
cp Configs/Local.xcconfig.example Configs/Local.xcconfig   # put your Team ID there (git-ignored); only needed for devices
xcodegen generate && open Candle.xcodeproj    # the project file is generated, not committed

./scripts/test-package.sh                     # unit + snapshot tests
./scripts/test-ui.sh                          # XCUITests
./scripts/run-app.sh -uiTesting -seedPortfolio -pin 1234   # demo data with flags
```

Demo-mode launch arguments (used by UI tests):

| Argument | Effect |
|---|---|
| `-uiTesting` | deterministic offline demo market instead of MOEX |
| `-liveTicks` | prices move on every poll |
| `-offline` | simulate no network |
| `-seedFavorites`, `-seedPortfolio` | prefilled data |
| `-pin 1234` | start locked with this passcode |
| `-biometrics success\|fail` | stubbed Face ID |
| `-autoLock 0` | lock immediately after backgrounding |
| `-keychain` | use the real Keychain (separate service) |
| `-startTab N` | open tab N |

Live network tests are opt-in: `TEST_RUNNER_LIVE_TESTS=1 ./scripts/test-package.sh`.

Snapshot references are recorded on an iPhone 16 Pro simulator with iOS 18.2. To record them again, delete the PNG, or run with `TEST_RUNNER_SNAPSHOT_RECORD=1`.

Releasing to the App Store (metadata, privacy answers, review notes, checklist): see [AppStore/README.md](AppStore/README.md). Privacy policy: [PRIVACY.md](PRIVACY.md).

## Project layout

```
App/                 app target: AppDelegate, SceneDelegate, composition root, coordinators, privacy manifest
AppStore/            App Store metadata and 6.9" screenshots (./scripts/appstore-screenshots.sh)
Configs/             signing xcconfig; Local.xcconfig with the Team ID is git-ignored
Packages/CandleKit/  all modules + tests
UITests/             XCUITest suite
scripts/             build, run and test scripts, icon generator
project.yml          XcodeGen spec
```
