# NetSpeed for macOS

<p align="center">
  <img src="Resources/NetSpeedLogo.png" width="128" height="128" alt="NetSpeed Icon" />
</p>

<p align="center">
  <strong>Ultra-lightweight native macOS Menu Bar network speed monitor built with Swift, CoreText, and BSD <code>getifaddrs</code>.</strong>
</p>

<p align="center">
  <a href="https://github.com/vaxannn/NetSpeed/releases/latest">
    <img src="https://img.shields.io/github/v/release/vaxannn/NetSpeed?style=for-the-badge&label=Download%20DMG&color=2ea44f" alt="Download Latest Release" />
  </a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B-000000?style=for-the-badge&logo=apple&logoColor=white" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Apple-Notarized-2ea44f?style=for-the-badge&logo=apple&logoColor=white" alt="Apple Notarized" />
  <img src="https://img.shields.io/badge/Apple%20Silicon-arm64-000000?style=for-the-badge&logo=apple&logoColor=white" alt="Apple Silicon" />
</p>

---

## Highlights

- **Zero Log Spam & Zero Daemon Polling:** Reads BSD `getifaddrs` (`AF_LINK` / `if_data`) directly — never invokes `CoreWLAN`, `airportd`, or background shell subprocesses.
- **Crisp Menu Bar Typography:** Stacked `↑` / `↓` live upload & download speeds rendered via CoreText + vector arrows inside a `CALayer`-backed status item, with customizable Menu Bar font size (`9.0 – 13.0 pt`) that updates only when values change.
- **Ultra-Low CPU & RAM:** Lazy SwiftUI popover tears down immediately on close; sampling timer pauses completely during display/Mac sleep (`0.0% CPU`) and coalesces wakeups via `DispatchSourceTimer` leeway.
- **Rich Native Popover:** Dual-arc chronograph speed gauge, live sparkline graph, Wi-Fi / Wired interface breakdown, session totals, `KB/s · MB/s` or `Kbps · Mbps` unit toggle, adjustable refresh rate (`0.5s – 5s`), bilingual **English / Armenian (`EN` / `HY`)** interface, and native `SMAppService` Launch at Login.

---

## Download & Install

1. Download **`NetSpeed-1.2.0.dmg`** (or `.zip`) from the [**Latest Release**](https://github.com/vaxannn/NetSpeed/releases/latest).
2. Open the `.dmg`, drag **NetSpeed** into **Applications**, and launch — signed with Apple Developer ID and notarized by Apple for instant Gatekeeper approval.

---

## Requirements

- macOS 14.0 (Sonoma) or newer
- Apple Silicon (`arm64`)

---

## Build from Source

```bash
./build.sh
```

Compiles an Apple Silicon (`arm64`) release binary, generates the Retina macOS squircle `AppIcon.icns`, bundles `NetSpeed.app`, ad-hoc signs it, and installs to `/Applications/NetSpeed.app`.
