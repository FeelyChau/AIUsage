<p align="center">
  <img src="docs/images/app-icon.png" alt="Charge 图标" width="128">
</p>

<h1 align="center">Charge</h1>

<h4 align="center">您的 AI 额度指挥中心</h4>

<p align="center">
  一个仪表盘管理 11+ 家 AI 编程订阅的额度、费用与账号。<br>
  macOS 原生菜单栏应用，支持耗尽预警配色。
</p>

<p align="center">
  <strong>中文说明</strong> · <a href="README.md">English</a>
</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-111827?style=flat-square&logo=apple&logoColor=white">
  <img alt="SwiftUI" src="https://img.shields.io/badge/SwiftUI-Native-f97316?style=flat-square&logo=swift&logoColor=white">
  <a href="LICENSE"><img alt="许可证" src="https://img.shields.io/badge/license-Apache%202.0-0ea5e9?style=flat-square"></a>
</p>

<p align="center">
  <img src="docs/images/dashboard-overview.png" alt="Charge 仪表盘" width="100%">
</p>

---

## 目录

- [功能特性](#功能特性)
- [预览](#预览)
- [安装](#安装)
- [致谢](#致谢)
- [赞助](#赞助)
- [支持作者](#支持作者)
- [许可证](#许可证)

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

## 预览

<table>
  <tr>
    <td width="50%"><img src="docs/images/dashboard-overview.png" alt="仪表盘"></td>
    <td width="50%"><img src="docs/images/provider-monitoring.png" alt="服务商监控"></td>
  </tr>
  <tr>
    <td align="center"><strong>仪表盘</strong></td>
    <td align="center"><strong>服务商与多账号监控</strong></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/proxy-stats.png" alt="用量统计"></td>
    <td width="50%" align="center"><img src="docs/images/menu_bar.png" alt="菜单栏" width="80%"></td>
  </tr>
  <tr>
    <td align="center"><strong>用量统计（Claude 与 Codex）</strong></td>
    <td align="center"><strong>菜单栏</strong></td>
  </tr>
</table>

## 安装

### 从源码构建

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

## 致谢

灵感来自 [`CodexBar`](https://github.com/steipete/CodexBar) 与 [`Quotio`](https://github.com/nguyenphutrong/quotio)。

## 赞助

<p align="center">
  <a href="https://sucloud.vip">
    <img src="docs/images/sucloud-logo.png" alt="Sucloud" width="180">
  </a>
</p>

<p align="center">
  <a href="https://sucloud.vip"><strong>Sucloud</strong></a> —— 500+ 模型的 AI API 聚合平台。<br>
  覆盖文本、图像、视频、音频全模态，包含 Claude、GPT、Gemini 等。<br>
  支持人民币付款，无需境外卡。
</p>

## 支持作者

如果 Charge 对你有帮助，可以考虑请作者喝杯咖啡，支持项目持续维护和改进。

<p align="center">
  <img src="docs/images/donate-qrcode.jpg" alt="赞助二维码" width="220">
</p>

## 许可证

[Apache License 2.0](LICENSE)
