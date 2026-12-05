# BP PLAYER — iOS 移植版

把 [mosenwoek/bp-player](https://github.com/mosenwoek/bp-player)（Android，纯 Java）和
[mosenwoek/bp-motion-kit](https://github.com/mosenwoek/bp-motion-kit)（三个动效组件）
移植成原生 iOS 应用：**SwiftUI + AVPlayer**，无第三方依赖。

> Java/Android 代码不能"编译成 iOS"。`.so` 是 ARM64 Android 的 ELF，
> iOS 需要 Mach-O，且 ExoPlayer 在 iOS 上不存在。所以这是**功能重写 + 动效数学 1:1 移植**，
> 不是编译器转换。

---

## 构建已验证 ✅

不是"应该能编"，是真的编过了：

```
run 47531209411 · success · 2m7s
build-sim.log    ** BUILD SUCCEEDED **   0 error   1 warning
build-device.log ** BUILD SUCCEEDED **   0 error   1 warning

产物：BPPlayer-unsigned.ipa  11.2 MB
     Payload/BPPlayer.app/BPPlayer
     Mach-O 64-bit arm64 executable, flags:<NOUNDEFS|DYLDLINK|TWOLEVEL|PIE>

Info.plist
     CFBundleIdentifier   com.mosenwoek.bpplayer
     MinimumOSVersion     17.0
     UIDeviceFamily       1, 2   (iPhone + iPad)
     UIBackgroundModes    audio
```

> 唯一剩下的 1 条 warning 是 Xcode 自己的
> `appintentsmetadataprocessor` 提示，和不使用 AppIntents 的项目无关。

在线构建：https://github.com/mosenwoek/bp-player-ios/actions

## 先说结论

Android 版的 139 个类里，功能模块已全部按 iOS 原生方式重写。

| Android 模块 | iOS 实现 | 状态 |
|---|---|---|
| 多服务器 / 多线路 | `ServerStore` + 故障自动切换 | ✅ |
| 秘密基地（密码保护） | `Vault`，PBKDF2-SHA256 12 万轮 | ✅ |
| 剪贴板识别服务器 | `ServerClip`，支持 emby:// 与多行粘贴 | ✅ |
| dandanplay 弹幕 | `DanmakuAPI` 全协议 + 严格校验 | ✅ |
| 弹幕渲染 | `DanmakuRenderer` 三模式轨道调度 | ✅ |
| 弹幕源管理 | `DanmakuSources` 多源 + 探测 | ✅ |
| 本机加密备份 | `BackupCrypto` AES-256-GCM + PBKDF2 | ✅ |
| Hills/Capy/Yamby 互导 | `Backup.swift` 三格式解析 | ✅ |
| WebDAV 备份 | `WebDav` PROPFIND/MKCOL/PUT | ✅ |
| Trakt 同步 | `TraktSync` device code + scrobble | ✅ |
| 离线下载 | `DownloadEngine` 4 段 Range 并发 | ✅ |
| 双播放内核 | AVPlayer + libmpv(MPVKit) | ✅ 已验证编译 |
| 聚合搜索 | `ServerStore.aggregateSearch` 并行 | ✅ |
| 剧集/季切换、多版本预选 | `DetailView` | ✅ |
| 手势（进度/亮度/音量/倍速） | `PlayerView` 三分区 | ✅ |
| 液态玻璃 / 四套主题 | `Theme.swift` | ✅ |
| 三动效 | `MotionKit.swift` 数学 1:1 | ✅ |

| 未迁移 | 原因 |
|---|---|
| ExoPlayer 引擎 | iOS 上不存在，用系统 AVPlayer 替代 |
| Android 通知栏控制 | iOS 用 `MPNowPlayingInfoCenter`（待接） |
| 弹幕 ASS 渲染 | libmpv 内核支持，AVPlayer 需自绘层 |
| zip 格式备份 | iOS 无 `unzip` 可执行文件，提示先解压 |

---

## 照搬 APK 的内容

从 `BP PLAYER.apk`（31.7 MB）逐项搬过来的部分：

| APK 里的东西 | 怎么搬的 | 现在在哪 |
|---|---|---|
| `assets/liquid/material.agsl`（194 行 AGSL） | **逐行翻译成 Metal** | `Theme/LiquidGlass.metal` |
| `assets/liquid/hw_material.agsl`（83 行） | 同上（参考实现） | 同上 |
| `assets/opencc/*.txt.gz`（4 个词典） | 原样搬 + zlib 解压 + 最长匹配算法 | `Resources/AndroidAssets/opencc/` |
| `assets/server-icons-local/*.gif`（16 个动画） | 原样搬 + ImageIO 解帧播放 | `Resources/AndroidAssets/server-icons-local/` |
| `assets/shin-running.gif` | 原样搬 | `Resources/AndroidAssets/` |
| `assets/cacert.pem` | 原样搬 | `Resources/AndroidAssets/` |
| `assets/capy_prefs.json` | 原样搬（Capy 备份格式样本） | `Resources/AndroidAssets/` |
| `assets/licenses/lucide.txt` | 原样搬 | `Resources/AndroidAssets/licenses/` |
| `Theme.java` 四套主题色值 | 逐值照抄（含 ARGB） | `Theme/Theme.swift` |
| `LucideNavGlyph.java` 图标路径 | `moveTo/lineTo/cubicTo` 逐条翻译 | `Theme/LucideIcons.swift` |
| `Glass.java / GlassHw.java / LiquidGpu.java` 参数 | 逐项映射 | `Theme/Glass.swift` |

### 体积对照

```
APK  31.7 MB，其中 lib/*.so 就占 37.7 MB（解压后）：
     libavcodec 12.4  libmpv 8.3  libffmpegJNI 6.8
     libavfilter 4.3  libavformat 3.4  其余 3.4
     → ffmpeg + libmpv 静态二进制，和代码量无关

iOS  ipa 11.2 MB：
     AndroidAssets 10.2 MB（词典 + GIF）
     default.metallib 15.6 KB（液态玻璃 shader 编译产物）
     BPPlayer 可执行文件 ~5.5 MB
```

iOS 上没有把 ffmpeg/libmpv 编进去（那需要单独拉 300 MB 的 MPVKit xcframework，
用 CI 的 `enable_mpv` 开关可启用）。

### shader 移植说明

AGSL → MSL 的关键映射：

```
AGSL  uniform shader backdrop; backdrop.eval(p)
MSL   SwiftUI::Layer layer;    layer.sample(uv)      // uv 归一化

AGSL  half4 main(float2 p)                          // p 是像素
MSL   half4 liquidGlass(float2 p, SwiftUI::Layer layer, constant GlassUniforms &u)
```

算法本体（圆角 SDF、轮廓法线、rim 剖面、菲涅尔、24 抽样磨砂、色散）逐行保留。

## 构建验证 ✅

```
run 47540915334 · success · 2m23s
build-sim.log    ** BUILD SUCCEEDED **   0 error   0 warning
build-device.log ** BUILD SUCCEEDED **   0 error   0 warning

BPPlayer-unsigned.ipa   1.5 MB
Payload/BPPlayer.app/BPPlayer
Mach-O 64-bit arm64 executable, flags:<NOUNDEFS|DYLDLINK|TWOLEVEL|PIE>
```

代码规模：**31 个 Swift 文件 + 1 个 Metal shader**。

libmpv 内核也验证过了：

```
run 47542651171 · success · 4m25s（拉 MPVKit 约 300MB）
build-sim.log    ** BUILD SUCCEEDED **
build-device.log ** BUILD SUCCEEDED **   0 error
import Libmpv 通过传递依赖解析成功，mpv_* 符号可调用
```

在线构建：https://github.com/mosenwoek/bp-player-ios/actions

## 一、要出包，你必须有一台 Mac

iOS 只能在 macOS + Xcode 上编译。当前这台机器是 Linux，**没法产出 .ipa**。

三条路，按推荐顺序：

### 方式 A：GitHub Actions（推荐，不需要 Mac）

**详细步骤见 [`CI-GUIDE.md`](CI-GUIDE.md)。** 一句话版本：

```bash
cd BPPlayer-iOS
./scripts/push.sh git@github.com:你的用户名/bp-player-ios.git
```

推上去自动编译，Actions 页面 Artifacts 里下载 `BPPlayer-unsigned-ipa`。

仓库里已经带了 `.github/workflows/build-ipa.yml`。

1. 把 `BPPlayer-iOS/` 推到你的 GitHub 仓库
2. push 后自动编译，产物在 Actions 页面的 Artifacts 里：
   - `BPPlayer-unsigned-ipa` —— 未签名 ipa，可以直接审代码、做静态检查
3. 要能装到手机上，需要签名。在仓库 Settings → Secrets 里加：

| Secret | 内容 |
|---|---|
| `BUILD_CERTIFICATE_BASE64` | 开发者证书 `.p12` 的 base64 |
| `P12_PASSWORD` | `.p12` 密码 |
| `BUILD_PROVISION_PROFILE_BASE64` | `.mobileprovision` 的 base64 |
| `KEYCHAIN_PASSWORD` | 随便设的临时 keychain 密码 |
| `TEAM_ID` | 你的 Apple 开发者 Team ID |

然后在 Actions 里手动触发 `Build iOS IPA`，选 `export_method`（`ad-hoc` 打给指定设备，
`app-store` 上架），产物在 `BPPlayer-signed-ipa`。

> 没有开发者账号（$99/年）就只能出未签名包。
> 未签名 ipa 无法安装到未越狱设备——这是 Apple 的限制，绕不过去。

### 方式 B：自己的 Mac

```bash
cd BPPlayer-iOS
python3 scripts/gen_xcodeproj.py     # 生成 .xcodeproj
python3 scripts/gen_assets.py        # 生成图标

# 只验证能编译（模拟器）
./scripts/build.sh

# 真机未签名 .app
./scripts/build.sh device

# 出 ipa（需要 TEAM_ID）
TEAM_ID=ABCD1234 ./scripts/build.sh archive
```

或者直接 `open BPPlayer.xcodeproj`，在 Xcode 里选 Team 后 Run。

### 方式 C：不签名，自签安装

用 [AltStore](https://altstore.io/) / Sideloadly 把 ipa 侧载到手机，
需要每 7 天重签一次（免费 Apple ID）。这条也能用未签名 ipa 直接喂。

---

## 二、工程结构

```
BPPlayer-iOS/
├── BPPlayer/
│   ├── App/
│   │   └── BPPlayerApp.swift       应用入口、根路由、启动页
│   ├── Models/
│   │   └── Models.swift            Emby 数据模型（全 optional，容错）
│   ├── Net/
│   │   └── EmbyClient.swift        REST 客户端，async/await
│   ├── Store/
│   │   ├── AppStore.swift          全局状态 + 播放地址决策
│   │   └── PlaybackEngine.swift    AVPlayer 封装
│   ├── Motion/
│   │   └── MotionKit.swift         三个动效的 SwiftUI 移植 ★
│   ├── Theme/
│   │   └── Theme.swift             液态玻璃材质、四套主题
│   ├── Views/
│   │   ├── ServerListView.swift    登录 / 服务器管理
│   │   ├── HomeView.swift          首页：轮播 + 货架 + 堆叠 + 媒体库
│   │   ├── LibraryView.swift       媒体库网格 + 搜索
│   │   ├── DetailView.swift        详情 + 剧集 + 多版本
│   │   ├── PlayerView.swift        播放器 + 手势
│   │   └── SettingsView.swift      设置 + 轨道面板
│   └── Resources/
│       ├── Info.plist
│       ├── BPPlayer.entitlements
│       └── Assets.xcassets/        AppIcon（脚本生成）
├── scripts/
│   ├── gen_xcodeproj.py            生成 pbxproj（不用手写 UUID）
│   ├── gen_assets.py               生成 AppIcon / AccentColor
│   ├── build.sh                    macOS 构建脚本
│   ├── verify_motion.py            动效公式校验 + 渲染对照图
│   ├── check_balance.py            Swift 括号/字符串平衡检查
│   └── check_pbxproj.py            pbxproj 语法与引用完整性校验
└── .github/workflows/build-ipa.yml CI 出包
```

---

## 三、动效移植对照

三个组件的每一个数字都来自 Java 原版，不是"看着差不多调的"。

### `ResumeRail3D` / `ResumeMotion.java`

```java
static Pose pose(float distance, boolean enabled) {
    float d = Math.max(-1, Math.min(1, distance)), amount = Math.abs(d);
    float eased = amount*amount*(3-2*amount);
    return new Pose(1-.24f*eased, -Math.signum(d)*64f*eased, 1-.16f*amount);
}
```

```swift
public static func pose(distance: CGFloat, enabled: Bool = true) -> ResumePose {
    guard enabled else { return ResumePose(scale: 1, angle: 0, alpha: 1) }
    let d = min(1, max(-1, distance))
    let amount = abs(d)
    let eased = amount * amount * (3 - 2 * amount)
    return ResumePose(scale: 1 - 0.24 * eased,
                      angle: -sign(d) * 64 * eased,
                      alpha: 1 - 0.16 * amount)
}
```

步距同样取 `cardWidth * 0.68`，吸附动画同样是 280ms + DecelerateInterpolator(1.4) 的近似曲线。

| distance | scale | angle | alpha |
|---|---|---|---|
| 0 | 1.0000 | 0° | 1.0000 |
| 0.5 | 0.8800 | -32° | 0.9200 |
| 1.0 | 0.7600 | ±64° | 0.8400 |

### `LibraryDeck` / `CardDeckGeometry.java`

```java
static Pose pose(float slot, float width, float step, float lift, float turn) {
    if (slot < 0f) {
        float outgoing = Math.min(1.3f, -slot);
        return new Pose(-outgoing*(width+step), -lift*.45f*outgoing,
                1f-outgoing*.035f, -turn*outgoing, Math.max(0f,1f-outgoing*.35f), 4f+outgoing);
    }
    float depth = Math.min(4f, slot), scale = Math.max(.78f, 1f-depth*.055f);
    return new Pose(step*depth+width*(1f-scale), lift*depth, scale, turn*.18f*depth,
            Math.max(0f,1f-Math.max(0f,slot-2f)*.36f), 4f-depth);
}
```

Swift 版逐项对应，包括 `slot < 0` 时"卡片正被抽出屏幕"的分支和 `scale` 的 0.78 下限。

### `LumenSwitch` / `LumenSwitch.java`

原版是在 `Canvas` 上画 21×21 的圆点矩阵：月亮（`hypot(x+1, y-0.5) < 7.6` 挖掉
`hypot(x-2.6, y+2.6) > 6.5`）渐变到太阳（`r < 4.3` 的圆盘 + 四道射线
`|sin(4θ)| < 0.22`），并且带哈希抖动 `sin(x*23.31 + y*39.13)*91`。

SwiftUI 版用 `Canvas` + `GraphicsContext` 复刻同一套坐标和判定，
开关盖子行程 `CW*1.21`、圆点缩放 `CW*0.54/200` 都保留原值。

跑 `python3 scripts/verify_motion.py` 可以复算并生成三张对照图到 `motion-preview/`。

---

## 四、播放器：AVPlayer 与 libmpv 的取舍

Android 版有 ExoPlayer 和 libmpv 两个内核，播放中可以切。

iOS 这边：

- **AVPlayer 是系统硬解**，H.264/HEVC/AAC 全程走 VideoToolbox，功耗和发热最优，
  支持 HLS、后台播放、画中画、音频会话管理、AirPlay。日常 99% 的片子够用。
- **libmpv 要自己编**：先交叉编译 ffmpeg（iOS 不支持动态库，必须静态）、
  再编 libmpv、写 Objective-C++ 桥接、把 `MPVKit` 的渲染层挂到 `CAMetalLayer` 上。
  能做，但是个独立的工程量（通常 1~2 天起），而且成了以后得自己维护 ffmpeg 升级。

所以这一版先把 AVPlayer 这条路做到能用：直连优先、不行再 HLS 转码、
进度每 10 秒回报、后台音频、拔出耳机自动暂停（`AVAudioSession` 默认行为）。

**直连判定**（`AppStore.canDirectPlay`）：

```
容器 ∈ {mp4, m4v, mov}
&& 视频 codec ∈ {h264, avc, hevc, h265}
&& 所有音轨 codec ∈ {aac, mp3, ac3, eac3, alac, pcm_s16le}
&& 不高于 4K
```

满足就直接请求 `/videos/{id}/stream?Static=true`，一个字都不转；
不满足才拼 `master.m3u8` 让服务器转码。

要接 libmpv 的话，`AppStore.Engine` 枚举已经留好了位置，`PlayerView` 里
`PlayerSurface` 换成 `MPVMetalView` 就行。

---

## 五、功能对照表

| Android 版功能 | iOS 版 | 说明 |
|---|---|---|
| 首页剧场式轮播 | ✅ | `HeroCard` + TabView 分页 |
| 继续观看 3D 货架 | ✅ | 数学 1:1 |
| 媒体库立体堆叠 | ✅ | 数学 1:1 |
| 深浅色动态开关 | ✅ | Canvas 重绘 |
| 多服务器 / 自定义图标 | ✅ | 图标暂用首字母占位 |
| 从剪贴板识别服务器地址 | ❌ | 待做，`UIPasteboard` 几行的事 |
| 秘密基地（密码保护） | ❌ | 未做 |
| 多线路 + 故障切换 | ⚠️ | 数据结构留了 `isPrimaryLine`，切换逻辑未写 |
| 详情页多版本预选 | ✅ | `mediaSources` 横向选择 |
| 音轨 / 字幕预选 | ⚠️ | 播放中可切内嵌轨道；外挂字幕未做 |
| 剧集列表 / 季切换 | ✅ | |
| 演职人员 / 相似推荐 | ✅ | |
| 手势：横滑进度 / 亮度 / 音量 | ✅ | 三分区手势 |
| 长按倍速 | ⚠️ | 改成点击循环倍速，长按会和拖动手势冲突 |
| 三套进度条皮肤 | ❌ | 只有一套细线 |
| 弹幕 | ❌ | 未移植 `DanmakuApi` / `DanmakuController` |
| 外挂字幕 | ❌ | AVPlayer 需要自绘叠加层 |
| Trakt 同步 | ❌ | 未移植 |
| 备份 / WebDAV | ❌ | 未移植 |
| 下载引擎 | ❌ | 未移植 |
| 四套主题 | ✅ | 液态/磨砂/莫奈/影院 |
| 自定义字体 | ❌ | |
| 平板适配 | ✅ | `GridItem(.adaptive)` + 限宽 |

---

## 六、安全检查

```bash
python3 scripts/check_balance.py BPPlayer     # 括号 / 字符串
python3 scripts/check_pbxproj.py              # 工程文件语法与引用
python3 scripts/verify_motion.py              # 动效公式与渲染
```

这些只是静态检查。**能不能编译过，只有真跑 Xcode 才知道**——CI 里的
`xcodebuild` 才是唯一权威的验证。

---

## 七、许可

原项目 MIT。这份移植同样 MIT，随便用。

引用的第三方素材（OpenCC 词典、Lucide 图标、服务器 icon 占位图）未包含在本仓库，
如需使用请按原项目的 `assets/licenses/` 自行获取。
