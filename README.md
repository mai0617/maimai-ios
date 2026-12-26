# 麦麦 iOS App —— 出 ipa 说明

你要的是 **ipa**（拿去自己的签名平台签），所以这份包的重点不是"用 Xcode 装到手机"，而是**怎么在没有任何 Mac 的情况下，用免费云端 macOS 机器把 ipa 编译出来**。

内容和结构：

```
麦麦iOS工程.zip
├── .github/workflows/build.yml   ← 云端编译脚本（GitHub Actions 用）
├── MaiMaiApp/                    ← Xcode 工程
│   ├── MaiMai.xcodeproj/
│   └── MaiMai/
│       ├── AppDelegate.swift
│       ├── SceneDelegate.swift
│       ├── WebViewController.swift   ← 第 8 行是站点域名
│       ├── Info.plist
│       └── Assets.xcassets/          ← 1024 图标已内置
└── README.md
```

> 为什么不能直接给你一个 ipa：ipa 里的主程序是 **macOS 上的 iOS 编译器 + 苹果 iOS SDK** 产出的 arm64 可执行文件，Linux 服务器上拿不到这套工具链（我刚在本机确认：无 clang / swift / iOS SDK / theos），所以只能"借一台云 Mac"编。下面就是最省钱的办法。

---

## 一、用 GitHub Actions 免费编出 ipa（约 8 分钟，不用信用卡）

GitHub 对每个账号免费提供 macOS 构建机器，公开仓库额度不限量。

### 1. 建仓库
打开 https://github.com/new ，Repository name 随便填（比如 `maimai-ios`），选 **Public**（额度无限），点 Create repository。

### 2. 把包里的东西传上去
把 zip 解压，进入解压后的文件夹，**全选里面的三项**（`.github`、`MaiMaiApp`、`README.md`）拖到 GitHub 页面的上传区域。

> Mac 访达默认不显示 `.github` 这种点开头的文件夹：在访达里按 **⌘ + Shift + .**（句点）就能看见。

传完点页面底部 **Commit changes**。

### 3. 等它自动编
点仓库顶部 **Actions** 标签 → 左边选 **Build unsigned IPA** → 会看到一条正在跑的任务（黄色圆点转圈）。等 3–6 分钟变绿勾。

### 4. 下载 ipa
点进那次运行，页面底部 **Artifacts** 区域点 **MaiMai-unsigned-ipa**，下载得到一个 zip，解压就是 **`MaiMai-unsigned.ipa`**。

### 5. 拿去签
把这个 ipa 丢进你的签名平台 / 轻松签 / 爱思助手 / Sideloadly，用你自己的证书签，装到手机。

**签名时按这张表填：**

| 项目 | 值 |
|---|---|
| 包名 / Bundle ID | `ws.ct.mmgg.maimai`（可改成你自己的，建议保持 `ws.ct.mmgg.` 开头） |
| App 名称 | 麦麦 |
| 版本号 | 1.0（build 1） |
| 最低系统 | iOS 15.0 |
| 架构 | arm64（已 `UIRequiredDeviceCapabilities=arm64`） |
| 图标 | 已内置 1024，无需另传 |
| 权限 | 相机、相册（上传头像/朋友圈要用，已在 Info.plist 声明） |

---

### 如果第 2 步 `.github` 没传上去（Actions 里看不到 workflow）

在 GitHub 仓库页面点 **Add file → Create new file**，文件名填：

```
.github/workflows/build.yml
```

（输入 `/` 会自动建目录），然后把下面内容整段粘进去，Commit：

