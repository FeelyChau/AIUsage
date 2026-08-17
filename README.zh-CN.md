<p align="center">
  <img src="docs/images/app-icon.png" alt="Charge 图标" width="128">
</p>

<h1 align="center">Charge</h1>

<h4 align="center">您的 AI 额度指挥中心</h4>

<p align="center">
  个人自用的 macOS 菜单栏仪表盘，管理 11+ 家 AI 编程订阅的额度、
  费用与账号，支持耗尽预警配色。
</p>

<p align="center">
  <strong>中文说明</strong> · <a href="README.md">English</a>
</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-111827?style=flat-square&logo=apple&logoColor=white">
  <img alt="SwiftUI" src="https://img.shields.io/badge/SwiftUI-Native-f97316?style=flat-square&logo=swift&logoColor=white">
  <a href="LICENSE"><img alt="许可证" src="https://img.shields.io/badge/license-Apache%202.0-0ea5e9?style=flat-square"></a>
</p>

---

## 功能特性

| 功能 | 说明 |
| --- | --- |
| **11 家配额服务商** | Codex、Copilot、Cursor、Antigravity、Kiro、Warp、Gemini CLI、Kimi Code、MiniMax Token Plan、GLM、Droid —— 一个仪表盘全掌握 |
| **多账号管理** | 每个服务商可挂多个账号，独立刷新，一键切换当前 CLI 账号 |
| **耗尽预警配色** | 按服务商开启：颜色按「剩余额度 vs 剩余时间」预测额度*能否撑到重置*，而非单纯剩余档位 —— 绿色＝消耗不快于时间；黄色＝额度落后时间 10 个百分点内；红色＝按当前节奏会用尽 |
| **本地 Token 账本** | 解析 Claude Code 与 Codex 本地会话日志统计费用/Token —— 按模型趋势、分时段分析，无需联网 |
| **菜单栏** | 多账号状态栏图标（可固定）、额度/费用指标、弹出面板带 5 小时环形指示 |
| **远程后端** | 可选远程模式：在另一台机器运行 `QuotaServer`，本机读取全部额度数据 |
| **钥匙串保险库** | 所有托管凭据存入 macOS 钥匙串 |

## 构建

环境要求：macOS 14+、Xcode 16+。

```bash
git clone <你的仓库地址> charge
cd charge
open AIUsage.xcodeproj
# 选择 "Charge" scheme，构建运行（⌘R）
```

可选 —— 无头运行后端引擎用于远程模式：

```bash
cd QuotaBackend
swift run QuotaServer --host 0.0.0.0 --port 4318
```

然后在 Charge 中：**设置 → 数据与刷新 → 远程**，填入服务器地址。

## 架构

- `AIUsage/` —— SwiftUI 应用（视图、模型、刷新协调器）
- `QuotaBackend/` —— SwiftPM 包：服务商引擎、归一化器、`QuotaServer` 可执行程序

详见：[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)

## 许可证

[Apache License 2.0](LICENSE)
