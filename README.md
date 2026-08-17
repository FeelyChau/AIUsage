<p align="center">
  <img src="docs/images/app-icon.png" alt="Charge icon" width="128">
</p>

<h1 align="center">Charge</h1>

<h4 align="center">Your AI quota command center</h4>

<p align="center">
  Track quotas, costs, and accounts across 11+ AI coding subscriptions.<br>
  Native macOS menu-bar dashboard with burn-rate predictions.
</p>

<p align="center">
  <a href="README.zh-CN.md">中文说明</a> · <strong>English</strong>
</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-111827?style=flat-square&logo=apple&logoColor=white">
  <img alt="SwiftUI" src="https://img.shields.io/badge/SwiftUI-Native-f97316?style=flat-square&logo=swift&logoColor=white">
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/badge/license-Apache%202.0-0ea5e9?style=flat-square"></a>
</p>

<p align="center">
  <img src="docs/images/dashboard-overview_en.png" alt="Charge dashboard" width="100%">
</p>

---

## Table of Contents

- [Features](#features)
- [Preview](#preview)
- [Install](#install)
- [Acknowledgements](#acknowledgements)
- [Sponsor](#sponsor)
- [Support the Author](#support-the-author)
- [License](#license)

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

## Preview

<table>
  <tr>
    <td width="50%"><img src="docs/images/dashboard-overview_en.png" alt="Dashboard"></td>
    <td width="50%"><img src="docs/images/provider-monitoring_en.png" alt="Provider monitoring"></td>
  </tr>
  <tr>
    <td align="center"><strong>Dashboard</strong></td>
    <td align="center"><strong>Provider & Multi-account Monitoring</strong></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/proxy-stats_en.png" alt="Usage stats"></td>
    <td width="50%" align="center"><img src="docs/images/menu_bar_en.png" alt="Menu bar" width="80%"></td>
  </tr>
  <tr>
    <td align="center"><strong>Usage Stats (Claude & Codex)</strong></td>
    <td align="center"><strong>Menu Bar</strong></td>
  </tr>
</table>

## Install

### Build from source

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

## Acknowledgements

Inspired by [`CodexBar`](https://github.com/steipete/CodexBar) and [`Quotio`](https://github.com/nguyenphutrong/quotio).

## Sponsor

<p align="center">
  <a href="https://sucloud.vip">
    <img src="docs/images/sucloud-logo.png" alt="Sucloud" width="180">
  </a>
</p>

<p align="center">
  <a href="https://sucloud.vip"><strong>Sucloud</strong></a> — AI API aggregation platform with 500+ models.<br>
  Full modality coverage (text, image, video, audio) including Claude, GPT, Gemini and more.<br>
  RMB payment supported, no overseas card required.
</p>

## Support the Author

If Charge helps you, consider buying the author a coffee. Your support helps keep the project maintained and improved.

<p align="center">
  <img src="docs/images/donate-qrcode.jpg" alt="Donation QR code" width="220">
</p>

## License

[Apache License 2.0](LICENSE)
