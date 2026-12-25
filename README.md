# PocketExchange

An iPhone app for following stocks on the Moscow Exchange. It shows the market, candlestick charts, a watchlist and a demo portfolio, and can be locked with a passcode or Face ID.

I wrote it as a portfolio project to practise the parts of iOS work I care about most: networking, custom UI and app architecture. Everything is UIKit, laid out in code, with no third-party libraries. Inside the repo the project is still called `Candle` (that was the working name), but the app itself is PocketExchange.

| Market | Portfolio | Lock screen | Settings |
|---|---|---|---|
| ![](Packages/CandleKit/Tests/SnapshotTests/__Snapshots__/ScreenSnapshotTests/catalog-light.png) | ![](Packages/CandleKit/Tests/SnapshotTests/__Snapshots__/ScreenSnapshotTests/portfolio-dark.png) | ![](Packages/CandleKit/Tests/SnapshotTests/__Snapshots__/ScreenSnapshotTests/lock-light.png) | ![](Packages/CandleKit/Tests/SnapshotTests/__Snapshots__/ScreenSnapshotTests/settings-dark.png) |

These pictures are the reference images from the snapshot tests, so they can't drift away from what the app really looks like.

## Features

**Market.** Index cards at the top (IMOEX, MOEX10, MOEXFN, MOEXOG, RGBI) and the full list of TQBR shares below. You can sort by turnover, gainers, losers or name. A price briefly flashes when it changes. Pull down to refresh, swipe a row to add it to the watchlist.

**Search.** Searches the whole exchange, not just the loaded list. It waits 350 ms after you stop typing and loads more results as you scroll.

**Instrument screen.** A chart for 1D, 1W, 1M, 6M, 1Y or 5Y, as candles or a line. Pinch to zoom, drag to pan, long-press to see open/high/low/close for a candle, double-tap to reset. Below the chart there's a small grid with the day's stats.

**Watchlist.** Your saved stocks with live prices. Reorder them in edit mode or swipe to delete.

**Portfolio.** A demo tracker, not real trading. You add purchases and it shows the current value, profit for all time and for today, and how the money is split between stocks. Money is calculated with `Decimal`, not `Double`. The buy form checks that the quantity is a multiple of the lot size and slides up as a card with my own transition.

**Security.** An optional 4-digit passcode. It's stored in the Keychain as a PBKDF2 hash, and after 5 wrong tries input is blocked for a while (the block survives restarting the app). You can also unlock with Face ID or Touch ID. The app locks itself after a chosen time in the background and blurs its content in the app switcher. Connections to the exchange use certificate pinning.

**Offline.** The last loaded data is cached on disk. Without network the app keeps working from the cache, says when the data is from ("offline · data from 14:32") and shows a banner. Polling stops while offline or in the background.

It supports light and dark mode, VoiceOver and Reduce Motion.

## Architecture

Screens use MVVM with Combine, navigation goes through coordinators, and dependencies are passed in through initializers from one place, `AppDependencies`. The code is split into 14 modules (SPM targets) inside one local package, `CandleKit`. Feature modules don't import each other; when one screen needs to open another, the coordinators in the app target handle it.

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

Every view model publishes a single `state` struct. The view controller draws whatever is in it and tells the view model what the user did, nothing more. When a screen needs to go somewhere, the view model calls a closure like `onOpenInstrument` and the coordinator decides what to show. View models don't touch UIKit navigation at all, which is what makes them easy to unit-test.

## Where to look in the code

