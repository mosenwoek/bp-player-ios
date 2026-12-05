# 方案 A：用 GitHub Actions 出包（不需要 Mac）

全程 10 分钟，其中 5 分钟是等构建。

---

## 第 1 步：在 GitHub 建一个空仓库

打开 https://github.com/new

- **Repository name**：`bp-player-ios`（随你）
- **不要**勾 "Add a README file"
- **不要**选 .gitignore 或 license
- 选 Public 或 Private 都行（Private 的 Actions 免费额度 2000 分钟/月，够用）

创建后拿到地址，形如：
```
git@github.com:你的用户名/bp-player-ios.git
```

---

## 第 2 步：推代码

在本机跑：

```bash
cd BPPlayer-iOS
./scripts/push.sh git@github.com:你的用户名/bp-player-ios.git
```

脚本会做完 5 项预检，然后提交推送，并告诉你 Actions 页面地址。

### 想手动来也行

```bash
cd BPPlayer-iOS
git init && git branch -M main
git add -A
git commit -m "BP Player iOS"
git remote add origin git@github.com:你的用户名/bp-player-ios.git
git push -u origin main
```

---

## 第 3 步：看它自己编译

推上去之后自动触发。打开：

```
https://github.com/你的用户名/bp-player-ios/actions
```

会看到一个 `Build iOS IPA` 在跑。第一次大概 **4~6 分钟**（要装 Pillow、编两遍）。

### 跑的时候看什么

点进去有 9 个步骤：

```
✓ 显示工具链
✓ 安装脚本依赖
✓ 生成工程与资源          ← 这里会跑 parse_swift + check_pbxproj
✓ 编译模拟器              ← 第一个真编译，最容易出错
✓ 编译真机 arm64
✓ 组装未签名 ipa
✓ 上传编译日志
✓ 上传 artifact
```

**如果挂了，99% 挂在「编译模拟器」这一步。**

---

## 第 4 步：下载包

> 已经跑通了，实测 2 分 7 秒，产物 1.0 MB。
> 直接去 https://github.com/mosenwoek/bp-player-ios/actions 拿就行。

构建成功后，页面底部 **Artifacts** 区域：

| 文件 | 用途 |
|---|---|
| `BPPlayer-unsigned-ipa` | 未签名 ipa，可以解包审代码、跑静态分析 |
| `build-logs` | 编译日志，出问题时看这个 |

点下载，是个 zip，解开就是 `BPPlayer-unsigned.ipa`。

---

## 第 5 步：装到手机上

未签名 ipa **不能直接安装**（Apple 的限制，不是 bug）。

三条路：

### 5.1 有开发者账号（$99/年）

回到 Actions → 点 `Build iOS IPA` → **Run workflow** → 选 `ad-hoc`，然后配下面这些 Secrets。

**怎么加 Secrets：**

仓库 → Settings → Secrets and variables → Actions → New repository secret

| Secret 名 | 值 |
|---|---|
| `TEAM_ID` | 10 位 Team ID，在 developer.apple.com 会员详情里 |
| `BUILD_CERTIFICATE_BASE64` | 见下方命令 |
| `P12_PASSWORD` | 导出 .p12 时设的密码 |
| `BUILD_PROVISION_PROFILE_BASE64` | 见下方命令 |
| `KEYCHAIN_PASSWORD` | 随便设一个，比如 `abc123xyz` |

**生成 base64（在 Mac 上）：**

```bash
base64 -i YourCert.p12 | tr -d '\n' | pbcopy
# 粘到 BUILD_CERTIFICATE_BASE64

base64 -i YourProfile.mobileprovision | tr -d '\n' | pbcopy
# 粘到 BUILD_PROVISION_PROFILE_BASE64
```

**在 Linux 上：**

```bash
base64 -w 0 YourCert.p12 > cert.txt
base64 -w 0 YourProfile.mobileprovision > profile.txt
```

> 注意：`-w 0` 是 GNU 参数（不换行）。GitHub 的 Secret 里不能有换行。

