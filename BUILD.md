# 构建前检查清单

在 Mac 上第一次跑之前，逐条确认。

## 1. 环境

```bash
xcodebuild -version     # 需要 Xcode 15+（iOS 17 SDK）
swift --version         # Swift 5.9+
python3 --version       # 生成工程与图标用
```

没有 Xcode 就跳去看 `README.md` 的「方式 A：GitHub Actions」。

## 2. 生成工程

```bash
python3 scripts/gen_xcodeproj.py
python3 scripts/gen_assets.py
```

这两步是幂等的，源码增删文件后重跑一次即可。

## 3. 静态自检

```bash
python3 scripts/parse_swift.py      # Swift 语法（tree-sitter）
python3 scripts/check_balance.py    # 括号/字符串
python3 scripts/check_pbxproj.py    # 工程文件结构
python3 scripts/verify_motion.py    # 动效公式
```

全绿再往下。

## 4. 编译

```bash
./scripts/build.sh              # 模拟器，最快
open BPPlayer.xcodeproj         # 或者在 Xcode 里跑
```

### 已知可能报错与处理

| 报错 | 原因 | 处理 |
|---|---|---|
| `Signing for "BPPlayer" requires a development team` | 没选 Team | Xcode → target → Signing & Capabilities → 选你的 Team |
| `No such module 'XCTest'` | 只影响测试 target | 本项目没有测试 target，忽略 |
| `Cannot find 'ItemRoute' in scope` | 生成工程时漏了文件 | 重跑 `gen_xcodeproj.py` |
| `'onChange(of:perform:)' is deprecated` | 用了旧签名 | 警告，不影响编译 |

## 5. 真机

```bash
TEAM_ID=你的TeamID BUNDLE_ID=com.你的.标识 ./scripts/build.sh archive
```

产物在 `build/ipa/`。

## 6. 装到手机

- **有开发者账号**：Xcode 直接 Run，或 Ad Hoc 分发
- **没有账号**：用 AltStore / Sideloadly 侧载，7 天重签一次
- **未签名 ipa**：只能审代码，装不上

## 7. 首次运行

1. 启动 → 添加服务器：填 `192.168.x.x:8096`
2. 用户名密码 → 连接
3. 首页应该出现：轮播 / 继续观看货架 / 最近入库堆叠 / 媒体库

如果连不上，先确认：

```bash
curl -s http://192.168.x.x:8096/System/Info/Public | head -c 300
```

返回 JSON 说明服务器通；返回不了就是网络/防火墙问题，跟 app 无关。

### iOS 14+ 的本地网络权限

第一次连局域网地址时系统会弹「允许 BP Player 查找本地网络设备」，
点允许。如果误点了拒绝：

设置 → 隐私与安全性 → 本地网络 → 打开 BP Player。

## 8. 已知功能缺口

- 播放内核只有 AVPlayer，libmpv 未集成（见 README 第四节）
- 外挂字幕、弹幕、Trakt、WebDAV 备份、下载引擎未移植
- 「秘密基地」密码保护未实现
- 多线路故障切换只留了数据结构，没有切换逻辑
- 长按倍速已实现，但和三指手势可能冲突，需要真机调
