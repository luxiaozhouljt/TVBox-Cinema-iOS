# TVBox Cinema iOS

一款免费、无广告、暗黑影院沉浸风的 iOS（iOS 16.0+）原生手机影视与直播播放器。采用 **SwiftUI + 原生 UIKit 混合播控架构**，内置 **AVPlayer + VLCKitSPM 双播放内核**，通过 **XcodeGen + Swift Package Manager + GitHub Actions (`macos-latest`)** 全自动单测与打包未签名 `.ipa`。

---

## 核心特性

- **暗黑影院统一视觉**：全局锁定暗黑模式（曜石黑 `#090B10` / 深灰卡片 `#11151F` / 琥珀金 `#E5A93B`），LaunchScreen 同步 `#090B10` 避免冷启动白屏闪烁，图标全部采用苹果原生 SF Symbols。
- **双播放内核与智能恢复**：
  - **AVPlayer（主内核）**：原生 VideoToolbox 硬件解码，低功耗支持 HLS/MP4 多码率、多音轨/字幕、原生画中画（PiP）与 AirPlay 投屏。
  - **VLCKitSPM 3.6.0（副内核，LGPL）**：原生支持 MPEG-DASH（`.mpd`）、FLV/RTMP/RTSP/MKV 等流媒体格式；支持 VideoToolbox 硬解异常自动回退软解重试及手动「切换内核」。
  - 静音拨片开启时自动配置 `AVAudioSession(.playback)` 保持正常出声；精细区分「解析/网络/空地址失败」与「播放/解码内核失败」。
- **双无拉伸画面模式与异形屏适配**：仅提供「正常适配（Aspect Fit）」与「铺满全屏（Aspect Fill）」两种等比无拉伸模式；仅明确竖屏视频保持竖屏全屏，其余自动进入横屏全屏并支持传感器方向；严格避让灵动岛 / 刘海屏 / 底部 Home Indicator。
- **全格式直播源与独立自定义覆盖**：
  - 统一解析 `M3U / M3U8`、`TXT（#genre# + 频道,URL#URL2）` 与 `JSON`，兼容 UTF-8 BOM、引号内含逗号的 `group-title`、`#EXTGRP`、`x-tvg-url / url-tvg` EPG、`#EXTVLCOPT` 及 `url|User-Agent=...&Referer=...` 请求头；同名频道多线路自动合并。
  - 「设置 → 自定义直播源」无论当前订阅是否含 `lives` 均独立生效，清空后自动回退跟随订阅，修改即时落盘并原地刷新。
- **iOS 生态边界清晰**：原生支持标准 TVBox CMS JSON/XML 接口（`type = 0 / 1 / 4`）与公开合规内置演示片源；不强行兼容依赖 Android JVM/DexClassLoader 的 `.jar` 爬虫源（`type = 3`）。
- **高频工程坑点防护**：复合唯一键去重防崩溃、每个分类独立请求取消令牌与序号防串数据、各分类独立滚动位置与翻页去重、搜索多字段匹配防误杀且全路径重置加载态、详情页与全屏抽屉复用 2/3/4 列等宽选集网格并同步线路切换刷新。

---

## 工程结构与上游基座

```text
TVBox-Cinema-iOS/
├── project.yml                         # XcodeGen 工程声明（无手工维护的 .xcodeproj）
├── .github/workflows/build-ios.yml     # 自动化单测 + Release arm64 编译 + 未签名 .ipa + Tag Release
├── Packages/TVBoxCore/                 # 纯 Swift 核心包（模型、解析器、去重、搜索、状态机与单测）
│   ├── Package.swift
│   ├── Sources/TVBoxCore/
│   └── Tests/TVBoxCoreTests/
└── App/                                # iOS 主应用（SwiftUI 界面 + UIKit 混合双内核播控层）
    ├── Info.plist
    ├── Resources/Assets.xcassets/
    ├── App/
    ├── Theme/
    ├── Services/
    ├── Player/
    ├── ViewModels/
    └── Views/
```

### 上游依赖与参考基座

