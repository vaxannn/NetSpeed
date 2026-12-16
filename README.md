# NetSpeed for macOS

Ultra-lightweight native macOS Menu Bar network speed monitor (adapted & optimized from VCloud's NetSpeed).

## Highlights
- **Zero log spam & zero daemon polling:** Reads BSD `getifaddrs` (`AF_LINK` / `if_data`) directly — never invokes `CoreWLAN`, `airportd`, or subprocesses.
- **Tight responsive Menu Bar typography & zero WindowServer spam:** CoreText + vector `↑` / `↓` arrows hug the live speed values tightly inside a `CALayer`-backed status item sized to the user's chosen font size (`9.0–13.0 pt`, configurable via `−` / `+` in Settings), updating only when values change.
- **Ultra-low RAM & CPU:** Lazy SwiftUI popover is torn down immediately on close; timer pauses completely during display/Mac sleep (`0.0% CPU`) and coalesces wakeups via `DispatchSourceTimer` leeway.
- **Native macOS UX:** Stacked `↑` / `↓` live speeds in the Menu Bar, customizable Menu Bar text size (`9.0–13.0 pt`), VCloud chronograph dual-arc gauge, live sparkline, Wi-Fi / Wired breakdown, session totals, `KB/s · MB/s` or `Kbps · Mbps` toggle, configurable refresh rate (`0.5s – 5s`), and native `SMAppService` Launch at Login.

## Build & Install
```bash
./build.sh
```
Compiles an Apple Silicon (`arm64`) release binary, generates the Retina macOS squircle `AppIcon.icns`, bundles `NetSpeed.app`, ad-hoc signs it, and installs to `/Applications/NetSpeed.app`.
