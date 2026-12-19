# 拾光 iOS 原生版（v1.0）

仅供个人自用的 iPhone 随机照片幻灯片 App。**不上架、不需要 Mac、不需要 99 美元开发者账号**：用 GitHub 的免费 macOS 云端编译出未签名 IPA，再在 Windows 用 Sideloadly + 你的免费 Apple ID 安装到手机。

## 为什么改成原生版

网页 / 主屏幕 PWA 在 iOS 上每个站点最多只能存约 1GB，1000+ 张原图放不下。原生版直接用系统 PhotoKit **只读引用「照片」App 里的原图**：

- 不复制、不压缩照片，不占用额外几十 GB 空间，也不受 1GB 网页额度限制；
- 1000+ 张照片、多相册、跨相册自选都能用；
- TXT 文案和背景音乐存在 App 内部，照片本身仍留在系统相册。

## 功能清单

- **播放范围**：多选系统相册（合并后整体随机洗牌）或「自选照片」（可跨相册多选，按选中顺序固定播放）。
- **全屏播放**：默认铺满全屏（可切「完整显示」），状态栏和 Home 条自动隐藏，右上角 × 退出。
- **左上角随机数字**：每张照片独立随机，默认 1–20，可调范围。
- **TXT 文案**：每行一条，空行忽略、去重；显示在**照片上方的独立文案条**，不遮挡照片；同一行不会重复使用，所有启用文案用完后本轮停止显示，重新开始播放或「文案重新洗牌」后恢复。支持 UTF-8 / GB18030。
- **背景音乐**：MP3、M4A、AAC、WAV、FLAC、AIFF，按添加顺序单曲循环并自动接下一首；静音键打开也能播放；播放器内可一键暂停/继续音乐。
- **零间隙秒切**：A/B 双缓冲预加载，自动/手动翻页都是同步硬切，不渐隐、不黑屏。
- **翻页闪回（默认关闭）**：开启后每次翻页先闪现指定的一张照片 60–300ms，再硬切到下一张。
- **自动 / 手动**：自动间隔 1–30 秒（0.5 秒步进）；手动模式不自动翻页。
- **其他**：上一张（本轮历史）、暂停/继续、刷新照片与文案、文案重新洗牌、一键重构记忆（清空导入数据与设置，不删系统相册）、启动自动对账清理被删除的照片引用。

## 你需要准备

1. Windows 电脑（本工程即可）。
2. iPhone 13，系统 iOS 16.0–16.4.x，一根能传数据的数据线。
3. 一个免费 Apple ID（建议已开启双重认证，Sideloadly 签名时需要）。
4. 一个免费的 GitHub 账号（用**公开仓库**，Actions 构建免费且不需要填写任何支付信息）。
   本工程不含任何密钥或账号信息。
5. Windows 上安装：
   - **Apple Devices**（微软商店搜 “Apple Devices”，或苹果官网下载 iTunes 经典版，二选一，提供 iPhone 驱动）；
   - **Sideloadly**（官网 sideloadly.io 下载安装）。

---

## 第一步：上传到 GitHub，让云端编译出 IPA

> 编译全部在 GitHub 提供的 macOS 机器上完成，你的 Windows 不需要安装 Xcode。

### 1. 新建仓库

