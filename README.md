<p align="center">
  <img src="docs/images/app-icon.png" alt="Charge icon" width="128">
</p>

<h1 align="center">Charge</h1>

<h4 align="center">Your AI quota command center</h4>

<p align="center">
  Personal macOS menu-bar dashboard tracking quotas, costs, and accounts
  across 11+ AI coding subscriptions, with burn-rate predictions.
</p>

<p align="center">
  <a href="README.zh-CN.md">中文说明</a> · <strong>English</strong>
</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-111827?style=flat-square&logo=apple&logoColor=white">
  <img alt="SwiftUI" src="https://img.shields.io/badge/SwiftUI-Native-f97316?style=flat-square&logo=swift&logoColor=white">
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/badge/license-Apache%202.0-0ea5e9?style=flat-square"></a>
</p>

---

## Features

| Feature | Description |
| --- | --- |
| **11 Quota Providers** | Codex, Copilot, Cursor, Antigravity, Kiro, Warp, Gemini CLI, Kimi Code, MiniMax Token Plan, GLM, Droid — one dashboard |
| **Multi-account** | Multiple accounts per provider, independent refresh, one-click CLI account switching |
| **Burn-Rate Coloring** | Optional per-provider mode: colors predict whether quota will *last until reset* (quota % vs remaining time %) instead of plain thresholds — green = on pace, yellow = within 10 points behind, red = will run out |
| **Local Token Ledgers** | Claude Code and Codex cost/token tracking parsed from local session logs — per-model trends and time-period analysis, no network needed |
| **Menu Bar** | Multi-account status bar icons with pinning, quota/cost metrics, quick-glance popover with 5-hour rings |
| **Remote Backend** | Optional remote mode: run `QuotaServer` on another machine and read all quotas from there |
| **Credential Vault** | All managed credentials stored in the macOS Keychain |

## Build

Requirements: macOS 14+, Xcode 16+.

```bash
git clone <your-repo-url> charge
cd charge
open AIUsage.xcodeproj
# Select the "Charge" scheme and build (⌘R)
```

Optional — run the backend engine headless for remote mode:

```bash
cd QuotaBackend
swift run QuotaServer --host 0.0.0.0 --port 4318
```

Then in Charge: **Settings → Data & Refresh → Remote**, point it at the server.

## Architecture

- `AIUsage/` — SwiftUI app (views, models, refresh coordinator)
- `QuotaBackend/` — SwiftPM package: provider engines, normalizers, `QuotaServer` executable

Details: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)

## License

[Apache License 2.0](LICENSE)
