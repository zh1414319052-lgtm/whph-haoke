<!-- markdownlint-disable-file MD041 -->

> [!IMPORTANT]
> **努力工作尽情玩效率管家（WHPH · 浩科优化版 `v0.24.4-haoke.4`）**
>
> - **说明 / Notice**：本仓库为基于开源项目 [Work Hard Play Hard (WHPH)](https://github.com/ahmet-cetinkaya/whph)（原作者 Ahmet Çetinkaya，许可证 `GPL-3.0-or-later`）的二次优化修改版对应源码，非上游官方发布。
> - **官方公开下载入口 / Official Download Page**：[浩科工具站 · 努力工作尽情玩效率管家](https://www.haoke.org/software/85c992edba86fc20)
> - **当前正式版 / Current Formal Release**：`v0.24.4-haoke.4`（Android `versionCode 93`，`me.ahmetcetinkaya.whph`，支持 `arm64-v8a` / `armeabi-v7a` / `x86_64`，Android 7.0+ / API 24+）
> - **产物校验 / Artifact Verification**：`100,966,342` bytes · SHA-256 `4d88b051597c2eb06a03861ad8ac2908c2078550ff3d87b2b45d91d8cabffca1` · Android Release 签名证书 SHA-256 `2634cbd6f8e2b791b666fef1cde457f95662387ea292320c69f9a56dfc33dc01`（APK Signature Scheme v2/v3）
>
> **本版主要改进 / Highlights in `v0.24.4-haoke.4`**：
> 1. **温暖手账纸感全量 UI 与同风格图标重塑（Style C · Editorial Warm Paper）**：默认采用温润米白手账纸色（`#F6F2EA` / `#FFFDF8`）与赤陶暖橙（`#C85A32`）、森林松绿（`#2F6F4E`）色彩体系，并配套暖咖啡深色模式、防裁剪自适应桌面图标、单色主题图标、冷启动闪屏、弹窗/选择器、森林松绿成功提示条及 Android 桌面小组件配色；设计预览与离线动效原型见 [`docs/ui_design/`](docs/ui_design/)。
> 2. **中英文与系统首选语言严格联动**：系统首选语言为任意 `zh*` 变体显示简体中文与「努力工作尽情玩效率管家」，其余语言自动回退英文与「WHPH」。
> 3. **10 项效率增强功能与真机实测修复**：包括首页快捷统计洞察、逾期任务横幅与一键批量推迟、仅显示今日提醒习惯、习惯每日多次提醒、番茄专注白噪音环境音、任务批量勾选处理、本地定时自动备份与一键恢复等；并在 OnePlus 真机实测中修复深浅切换下 `const` 设置项标题不刷新、开关滑块色覆写及底栏 Edge-to-Edge 联动问题。
> 4. **内置浩科 v2 Ed25519 签名版本更新通知**：采用纯 Kotlin RFC 8032 Ed25519 离线验签、防回滚检查点与前台静默检查策略，支持「关于 → 检查浩科版更新」，无遥测、无广告、不静默下载安装。
>
> **验证记录 / Verification**：`flutter analyze` 0 告警、Dart 单元测试 9/9 通过、Android Kotlin JUnit 3/3 通过（官方隔离服务端签名固件 Ed25519 验签与防篡改/防回滚测试）、`apksigner` / `aapt2` / 敏感文件泄漏扫描全部通过；已在 OnePlus PKG110（Android 17，120Hz，`1080×2376 @ 480dpi`）完成正式包安装、同签名覆盖升级（`haoke.3 → haoke.4` 数据保留）、全页浅/深模式与弹出层实拍复查、桌面自适应图标核验、手动检查更新实测、`local_design.py audit`（Chrome 88.55%，0 DPI 警告）及 Release 冷启动（474ms）与流畅度采样（149 帧，`Janky frames 2.01%`，P95 `13ms`）验证。
---

![WHPH Feature Graphic](fastlane/metadata/android/en-GB/images/featureGraphic.png)

# `WHPH` [![Buy Me A Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-ffdd00?logo=buy-me-a-coffee&logoColor=black&style=flat)](https://ahmetcetinkaya.me/donate) [![GitHub stars](https://img.shields.io/github/stars/ahmet-cetinkaya/whph?style=flat)](https://github.com/ahmet-cetinkaya/whph/stargazers) [![GitHub license](https://img.shields.io/github/license/ahmet-cetinkaya/whph?style=flat)](https://github.com/ahmet-cetinkaya/whph/blob/main/LICENSE)

WHPH is a comprehensive productivity app offering a unified experience to help you manage tasks, develop new habits, optimize your time, take quick notes, and track application usage to enhance focus and stay motivated.

WHPH can also expose user-authorized actions to local AI agents through its
disabled-by-default [MCP server](docs/MCP.md).

Available for
![Android](https://img.shields.io/badge/Android-3DDC84?logo=android&logoColor=white&style=flat),
![Windows](https://img.shields.io/badge/Windows-0078D6?logo=windows&logoColor=white&style=flat),
![Linux](https://img.shields.io/badge/Linux-FCC624?logo=linux&logoColor=black&style=flat)
platforms.

## ⏬ Installation

### 📱 Android

Install WHPH on Android through these stores or download the APK directly:

[![Google Play](https://img.shields.io/badge/Google%20Play-410099?logo=google-play&logoColor=white&style=flat)](https://play.google.com/store/apps/details?id=me.ahmetcetinkaya.whph)
[![F-Droid](https://img.shields.io/f-droid/v/me.ahmetcetinkaya.whph?logo=f-droid&label=F-Droid&color=1976D2&style=flat)](https://f-droid.org/packages/me.ahmetcetinkaya.whph)
[![GitHub Release](https://img.shields.io/github/v/release/ahmet-cetinkaya/whph?label=APK&logo=github&style=flat)](https://github.com/ahmet-cetinkaya/whph/releases)

### 🪟 Windows

[![GitHub Release](https://img.shields.io/github/v/release/ahmet-cetinkaya/whph?label=Latest%20Release&logo=windows&style=flat)](https://github.com/ahmet-cetinkaya/whph/releases)

### 🐧 Linux

[![GitHub Release](https://img.shields.io/github/v/release/ahmet-cetinkaya/whph?label=Latest%20Release&logo=linux&logoColor=FCC624&style=flat)](https://github.com/ahmet-cetinkaya/whph/releases) [![AUR version](https://img.shields.io/aur/version/whph-bin?label=AUR&logo=arch-linux&style=flat)](https://aur.archlinux.org/packages/whph-bin) [![NixOS](https://img.shields.io/badge/NixOS-5277C3?logo=nixos&logoColor=white&style=flat)](docs/packaging/NIX_PACKAGING.md)

<!-- prettier-ignore -->
> [!TIP]
> Please check the [Linux Dependencies Guide](docs/build/LINUX-DEPENDENCIES.md)
> to ensure you have all required system libraries installed before
> running the application.

## 📱 Screenshots

<div align="center">
  <a href="fastlane/metadata/android/en-GB/images/phoneScreenshots/1.png"><img src="fastlane/metadata/android/en-GB/images/phoneScreenshots/1.png" alt="Today page showing task list, habit summary, and app usage overview" width="220"/></a>
  <a href="fastlane/metadata/android/en-GB/images/phoneScreenshots/2.png"><img src="fastlane/metadata/android/en-GB/images/phoneScreenshots/2.png" alt="Task details page with task information, time tracking, and completion options" width="220"/></a>
  <a href="fastlane/metadata/android/en-GB/images/phoneScreenshots/3.png"><img src="fastlane/metadata/android/en-GB/images/phoneScreenshots/3.png" alt="Habit details page with habit info, daily tracking, and frequency settings" width="220"/></a>
  <a href="fastlane/metadata/android/en-GB/images/phoneScreenshots/4.png"><img src="fastlane/metadata/android/en-GB/images/phoneScreenshots/4.png" alt="Habit details page statistics section showing completion charts and streak analysis" width="220"/></a>
  <a href="fastlane/metadata/android/en-GB/images/phoneScreenshots/5.png"><img src="fastlane/metadata/android/en-GB/images/phoneScreenshots/5.png" alt="Note details page with markdown editor and text formatting options" width="220"/></a>
  <a href="fastlane/metadata/android/en-GB/images/phoneScreenshots/6.png"><img src="fastlane/metadata/android/en-GB/images/phoneScreenshots/6.png" alt="App usage view page displaying application usage time and statistics" width="220"/></a>
  <a href="fastlane/metadata/android/en-GB/images/phoneScreenshots/7.png"><img src="fastlane/metadata/android/en-GB/images/phoneScreenshots/7.png" alt="App usage details page statistics section showing usage charts and time analysis" width="220"/></a>
  <a href="fastlane/metadata/android/en-GB/images/phoneScreenshots/8.png"><img src="fastlane/metadata/android/en-GB/images/phoneScreenshots/8.png" alt="Tags page showing tag list with filtering and management options" width="220"/></a>
</div>

## 🤝 Contributing

See [docs/CONTRIBUTING.md](docs/CONTRIBUTING.md) for comprehensive contribution
guidelines, including environment setup, code style, pull request process, issue
reporting, and testing requirements.
