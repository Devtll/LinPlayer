# LinPlayer

原生 iOS / macOS 视频播放器,支持 Emby / Jellyfin 流媒体与本地视频。SwiftUI 单一代码库,基于 [KSPlayer](https://github.com/kingslay/KSPlayer)(FFmpeg 内核)构建,交互对标 SenPlayer。

> iOS 17.0+ · macOS 14.0+(仅 Apple Silicon)· Swift 5 语言模式(Swift 6.x 工具链)

## 功能特性

### 流媒体(Emby / Jellyfin)
- **多服务器管理**:添加 / 编辑 / 删除多个 Emby、Jellyfin 服务器,快速切换;支持 HTTP、自签名 HTTPS 证书
- **聚合首页**:跨服务器汇总「继续观看」「收藏」「最近添加」,按最后播放时间统一排序
- **跨设备进度同步**:完整实现 Emby 播放会话上报(Start / Progress / Stopped,含 `MediaSourceId` / `PlaySessionId`),本机与其它客户端的播放记录实时互通
- **媒体库浏览**:每个库横向陈列 + 「查看全部」网格分页;全库搜索(防抖)
- **详情页**:背景大图、评分 / 分级 / 时长 / 更新日期、版本选择(多版本分辨率·码率·大小)、季 / 分集浏览(缩略图角标显示分辨率·大小)、演职人员、相似作品推荐
- **收藏**:详情页一键收藏(与服务器 `FavoriteItems` 同步),收藏总览页按「电影 / 电视剧」分类
- **继续观看**:精确续播位置;分集自动定位到正在看的那一集;本地乐观缓存兜底(杀进程后依旧显示,服务器数据追上后自动让位)

### 播放器
- **格式支持**:KSPlayer / FFmpeg 内核,MKV、多音轨、内嵌字幕(SRT / ASS / PGS)等 AVFoundation 不支持的场景
- **杜比视界**:Profile 5 / 8 通过 VideoToolbox 原生杜比管线硬解,色彩正确(本仓库对 KSPlayer 打了专门补丁,见下文 Vendor 说明);纯 P5 也可由服务器转码兜底
- **字幕**:自动优先选择中文字幕(简体 > 繁体,排除 forced / SDH);文本字幕白字描边渲染,PGS 图形字幕按官方规则等比摆放;菜单勾选回显
- **播放体验**:倍速(0.5x–3x)、长按 2x 快进、双击暂停、拖动 / 点击进度条(含缓冲段显示)、左右滑动快进退、上下滑动调节亮度 / 音量(iOS)、剧集自动连播、上一集 / 下一集 / 选集面板
- **网络缓存**:HTTP 直连流经 FFmpeg `cache:` 协议落盘,seek 命中已缓存区间秒回;向前预读上限 macOS 3 分钟 / iOS 2 分钟
- **平台适配**:macOS 独立播放窗口(Esc 智能还原 / 关闭、空格与方向键快捷键);iOS 自动横屏、退出播放恢复竖屏、画中画、状态栏(时间 / 网速 / 电量);播放中防息屏

### 本地播放
- 打开本地视频文件,自动记录播放进度与缩略图,最近播放列表

## 架构

SPM 模块化 + xcodegen 生成工程(`project.yml` 是唯一真源,`*.xcodeproj` 不入库):

| 模块 | 职责 |
|---|---|
| `CoreModels` | 共享领域模型(MediaItem / PlayableItem / StreamInfo …),无外部依赖 |
| `PlaybackKit` | `PlaybackEngine` 协议 + AVFoundation 引擎 + KSPlayer 封装 + 引擎选择 |
| `ServerKit` | `MediaServer` 协议 + Emby / Jellyfin 实现(共享基类)+ Plex 占位 |
| `FileAccessKit` | 本地 / SMB / WebDAV 文件来源(SMB / WebDAV 规划中) |
| `MediaLibrary` | 本地视频扫描 |
| `PersistenceKit` | SwiftData:服务器配置 / 续播进度 |
| `PlayerUI` | SwiftUI 播放页 + 控制层(进度 / 倍速 / 字幕 / 音轨 / 选集)+ 字幕渲染 |
| `App/Shared` | 应用层:聚合首页、资源库、详情页、收藏页、设置、服务器管理 |

### Vendor/KSPlayer 说明

`Vendor/KSPlayer` 是 KSPlayer **2.3.4 的本地维护版**(GPL-3.0),包含上游没有的修复,不要替换回远程包:

- **杜比视界 P5 色彩修复**(三处):检测 DOVI 配置(codecpar + stream side data 双路径,兼容 FFmpeg 6.x)→ 以 `DolbyVisionHEVC` codecType + `dvcC` 重建解码描述 → 杜比轨强制走 VideoToolbox 会话(绕开不做 DV 转换的 FFmpeg hwaccel 路径)
- 播放诊断日志(`[LinPlayer]` 前缀)

## 构建

```sh
# 依赖工具(首次)
brew install xcodegen
xcodebuild -downloadComponent MetalToolchain   # KSPlayer 含 .metal shader,Xcode 26 需要

git clone https://github.com/Devtll/LinPlayer.git && cd LinPlayer
xcodegen generate                              # 由 project.yml 生成 LinPlayer.xcodeproj
# 首次构建会自动下载 FFmpegKit 二进制依赖(约 2–3 GB,仅一次)

# iOS 模拟器
xcodebuild build -scheme App-iOS \
  -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO

# macOS (Apple Silicon)
xcodebuild build -scheme App-macOS \
  -destination 'platform=macOS,arch=arm64' CODE_SIGNING_ALLOWED=NO

# 库模块与单元测试
swift build && swift test
```

### 打包 macOS dmg

```sh
./Scripts/build_dmg.sh            # Release 构建 → dist/LinPlayer.dmg
./Scripts/build_dmg.sh --open     # 打包后自动打开
./Scripts/build_dmg.sh --clean    # 打包后清理构建缓存(省磁盘)
```

默认 ad-hoc 签名:本机可直接运行;分发给他人需右键 → 打开(或接入 Developer ID 签名 + 公证)。

> 两个 App target 的 postBuildScript `Scripts/fix_ffmpegkit_bundleids.sh` 会自动修正 FFmpegKit 二进制框架的打包问题(下划线 bundle id、macOS 扁平框架结构),无需手动干预。

## 已知限制

- 杜比视界 **Profile 7**(双层蓝光原盘)VideoToolbox 不支持,建议服务器转码
- Plex 仅有协议占位,未实现
- 外挂字幕加载、SMB / WebDAV 直连在路线图中

## 许可

本仓库包含 [KSPlayer](https://github.com/kingslay/KSPlayer)(**GPL-3.0**)的修改版(`Vendor/KSPlayer`),整体分发需遵循 GPL-3.0 条款。FFmpegKit 所含 FFmpeg 等组件为 LGPL/GPL,商业化 / 上架前请自行评估合规性。

## 致谢

- [KSPlayer](https://github.com/kingslay/KSPlayer) / [FFmpegKit](https://github.com/kingslay/FFmpegKit) — 播放内核
- SenPlayer — 交互设计参考
