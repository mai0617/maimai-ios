# 麦麦 iOS —— 两个 App（前端 + 后台）出 ipa

一个工程、两个 target、共用一份代码，编译出两个独立的 App：

| App | 名字 | 打开什么 | Bundle ID | 图标 |
|---|---|---|---|---|
| 前端 | 麦麦 | `https://mmgg.ct.ws/` | `ws.ct.mmgg.maimai` | 紫色「麦」 |
| 后台 | 麦麦后台 | `https://mmgg.ct.ws/admin.php` | `ws.ct.mmgg.maimai.admin` | 深色「麦」+ 青色「管」 |

两个 Bundle ID 不同，签好后可以同时装在一台手机上，互不干扰：前台存会员登录态，后台存管理员登录态，cookie 分开。

```
麦麦iOS工程.zip
├── .github/workflows/build.yml      云端编译脚本（一次编两个，出两个 ipa）
├── MaiMaiApp/
│   ├── MaiMai.xcodeproj/
│   └── MaiMai/
│       ├── AppDelegate.swift
│       ├── SceneDelegate.swift
│       ├── WebViewController.swift   两个 App 共用（读 Info.plist 区分行为）
│       ├── Info.plist                ← 前端配置
│       ├── Info-Admin.plist          ← 后台配置
│       └── Assets.xcassets/
│           ├── AppIcon.appiconset/       紫色图标
│           └── AppIconAdmin.appiconset/  深色图标
└── README.md
```

两个 App 的行为差异全部由各自 Info.plist 控制，代码不用改：

| 配置键 | 前端 | 后台 | 说明 |
|---|---|---|---|
| `MMHomeURL` | `https://mmgg.ct.ws/` | `https://mmgg.ct.ws/admin.php` | 起始页 |
| `MMPageZoom` | `1.0` | `0.82` | 后台是 PC 布局，缩一点刚好 |
| `MMPullToRefresh` | 开 | 关 | 后台表单多，下拉容易误触丢内容 |
| `MMDarkStatusBar` | 浅色字→深色字 | 深色字→浅色字 | 后台顶部深色底 |
| 屏幕方向 | 只竖屏 | 四方向 | 后台看表格可横屏 |

> 为什么不能直接给你现成的 ipa：ipa 里的主程序必须由 **macOS 上的 iOS 编译器 + 苹果 SDK** 产出，Linux 服务器没有这套工具链（本机实测无 clang / swift / iOS SDK / theos）。下面是"借云 Mac"的办法，免费、全自动。

---

## 一、GitHub Actions 编译（不用 Mac，不用信用卡）

### 1. 建仓库
https://github.com/new → 名字随意（如 `maimai-ios`）→ 选 **Public**（macOS 构建额度无限）→ Create。

### 2. 上传文件
解压 zip，把里面的三项（`.github`、`MaiMaiApp`、`README.md`）全选拖进上传区 → **Commit changes**。

> Mac 访达默认隐藏 `.github`：按 **⌘ + Shift + .** 显示。

### 3. 等编译
**Actions** 标签 → 左边 **Build unsigned IPA** → 等 5–8 分钟变绿勾（要编两个 App，比单个慢一点）。

### 4. 下载
点进那次运行 → 页面底部 **Artifacts** → 下载 `maimai-ipa` → 解压得到：

- `MaiMai.ipa` —— 前端
- `MaiMaiAdmin.ipa` —— 后台

### 5. 签名
分别丢进你的签名工具签。填表：

| 项目 | 前端 ipa | 后台 ipa |
|---|---|---|
| Bundle ID | `ws.ct.mmgg.maimai` | `ws.ct.mmgg.maimai.admin` |
| 显示名 | 麦麦 | 麦麦后台 |
| 版本 | 1.0 / build 1 | 1.0 / build 1 |
| 最低系统 | iOS 15.0 | iOS 15.0 |
| 架构 | arm64 | arm64 |
| 图标 | 已内置 | 已内置 |
| 权限 | 相机、相册 | 相机、相册 |