配好后再手动跑一次，就会产出 `BPPlayer-signed-ipa`，这个能直接 AirDrop / 用 Apple Configurator 装。

### 5.2 没有开发者账号 → 侧载

未签名 ipa 喂给下面任一工具，它们会用你免费的 Apple ID 重新签名：

- **AltStore**（Windows/Mac 都行，要装 AltServer）
- **Sideloadly**（Windows/Mac，最简单）
- **iOS App Signer + Xcode**（有 Mac 的话）

限制：**7 天要重签一次**。免费账号只能同时装 3 个自签应用。

### 5.3 有 Mac 就跳回方案 B

见 `README.md`。

---

## 实测踩过的坑（已修复，留档备查）

| 坑 | 现象 | 修法 |
|---|---|---|
| `macos-14` 标签 | `The configuration 'macos-14-arm64-us-default' is not supported`，2 秒 cancel | 改 `macos-latest` |
| `tree_sitter` 依赖 | `ModuleNotFoundError: No module named 'tree_sitter'` | CI 里不跑 `parse_swift.py`，它只是本地自检 |
| `xcpretty` | macOS runner 未预装 | 改 `grep -E "error:\|BUILD (SUCCEEDED\|FAILED)"` |
| `base64 --decode -o` | BSD base64 不认 GNU 参数 | 改 `base64 -D -o` |
| heredoc 缩进 | `<?xml` 前带空格，plist 解析失败 | 改 `plutil -create` 逐条插入 |

## 常见失败与处理

### 「编译模拟器」挂了

看日志里的 `error:` 行。最可能的原因：

| 报错 | 原因 | 处理 |
|---|---|---|
| `Cannot find 'XXX' in scope` | 少引了文件 | 确认 `gen_xcodeproj.py` 收录了该文件 |
| `type 'X' does not conform to protocol 'Y'` | 协议实现不完整 | 补实现 |
| `Value of optional type must be unwrapped` | 漏了 `!` 或 `??` | 加解包 |
| `No such module 'UIKit'` | 用了 macOS 才有的东西 | 加 `#if canImport(UIKit)` |

把 `build-logs` 下载下来，`grep error: build-sim.log` 一次看全。

### 「安装脚本依赖」挂了

Pillow 装不上。workflow 里已经写了三级 fallback，还不行就在 workflow 里改成：

```yaml
- name: 安装脚本依赖
  run: brew install python3 && pip3 install --break-system-packages pillow
```

或者干脆跳过图标生成——`Assets.xcassets` 里的 PNG 已经在仓库里了，
只要把「生成工程与资源」里的 `gen_assets.py` 那行注释掉就能编。

### 「上传 artifact」找不到文件

说明前面编译失败了，`.app` 没产出。看 `build-logs`。

### Private 仓库的 Actions 不跑

Settings → Actions → General → 确认没选 "Disable actions"。

---

## 构建一次消耗多少额度

| 仓库类型 | 免费额度 | 单次消耗 |
|---|---|---|
| Public | 无限 | 0 |
| Private | 2000 分钟/月 | 约 6 分钟 |

Private 仓库一个月能跑 300 多次，够用了。

---

## 想改 Bundle ID / 应用名

改 `scripts/gen_xcodeproj.py` 顶部：

```python
APP_NAME = "BPPlayer"
BUNDLE_ID = "com.mosenwoek.bpplayer"
DEPLOY_TARGET = "17.0"
```

改完重跑 `python3 scripts/gen_xcodeproj.py` 再推。

> `DEPLOY_TARGET` 别低于 17.0，代码里用了 `ContentUnavailableView`、
> `navigationDestination(item:)` 这些 iOS 17 才稳定的 API。

---

## 想改 CI 行为

`.github/workflows/build-ipa.yml`：

- **只跑真机不跑模拟器** → 删掉「编译模拟器」step（省一半时间）
- **改 Xcode 版本** → `runs-on: macos-14` 换成 `macos-15`
- **加代码检查** → 在「生成工程与资源」里加 `swiftlint`

改完记得本地跑一下：

```bash
python3 scripts/check_workflow.py
```
