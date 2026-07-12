# LinPlayer 设计文档

iOS + macOS 视频播放器。支持本地视频、SMB/WebDAV 网络共享，以及 Emby / Jellyfin / Plex 流媒体。
对标 SenPlayer，强调播放流畅、倍速、字幕/音轨、续播等核心体验。

---

## 1. 平台与约束

| 项 | 决策 |
|---|---|
| 目标平台 | iOS 17.0+ / iPadOS 17.0+ / macOS 14.0+ (Sonoma) |
| macOS 架构 | **仅 Apple Silicon (arm64)**，放弃 Intel x86_64 |
| 语言 | Swift 5 语言模式（工具链 Swift 6.x） |
| UI | SwiftUI 单一代码库；仅渲染层 / 平台特性用 `UIViewRepresentable` / `NSViewRepresentable` 桥接 |
| macOS 形态 | 原生 macOS app（非 Catalyst） |
| 现代 API 基线 | SwiftData、Observation `@Observable`、`NavigationSplitView` |

---

## 2. 播放内核：基于 KSPlayer

经分析，SenPlayer 建在 [`kingslay/KSPlayer`](https://github.com/kingslay/KSPlayer) 之上（作者同为 kingslay）。
KSPlayer 是成熟的 SwiftUI 播放器框架，已内置：

- AVPlayer + FFmpeg/mpv 双引擎自动切换
- Metal 渲染、VideoToolbox 硬解、HDR
- libass 字幕（内嵌 / 外挂 ASS/SSA）、音轨切换
- 倍速变调、AirPlay、PiP、后台播放
- iOS / macOS / tvOS / visionOS，SPM 安装

**决策：封装 KSPlayer 作为播放内核**，不再自己编译 libmpv（消灭了原本最大的构建风险）。
但仍用自有的 `PlaybackEngine` 协议把它包一层，保证内核可替换。

### 许可注意 ⚠️
FFmpeg / mpv / VLC / libsmb2 等为 **LGPL**。闭源分发 / 上架要求动态链接 + 用户可替换该库重新链接。
KSPlayer 框架本身 MIT、libass ISC。商业化前需确认链接方式合规。

---

## 3. 模块结构 (Swift Package Manager)

```
LinPlayer/
├── Package.swift                 # 本仓库的库模块（被 App target 依赖）
├── Sources/
│   ├── CoreModels/               # 共享领域模型，无外部依赖
│   ├── PlaybackKit/              # PlaybackEngine 协议 + AVFoundation 引擎 + KSPlayer 封装
│   ├── ServerKit/                # MediaServer 协议 + Jellyfin/Emby/Plex
│   ├── FileAccessKit/            # 本地文件 + SMB + WebDAV
│   ├── MediaLibrary/             # 本地扫描 + 元数据
│   ├── PersistenceKit/           # SwiftData：服务器配置 / 续播 / 收藏
│   └── PlayerUI/                 # SwiftUI 播放页 + 控制层 overlay
└── App/                          # （后续）Xcode App target: App-iOS / App-macOS
```

依赖方向（单向，无环）：

```
CoreModels  ←  PlaybackKit
            ←  ServerKit
            ←  FileAccessKit  ←  MediaLibrary
            ←  PersistenceKit
PlaybackKit ←  PlayerUI
CoreModels  ←  PlayerUI
```

### 外部依赖落位

| 模块 | 依赖 | 引入方式 |
|---|---|---|
| PlaybackKit | KSPlayer | SPM，代码用 `#if canImport(KSPlayer)` 守卫，加依赖即激活 |
| FileAccessKit | AMSMB2 (+ libsmb2) | SPM，`#if canImport(AMSMB2)` 守卫 |
| PlayerUI | SDWebImageSwiftUI（海报/缩略图） | SPM，`#if canImport(SDWebImageSwiftUI)` 守卫 |
| ServerKit | 无（原生 `URLSession` + `Codable`） | — |

> 砍掉的：ijkPlayer/VLC（KSPlayer 已覆盖）、Kanna/Erik（用官方 API 不需刮削）、
> Alamofire/SwiftyJSON（原生足够）、GCDWebServer（暂不需要）。保持依赖最小。

---

## 4. 核心抽象

### 4.1 PlaybackEngine（PlaybackKit）
统一播放接口，上层 UI 不感知底层是 KSPlayer 还是 AVPlayer。

```swift
protocol PlaybackEngine: AnyObject {
    var statePublisher: AnyPublisher<PlaybackState, Never> { get }
    var timePublisher: AnyPublisher<TimeInterval, Never> { get }
    var duration: TimeInterval { get }
    var availableAudioTracks: [MediaTrack] { get }
    var availableSubtitles: [MediaTrack] { get }
    var renderView: PlatformView { get }

    func load(_ item: PlayableItem)
    func play(); func pause(); func stop()
    func seek(to time: TimeInterval)
    func setRate(_ rate: Float)                 // 倍速 0.5–3.0，保持音调
    func selectAudioTrack(_ id: TrackID)
    func selectSubtitle(_ id: TrackID?)
    func loadExternalSubtitle(_ url: URL)
}
```

`PlaybackEngineSelector` 根据 `PlayableItem` 的容器/编码决定用哪个引擎；
KSPlayer 可用时优先 KSPlayer，否则 AVFoundation。

### 4.2 MediaServer（ServerKit）
三家流媒体差异收敛到三点：**认证 / 列表映射 / 播放地址协商**。

```swift
protocol MediaServer {
    func authenticate(_ credentials: ServerCredentials) async throws -> ServerSession
    func libraries() async throws -> [Library]
    func items(in library: Library, page: Int) async throws -> [MediaItem]
    func detail(_ id: MediaID) async throws -> MediaDetail
    func streamInfo(for id: MediaID, options: StreamOptions) async throws -> StreamInfo
    func reportProgress(_ id: MediaID, position: TimeInterval, state: PlaybackState) async throws
    func markWatched(_ id: MediaID) async throws
}
```

- `JellyfinServer` / `EmbyServer` 继承 `EmbyLikeServer`（同源，共享 ~80% 代码）。
- `PlexServer` 独立实现同一协议（plex.tv 发现 + X-Plex-Token + 不同端点）。
- 播放协商统一产出 `StreamInfo`：优先 **Direct Play**，引擎放不了再回退服务器 **转码 (HLS)**。
- 进度回传：播放中定时（~10s）+ 暂停/退出时，实现跨设备续播。

### 4.3 FileSource（FileAccessKit）
本地与网络文件统一访问。

```swift
protocol FileSource {
    func listing(at path: String) async throws -> [FileEntry]
    func playableURL(for entry: FileEntry) async throws -> PlayableItem
}
// LocalFileSource / WebDAVFileSource(URLSession) / SMBFileSource(AMSMB2)
```

---

## 5. 持久化 (PersistenceKit, SwiftData)

- `ServerConfig` — 服务器类型/地址/凭据引用（凭据存 Keychain）
- `PlaybackProgress` — itemID → position / duration / 更新时间，用于续播
- `FavoriteItem` — 收藏

---

## 6. 播放体验清单（对标 SenPlayer，重点投入）

- 倍速 0.5–3.0x，长按右侧临时 2x（松手恢复），变速不变调
- 手势：左右滑快进退、左侧调亮度、右侧调音量、双击播放/暂停、双指缩放适配
- 字幕：内嵌 + 外挂，字号/位置/延迟可调，ASS 特效（libass）
- 音轨切换、PiP、AirPlay、后台播放、锁屏/控制中心 (`MPNowPlayingInfoCenter`)
- 续播自动跳转、seek 缩略图预览
- macOS 专属：键盘快捷键（空格 / ←→ / J K L）、菜单栏、多窗口、拖拽打开

---

## 7. 推进路线

| 步骤 | 内容 |
|---|---|
| 1 | SPM 骨架 + 核心协议（本次） |
| 2 | PlaybackKit 接入 KSPlayer → 本地 MKV 播放 / seek / 倍速 / 字幕 / 音轨 |
| 3 | 完整播放页 + 控制层（手势 / 倍速 / 续播） |
| 4 | FileAccessKit：SMB / WebDAV 直连 NAS |
| 5 | Jellyfin（登录 → 浏览 → 播放 → 进度同步） |
| 6 | Emby（复用 EmbyLikeServer） |
| 7 | Plex |
| 8 | 打磨：PiP / AirPlay / 后台 / 缩略图预览 / 跨设备续播 |

---

## 8. 接入外部依赖（下一步操作指引）

在 `Package.swift` 取消注释对应 `.package(...)` 与 target 依赖后，
`#if canImport(...)` 守卫的代码会自动激活：

```swift
// KSPlayer:   .package(url: "https://github.com/kingslay/KSPlayer.git", branch: "main")
// AMSMB2:     .package(url: "https://github.com/amosavian/AMSMB2.git", from: "3.0.0")
// SDWebImage: .package(url: "https://github.com/SDWebImage/SDWebImageSwiftUI.git", from: "3.0.0")
```