| 组件 | 仓库 / 来源 | 协议 | 用途 |
|---|---|---|---|
| **VLCKitSPM** | `https://github.com/tylerjonesio/vlckit-spm` (`>= 3.6.0`) | LGPL-2.1 | MPEG-DASH / 全格式流媒体与软解回退内核 |
| **Apple AVFoundation / AVKit** | iOS 16.0+ 系统框架 | Apple SDK | 主播放内核、VideoToolbox 硬解、原生 PiP 与 AirPlay |
| **XcodeGen** | `https://github.com/yonaskolb/XcodeGen` | MIT | CI 云端根据 `project.yml` 自动生成 `.xcodeproj` |

---

## GitHub Actions 云端自动打包 `.ipa`

1. 每次推送到 `main` 分支，或在 GitHub 仓库的 **Actions → Build iOS IPA** 点击 **Run workflow**，工作流将自动在 `macos-latest` 执行：
   - 运行 `Packages/TVBoxCore` 全量 `swift test` 单元测试（覆盖 M3U/M3U8/TXT/JSON 直播解析、CMS JSON/XML 解析、重复数据去重、防串数据与错误分类状态机）；
   - 运行 `xcodegen generate` 并解析 SPM 依赖；
   - 以 `CODE_SIGNING_ALLOWED=NO` 构建 `Release` `arm64` `.app`，打包 `Payload/TVBoxCinema.app` 为未签名 `TVBox-Cinema-iOS.ipa` 并生成 `TVBox-Cinema-iOS.ipa.sha256`；
   - 上传 Artifact `TVBox-Cinema-iOS-ipa`。
2. 推送版本 Tag（例如 `git tag v1.0.0 && git push origin v1.0.0`）时，自动创建 GitHub Release 并附带 `.ipa` 与 SHA-256 校验文件。

---

## 侧载安装步骤（无需付费开发者账号）

本应用仅含单一主 Target（无 App Extension），仅占用免费 Apple ID 的 **1 个 App ID**，不含付费受限 Entitlements。

### 方式一：Sideloadly（Windows / macOS 桌面一键安装）
1. 在电脑安装 [Sideloadly](https://sideloadly.io/) 并用数据线连接 iPhone，在手机上点击「信任此电脑」。
2. 打开 Sideloadly，将 `TVBox-Cinema-iOS.ipa` 拖入 IPA 区域，输入免费 Apple ID，点击 **Start** 等待完成签名与安装。
3. 首次打开前，前往 iPhone **设置 → 通用 → VPN 与设备管理**，信任你的 Apple ID 开发者证书；若为 iOS 16+，同时需在 **隐私与安全性 → 开发者模式** 中开启开发者模式。

### 方式二：AltStore / SideStore（支持无线 7 天自动续签）
1. 在 iPhone 上安装好 AltStore 或 SideStore。
2. 将 `TVBox-Cinema-iOS.ipa` 发送至 iPhone「文件」App。
3. 打开 AltStore / SideStore → **My Apps** → 点击左上角 **`+`** 选择 `TVBox-Cinema-iOS.ipa` 完成安装。

### 方式三：TrollStore（支持系统版本永久免续签）
1. 将 `TVBox-Cinema-iOS.ipa` 导入 iPhone「文件」App，选择分享到 **TrollStore** 直接永久安装。

---

## 内置公开片源维护说明

内置片源集中定义于 `Packages/TVBoxCore/Sources/TVBoxCore/Core/BuiltinCatalogProvider.swift`：
- 仅收录公开合法、免鉴权的开源演示电影（Blender Foundation Sintel / Tears of Steel / Big Buck Bunny）、Apple / Shaka / Mux / Akamai 公开多码率 HLS & DASH 测试流及公开国际新闻直播流。
- 清晰度角标严格依据实测清单（`RESOLUTION` / `height`）标注（4K / 1080P / 750P / 720P / 576P），不虚标清晰度。
- 如需增删内置片源，修改 `BuiltinCatalogProvider.swift` 并运行 `swift test` 验证即可。

---

## 开源协议

- 本项目源码采用 [MIT License](LICENSE) 开源。
- 第三方播放内核 `VLCKitSPM`（libVLC）遵循其上游 LGPL-2.1 许可协议。