登录 [github.com](https://github.com) → 右上角 **+** → **New repository**：

- Repository name：例如 `shiguang-ios`；
- 选择 **Public**（公开仓库 Actions 免费；本工程没有密钥）；
- 不要勾选 Add a README / .gitignore / license；
- 点 **Create repository**。

### 2. 把本文件夹传上去（两种方法任选）

**方法 A：GitHub Desktop（推荐，不容易漏掉 `.github` 隐藏文件夹）**

1. 安装 [GitHub Desktop](https://desktop.github.com/) 并登录；
2. 菜单 `File → Add local repository`，选择解压后的 `ShiguangNative` 文件夹；
3. 若提示这不是 Git 仓库，点 `create a repository`，然后 `Publish repository`；
4. 发布时**取消勾选** `Keep this code private`（即公开仓库），确认发布。

**方法 B：浏览器直接上传**

1. 新建的空仓库页面点 **uploading an existing file**；
2. 把 `Shiguang` 文件夹、`project.yml`、`.gitignore`、`README.md` 拖进页面（`.github` 是隐藏文件夹，浏览器往往拖不进去，见下一步）；
3. 点 **Commit changes**；
4. 检查仓库首页是否有 `Shiguang`、`project.yml`；再进入 **Actions** 标签看是否存在工作流 `Build unsigned iOS IPA`。如果没有，点 **Add file → Create new file**，文件名填 `.github/workflows/build-ios.yml`（输入 `/` 会自动建文件夹），把本工程 `.github/workflows/build-ios.yml` 的内容整段粘贴进去，Commit。

### 3. 运行云端编译

1. 打开仓库的 **Actions** 标签；如出现启用提示，点 `I understand my workflows, go ahead and enable them`；
2. 左侧点 **Build unsigned iOS IPA** → 右侧 **Run workflow** → 绿色 **Run workflow**；
3. 等待构建完成。绿勾表示成功；
4. 点进这次运行，页面最下方 **Artifacts** → 点 **Shiguang-unsigned-ipa** 下载（下载下来的是一个 zip）；
5. 解压这个 zip，得到 **`Shiguang-unsigned.ipa`**。

> 如果第一次编译失败（红叉）：在失败运行的 Artifacts 里下载 **xcodebuild-log**，把最后 100 行左右的日志发给助手定位修复。常见原因是云端 Xcode 版本差异，修复后重新 Commit 会自动再跑。

---

## 第二步：用 Sideloadly 安装到 iPhone

1. 安装 Apple Devices 或 iTunes（提供驱动），插上 iPhone，解锁并在手机上点「信任此电脑」；
2. 打开 Sideloadly（无需登录，界面里填 Apple ID 即可）；
3. 把 `Shiguang-unsigned.ipa` 拖进 **IPA** 框（或点 IPA 图标选择文件）；
4. **Apple ID** 填你的免费 Apple ID；Bundle ID 保持默认，不要改；
5. 点 **Start**，输入 Apple ID 密码和双重认证验证码（若弹 Anisette/Apple ID 相关提示，按 Sideloadly 提示登录一次）；等待进度条完成；
6. 首次运行前在 iPhone 上做两件事：
   - **信任开发者**：设置 → 通用 → VPN与设备管理 → 开发者 App → 点你的 Apple ID → 信任；
   - **开启开发者模式**：设置 → 隐私与安全性 → 开发者模式 → 打开 → 按提示重启并确认（iOS 16 必须开）。
7. 主屏幕出现「拾光」图标，打开后点「允许完全访问」照片。

### 关于免费 Apple ID 的 7 天有效期

- 免费签名 **7 天后过期**，过期后打开会提示未受信任或闪退；过期前把同一份 IPA 再用 Sideloadly 装一次即可续签（Apple ID、Bundle ID 与之前一致）。
- 覆盖安装（续签）通常能保留 App 内的 TXT 与音乐；但**为防万一，请把原始 TXT 和 MP3 留在「文件」App 或电脑里**，照片始终在系统相册不受影响，重新导入很快。
- 一个免费 Apple ID 同时最多签 3 个 App；不要拿它同时长期自签多个 App。
- 想要自动续签，可以改用 AltStore（AltServer 在 Windows 后台定期重签，需要手机和电脑同一 Wi-Fi）；若以后想一年不折腾，可考虑 99 美元/年的付费开发者账号（证书一年有效）。
- Bundle ID 是全局唯一的：如果 Sideloadly 提示该 Bundle ID 已被占用，或提示 “Maximum App IDs”，在 Sideloadly 里把 Bundle ID 改成一个更独特的（例如 `com.你的名字拼音.shiguang2026`）再签即可；后续续签保持同一个 Bundle ID。

---

## 使用方法

### 首页

1. **允许访问照片**：首次打开点「允许访问照片」→ 选「允许完全访问」（若要使用完整相册列表，建议不要选「限制访问」；如果误选了，到 设置 → 拾光 → 照片 → 所有照片）。
2. **选择相册**：可多选，轮播时把所有选中相册照片合并后随机洗牌；写没照片的相册会被忽略并提示。也可以直接在相册页点「开始播放」。
3. **自选照片**：跨相册逐张勾选，播放时按勾选顺序**固定播放**，不随机。点「已选 N 张」可拖动调整顺序或左滑移除。
4. **TXT 文案** / **背景音乐**：首页入口或右上角齿轮里都可以进入管理；文案文件可单独开关。
5. 点底部 **开始播放** 进入全屏播放。

### 播放中

- **左上角**大号数字：每张照片的随机数。
- **顶部**（有文案时）：单行文案条，固定在照片上方黑色条里，不遮挡照片。
- **底部**：上一张 / 播放或暂停（手动模式中间是「下一张」）/ 下一张 / 播放设置 / 更多菜单（刷新照片与文案、文案重新洗牌、退出）。
- **音乐标签**：有音乐时显示在底部，点一下暂停音乐，再点继续。
- **右上角 ×**：退出播放（会清空本轮进度和已用文案记录，照片、文案、音乐和设置保留）。
- 打开设置面板或进入后台时，自动轮播会暂停计时；关闭面板/返回后会恢复计时。从后台回到前台时自动播放保持暂停，手动点一下中间播放键继续。

### 播放设置

- **翻页方式**：自动轮播 / 手动翻页；自动间隔 1–30 秒。
- **照片适配**：铺满全屏 / 完整显示。
- **随机数字**：最小值、最大值（默认 1–20）。
- **TXT 文案**：总开关、管理文件；「每行只配一张照片」由去重队列保证，一轮内同一行不会重复出现，全部用完后自动不显示文案，重新开始或洗牌后恢复。
- **背景音乐**：总开关、管理音乐。
- **翻页闪回**：先点「选择闪回照片」选一张照片并自动开启；可关闭开关或调整 60–300ms。关闭时就是零间隙硬切。
- **一键重构记忆**：清空 App 内保存的 TXT、音乐、自选照片、播放设置、进度和文案记录，恢复初始状态；不会删除系统相册照片。

---

## 数据与隐私

- App **只读**访问系统「照片」，不创建、不删除、不修改相册；不复制照片、不压缩照片。
- TXT 文案与音乐复制到 App 内部 `Library/Application Support/Shiguang/`；自选照片、相册、闪回照片只保存系统相册引用。
- 没有任何联网请求、统计或上传；断网也能正常播放本地照片（iCloud 照片若未下载到本机会由系统按需拉取原图，此功能仍需 iCloud）。
- 实时照片按静态照片处理；视频不会出现在可选列表里。
- 删除 App 会同时删除导入的 TXT、音乐、自选与设置（系统相册照片不受影响）。

## 工程结构

```text
ShiguangNative/
├─ project.yml                    # XcodeGen 工程定义（Bundle ID、Info.plist 属性、iOS 16.0）
├─ .github/workflows/build-ios.yml # GitHub Actions 云端编译未签名 IPA
├─ Shiguang/
│  ├─ ShiguangApp.swift           # App 入口、竖屏锁定、音频会话
│  ├─ Models.swift                # 设置、文案/音乐/照片引用模型
│  ├─ PhotoLibrary.swift          # PhotoKit：相册、原图、缩略图
│  ├─ AppStore.swift              # 全局状态、导入、对账、一键重置
│  ├─ PlayerEngine.swift          # 随机袋、双缓冲硬切、文案队列、闪回、AVPlayer
│  ├─ PlayerView.swift            # 全屏播放器、A/B 照片图层、设置入口
│  ├─ PlayerSubviews.swift        # 播放设置页、TXT/音乐管理列表
│  ├─ AssetPickerView.swift       # 相册/自选/闪回照片选择器与顺序调整
│  ├─ HomeView.swift              # 首页
│  ├─ AlbumsView.swift            # 多选相册页
│  ├─ SettingsView.swift          # 首页设置页
│  ├─ Assets.xcassets             # App 图标、强调色、启动背景色
│  └─ PrivacyInfo.xcprivacy       # 隐私清单
└─ README.md
```

- 目标系统：iOS 16.0+，仅 iPhone 竖屏。
- Bundle ID：`com.shiguangpersonal.randomalbum`（免费签名可保持默认）。
- 云构建配置：`macos-15` runner + XcodeGen + `xcodebuild archive CODE_SIGNING_ALLOWED=NO`，把 `.app` 放进 `Payload/` 打成未签名 IPA。

## 常见问题

- **Actions 页面没有工作流**：`.github/workflows/build-ios.yml` 没上传成功（隐藏文件夹常被浏览器忽略），按上面「方法 B 第 4 步」在 GitHub 网页新建该文件即可。
- **构建失败**：下载 `xcodebuild-log`，把报错最后 100 行发给助手；修复后推送即可再次自动构建。
- **Sideloadly 安装报错**：确认已装 Apple Devices/iTunes 驱动、数据线连接并信任电脑、Apple ID 已开双重认证；Anisette 相关报错按 Sideloadly 提示登录一次。仍然失败可换另一个免费 Apple ID 试。
- **打开提示「未受信任的开发者」**：设置 → 通用 → VPN与设备管理 → 信任你的 Apple ID；或证书已过 7 天，重新用 Sideloadly 安装。
- **没有「开发者模式」选项**：先完成一次 Sideloadly 安装（让系统识别到开发者 App），再到 设置 → 隐私与安全性 里找；或者重启一次手机。
- **相册列表不全 / 只显示几张**：照片权限选了「限制访问」。到 设置 → 拾光 → 照片 → 选「所有照片」，回 App 首页会自动刷新。
- **有些照片要等一会儿才出来**：该照片在 iCloud 里未下载到本地，系统正在按需拉取；建议播放前在「照片」里让它保持本地副本。
- **闪回开关是灰的**：先点「选择闪回照片」选一张图，保存后自动开启开关。
- **改了代码怎么更新**：在 GitHub 上提交修改 → Actions 自动重新构建（或手动 Run workflow）→ 下载新的 IPA → Sideloadly 用同一 Apple ID 覆盖安装。