> 两个 ipa 的 Bundle ID 千万不要填成一样的，否则装第二个会覆盖第一个。

---

## 二、如果 Actions 报"cancelled"或列表里看不到 workflow

**看不到 workflow**（`.github` 没传上去）：仓库页 → **Add file → Create new file**，文件名填 `.github/workflows/build.yml`（输 `/` 自动建目录），把仓库里那份 `build.yml` 内容整段粘贴，Commit。然后 **Actions → 左边 Build unsigned IPA → Run workflow** 手动跑一次。

**运行几秒就被 cancelled**：这是 GitHub 对新注册账号的风控，不是工程问题。做两件事再重试：

1. 打开 https://github.com/settings/emails ，确认邮箱状态是 **Verified**（没验证就点 Resend / Verify）
2. 打开 https://github.com/settings ，看页面顶部有没有黄色提示条（账号被 flag），有的话点 **Contact Support** 说明"我只是想给自己的仓库跑一次构建"

一般验证邮箱后再触发就能跑起来。仍不行就告诉我，我换别的编译途径。

---

## 三、身边有 Mac 的话（更快）

1. 双击 `MaiMaiApp/MaiMai.xcodeproj`
2. Xcode → Settings → Accounts 登录任意 Apple ID
3. 顶部设备选 **Any iOS Device (arm64)** → 菜单 **Product → Archive**
4. 想签哪个 App，就先把 Scheme 切到它（左上角播放键旁边选 `MaiMai` 或 `MaiMaiAdmin`），各 Archive 一次
5. Organizer → 右键 Archive → **Show in Finder** → 进 `.xcarchive/Products/Applications/` 取出 `.app`
6. 建 `Payload` 文件夹放 `.app` → 压缩 → 后缀改 `.ipa`

---

## 四、常改的地方

| 想改什么 | 改哪里 |
|---|---|
| 前端域名 | `MaiMai/Info.plist` → `MMHomeURL` |
| 后台入口路径 | `MaiMai/Info-Admin.plist` → `MMHomeURL`（现在是 `/admin.php`） |
| 后台字太小/太大 | `MaiMai/Info-Admin.plist` → `MMPageZoom`（0.7–1.0 之间调） |
| 桌面显示名 | 对应 plist 的 `CFBundleDisplayName` |
| 包名 | pbxproj 里搜 `ws.ct.mmgg.maimai`，前台两处、后台两处，一起改 |
| 图标 | `AppIcon.appiconset/icon-1024.png`（紫）/ `AppIconAdmin.appiconset/icon-admin-1024.png`（黑），1024×1024，不能带透明 |
| 后台也要下拉刷新 | `Info-Admin.plist` → `MMPullToRefresh` 改 `true` |

---

## 五、常见问题

**后台 App 打开是一片小字，点不中**
先把 `MMPageZoom` 调成 `0.9` 试试；还是挤，说明站点后台是纯 PC 布局，需要我给后台加一套移动端适配（告诉我，我改站点 CSS）。

**按钮点了没反应（清空、作废、删除这类确认框）**
网页用的是 `confirm()` / `prompt()`。工程在 `WebViewController.swift` 的 `WKUIDelegate` 里实现了原生弹窗，**别删那三个 `runJavaScript...Panel` 方法**。

**打开白屏**
先确认手机 Safari 能打开对应地址（前台 `/`、后台 `/admin.php`）。能开但 App 白屏，看 Xcode 控制台日志。

**上传图片失败**
确认 `NSCameraUsageDescription`、`NSPhotoLibraryUsageDescription`、`NSPhotoLibraryAddUsageDescription` 还在。

**每次都要重登**
两个 App 都用持久化 `WKWebsiteDataStore.default()`，正常不掉。前台登录时勾「记住登录状态」是 30 天 cookie。