| Topic | Where | What's there |
|---|---|---|
| **1. Networking** | `Networking`, `MarketData` | Endpoints and an `APIClient` with retries (exponential backoff with jitter, but only for errors worth retrying: timeouts, 5xx, 429). Errors become a `NetworkError` with a message the user can read. A decoder for the exchange's `{columns, data}` tables. Paging for candles (500 at a time) and for search. A `DiskCache` actor that keeps data in memory and on disk. The repository tries the network first and falls back to the cache, marking such data as `.cached(savedAt)`. Network status comes from `NWPathMonitor`. |
| **2. Live updates** | `LivePoller`, diffable `reconfigureItems` | The free exchange API has no WebSocket, so "live" means polling every 5, 10 or 30 seconds (your choice in settings). A new request never starts while the previous one is running, and polling pauses offline and in the background. Only cells whose data changed get updated. Drawing 1,300 candles takes about 2.5 ms; there's a test that measures it. |
| **3. Custom UI** | `ChartKit`, `CardTransition`, catalog layout | The chart is drawn with `CAShapeLayer`: candles or a line with a gradient, axis labels on round numbers, and the gestures above. The market screen uses a compositional layout with a horizontally scrolling row of index cards. The buy form is a custom `UIPresentationController` you can drag down to close. Unlocking zooms the lock screen away. |
| **4. Combine + MVVM** | every `*ViewModel` | `@Published` state, a search pipeline with `debounce` and `removeDuplicates`, async/await with cancellation of chart requests that are no longer needed. Swift 6 with strict concurrency checking. |
| **5. Security** | `SecurityKit`, `LockFeature`, `TrustEvaluator` | PBKDF2-SHA256 with 120k iterations and a random 16-byte salt, compared in constant time. Keychain items are `WhenUnlockedThisDeviceOnly`. Lockout grows from 30 s up to 15 min. Face ID sits behind a protocol so it can be faked in tests. The lock screen lives in its own window, and a cover hides the app in the app switcher. **Certificate pinning**: `*.moex.com` has to chain up to the bundled *Russian Trusted Root CA*, and the app checks that file's SHA-256 fingerprint before using it. |
| **6. Modules** | `Packages/CandleKit` | 14 modules, coordinators, and one place that builds everything (`AppDependencies`), with a `live()` setup and a `uiTesting()` setup. |
| **7. Tests** | `Tests/`, `UITests/` | More than 150 unit tests: formatters, `Decimal` math, retries, pinning, decoding, the cache, the repository, the poller, every view model and the passcode flows. **Snapshot tests** of 7 screens and components, 17 reference images in light and dark mode, using a small helper I wrote instead of a library. 14 **UI tests** on fixed demo data, including the real Keychain, auto-lock after leaving the app, Face ID success and failure, and adding a stock to the portfolio. |

### About the exchange's certificate

`iss.moex.com` uses a certificate from the Russian Trusted Root CA, which iOS doesn't trust out of the box. I didn't want to just switch off certificate checks, so two things work together:

- **Pinning.** `TrustEvaluator` makes the bundled root the *only* trusted anchor for `*.moex.com`. Any other chain is rejected and shows up as `NetworkError.untrustedServer`.
- **ATS exception.** App Transport Security would refuse the chain before my code ever saw it, so `Info.plist` has an exception for `moex.com`. Requests still go over HTTPS only, and a unit test checks that.

Data from the free API is 15 minutes behind, and the app says so on screen.

## Running

You need Xcode 26 (Swift 6.2), iOS 17 or later, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
cp Configs/Local.xcconfig.example Configs/Local.xcconfig   # put your Team ID there (git-ignored); only needed for devices
xcodegen generate && open Candle.xcodeproj    # the project file is generated, not committed

./scripts/test-package.sh                     # unit + snapshot tests
./scripts/test-ui.sh                          # UI tests
./scripts/run-app.sh -uiTesting -seedPortfolio -pin 1234   # demo data with flags
```

The UI tests launch the app with these arguments, and you can use them too:

| Argument | Effect |
|---|---|
| `-uiTesting` | fake offline market instead of the real exchange |
| `-liveTicks` | prices change on every update |
| `-offline` | pretend there's no network |
| `-seedFavorites`, `-seedPortfolio` | start with some data already added |
| `-pin 1234` | start locked with this passcode |
| `-biometrics success\|fail` | fake Face ID result |
| `-autoLock 0` | lock as soon as the app goes to the background |
| `-keychain` | use the real Keychain (under a separate name) |
| `-startTab N` | open tab N |

Tests that call the real exchange are off by default. Turn them on with `TEST_RUNNER_LIVE_TESTS=1 ./scripts/test-package.sh`.

The snapshot images were recorded on an iPhone 16 Pro simulator with iOS 18.2; other simulators render text slightly differently. To record them again, delete the PNG or run with `TEST_RUNNER_SNAPSHOT_RECORD=1`.

## Project layout

```
App/                 app target: AppDelegate, SceneDelegate, composition root, coordinators, privacy manifest
Configs/             signing xcconfig; Local.xcconfig with the Team ID is git-ignored
Packages/CandleKit/  all modules + tests
UITests/             UI tests
scripts/             build, run and test scripts, icon generator
project.yml          XcodeGen spec
```
