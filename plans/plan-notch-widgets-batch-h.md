# Plan — Widgets: device batteries, countdown, stocks, system monitor

## Goal

Four new widgets, each with standard / small / wide looks and a detail page, built only through `WidgetRegistry` and `ServiceRegistry`. `IslandModel` is not changed: each widget owns a small `ObservableObject` store (`.shared`), so its updates redraw only its own cards.

```mermaid
flowchart LR
    DS[DevicesService\nIOPS + IORegistry 60 s\nsystem_profiler 5 min] --> D[DevicesStore]
    SS[StocksService\nYahoo chart API 5 min] --> Q[StocksStore]
    MS[SystemMonitorService\nmach + getifaddrs\n2 s open / 16 s closed] --> S[SystemStats]
    C[CountdownStore\nUserDefaults] --> W
    D --> W[Widgets + detail pages]
    Q --> W
    S --> W
```

## Data sources

| Widget | Source | Notes |
|--------|--------|-------|
| Batteries | Mac: `IOPSCopyPowerSourcesInfo`. Mouse, keyboard, trackpad: IORegistry `AppleDeviceManagementHIDEventService` → `BatteryPercent`. AirPods and headphones: `system_profiler SPBluetoothDataType -json` (left / right / case, last known level when disconnected), off the main thread | iPhone is not exposed without private APIs (out of scope) |
| Countdown | User entries `{title, date, symbol}` in defaults `countdowns`; days computed from `model.clock` | Add / delete in the detail page |
| Stocks / crypto | `query1.finance.yahoo.com/v8/finance/chart/<SYMBOL>?range=1d&interval=15m`: price, previous close, intraday series | No key. Only the ticker symbols are sent. Default list: AAPL, NVDA, BTC-EUR |
| System | CPU: `host_statistics(HOST_CPU_LOAD_INFO)` deltas. Memory: `host_statistics64(HOST_VM_INFO64)` (app + wired + compressed). Network: `getifaddrs` byte deltas (32-bit wrap handled). Temperature: `ProcessInfo.thermalState` | Real °C needs private SMC / HID APIs (out of scope). 60-point history for the sparklines |

## Files

- `Widgets/DevicesWidget.swift`, `Widgets/CountdownWidget.swift`, `Widgets/StocksWidget.swift`, `Widgets/SystemWidget.swift`: model, store, service, views, spec.
- `Views/Shared/Sparkline.swift`
- `WidgetRegistry.all` and `ServiceRegistry.all`: 4 + 3 lines.

## Testing

- Build, then check the log for no errors.
- Real-window capture of a page holding the four widgets.
- Idle CPU stays ≈ 1 %.

## Results

- All four widgets are built, registered and rendered in the debug gallery (`/tmp/notch-widgets.png`, written by the `snapshot` command): batteries (MacBook 93 %, AirPods Pro 80 %), stocks (AAPL, NVDA, BTC with sparklines), system (CPU, RAM, network, thermal state) and countdown (empty state).
- **iPhone:** the private `BatteryCenter` controller returns no device to a third-party process. Instead an iOS Shortcuts automation writes `iphone-battery.txt` to iCloud Drive › Buddy Notch, and the steps are shown in the detail page.
- **Weather:** the place came from wttr.in's IP guess (often a nearby town, not the real city). It is now a city setting (`weatherCity`) or, when empty, the Mac's Location Services coordinates. Info.plist got the location usage strings.
- Stock rows are one line in the standard and wide looks so three fit; the first pass overflowed.
- Idle CPU is about 1.8 %. Short spikes come only from the snapshot render and system_profiler.