```yaml
name: Build unsigned IPA

on:
  push:
  workflow_dispatch:

jobs:
  build:
    runs-on: macos-14
    timeout-minutes: 25
    steps:
      - uses: actions/checkout@v4

      - name: 显示 Xcode 版本
        run: xcodebuild -version

      - name: 编译（关闭签名）
        working-directory: MaiMaiApp
        run: |
          set -e
          xcodebuild \
            -project MaiMai.xcodeproj \
            -target MaiMai \
            -sdk iphoneos \
            -configuration Release \
            -destination 'generic/platform=iOS' \
            CONFIGURATION_BUILD_DIR="$PWD/output" \
            CODE_SIGNING_ALLOWED=NO \
            CODE_SIGNING_REQUIRED=NO \
            CODE_SIGN_IDENTITY="" \
            build

      - name: 检查产物
        working-directory: MaiMaiApp
        run: |
          set -e
          ls -la output
          lipo -info output/MaiMai.app/MaiMai
          plutil -p output/MaiMai.app/Info.plist | head -40

      - name: 打成 ipa
        working-directory: MaiMaiApp
        run: |
          set -e
          rm -rf ipa MaiMai-unsigned.ipa
          mkdir -p ipa/Payload
          cp -R output/MaiMai.app ipa/Payload/
          cd ipa
          zip -qry ../MaiMai-unsigned.ipa Payload
          cd ..
          du -h MaiMai-unsigned.ipa

      - name: 上传 ipa
        uses: actions/upload-artifact@v4
        with:
          name: MaiMai-unsigned-ipa
          path: MaiMaiApp/MaiMai-unsigned.ipa
          if-no-files-found: error
```

建好后到 **Actions** 页面点 **Run workflow** 手动触发一次。

---

## 二、如果你身边有 Mac（比上面快，直接出 ipa）

1. 双击 `MaiMaiApp/MaiMai.xcodeproj`
2. Xcode → Settings → Accounts，登录任意 Apple ID（**只为让 Xcode 能编译，不需要付费开发者账号**）
3. 左上角设备选 **Any iOS Device (arm64)**
4. 菜单 **Product → Archive**（等 1–3 分钟）
5. 弹出的 Organizer 里点 **Distribute App → Custom → Copy App**，或者直接右键 Archive → **Show in Finder**，进 `.xcarchive/Products/Applications/` 取出 `MaiMai.app`
6. 新建文件夹 `Payload`，把 `MaiMai.app` 放进去，压缩 `Payload` 文件夹，把后缀改成 `.ipa` —— 这就是标准 ipa，拿去签

（也可以直接 ⌘R 装到自己手机，但只有 7 天有效期）

---

## 三、想改的地方

| 想改什么 | 改哪个文件 |
|---|---|
| 站点域名 | `MaiMaiApp/MaiMai/WebViewController.swift` **第 8 行** `homeURLString` |
| 桌面显示名 | `MaiMaiApp/MaiMai/Info.plist` → `CFBundleDisplayName`（现在是「麦麦」） |
| 包名 | 工程的 Build Settings → `PRODUCT_BUNDLE_IDENTIFIER`（在 pbxproj 里搜索 `ws.ct.mmgg.maimai` 改两处也行） |
| App 图标 | `MaiMai/Assets.xcassets/AppIcon.appiconset/icon-1024.png`（1024×1024，**不要带透明通道**） |
| 允许横屏 | `Info.plist` → `UISupportedInterfaceOrientations` 里加 `UIInterfaceOrientationLandscapeLeft/Right` |

---

## 四、常见问题

**Actions 跑红了怎么办**
点进那次运行，展开标红的那一步，把报错文本发我（一般是 `xcodebuild` 那一步），我改工程重发给你。这个 pbxproj 是手写的，只在本地做过结构解析校验，没在真 Mac 上编过，第一次跑有小概率要修一两行。

**签名后装上去闪退 / 打不开**
九成是签名的 entitlements 或证书类型不匹配，不是 App 的问题。用自己的证书签时选 **Development** 或 **Ad-Hoc** 描述文件；企业签要用企业证书 + In-House 描述文件。

**打开白屏**
先在手机 Safari 里确认 `https://mmgg.ct.ws/` 能正常打开。能开但 App 白屏，说明是 WKWebView 的 ATS 或网络问题，看 Xcode / 控制台日志。

**按钮点不动（尤其「清空」「作废」这种确认框）**
网页用的是 `confirm()`，本工程在 `WebViewController.swift` 的 `WKUIDelegate` 里实现了原生弹窗。改代码时别删那三个 `runJavaScript...Panel` 方法，否则网页确认框会静默返回 false。

**上传图片失败**
确认 `Info.plist` 里 `NSCameraUsageDescription`、`NSPhotoLibraryUsageDescription`、`NSPhotoLibraryAddUsageDescription` 三条都还在。

**每次打开都要重登**
工程用的是持久化 `WKWebsiteDataStore.default()`，正常不会掉。站点登录时勾「记住登录状态」会发 30 天 cookie。若签名平台装的是"每次启动清数据"的版本，那是平台侧行为。
