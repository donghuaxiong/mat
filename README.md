# Mat · 照片边框与水印

给修好的照片做最后一步：加滤镜、加边框、加品牌水印、本地导出。不裁切原始构图、不覆盖原图——滤镜只作用于导出的成片，源照片字节保持不变。

支持 **macOS / Windows / Android** 三端，导出 JPEG、PNG、TIFF、HEIC，保留机型镜头光圈快门 ISO 与拍摄时间，自动剥离 GPS。

现成安装包见 [Releases](https://github.com/donghuaxiong/mat/releases)。

---

## 环境要求

| 项目 | 版本 |
|---|---|
| Flutter | 3.44.2（Dart SDK `^3.12.2`） |
| macOS | 14.0 以上，Xcode 16 以上 |
| Windows | Windows 10 1809 以上，Visual Studio 2022 勾选「使用 C++ 的桌面开发」 |
| Android | Android 10（API 29）以上，JDK 17，Android SDK |

查看本机环境：

```sh
flutter doctor -v
```

`flutter doctor` 里对应平台的条目要是绿色的；Android 还需要一台真机（开启 USB 调试）或一个模拟器。

---

## 快速开始

```sh
git clone https://github.com/donghuaxiong/mat.git
cd mat
flutter pub get
flutter run -d macos      # 换成 windows / 设备 ID 即可切平台
```

`flutter devices` 可以列出当前可用的目标设备。

---

## 分平台运行

### macOS

```sh
flutter run -d macos

# 打 Release 包
flutter build macos --release
```

产物在 `build/macos/Build/Products/Release/Mat.app`，直接双击运行。

> 应用没有 Apple 开发者签名。从网络下载的副本会被 Gatekeeper 拦住，右键点 `Mat.app` →「打开」，或执行：
>
> ```sh
> xattr -cr /Applications/Mat.app
> ```

### Windows

先开启**开发者模式**（设置 → 系统 → 开发者选项 → 开发人员模式）。Flutter 的插件机制依赖符号链接，没开会报 `Building with plugins requires symlink support`。

```sh
flutter run -d windows
```

一键构建并打包（推荐）：

```bat
tool\build_windows.bat
```

这个脚本会自动完成：探测 Visual Studio、缺 Flutter 时下载 3.44.2、把源码复制到 `C:\mat-build` 编译、把发布包写回 `output\windows-release`、打一个便携 zip，并尝试用 Inno Setup 生成安装包。首次运行会遇到一次 UAC 提示（开启开发者模式 / 安装 Inno Setup）。

产物说明——`Mat.exe` 必须和下面这些同级才能启动：

```
Mat.exe
flutter_windows.dll
desktop_drop_plugin.dll
data\  (app.so / icudtl.dat / flutter_assets)
```

单独编译也可以：

```sh
flutter build windows --release
```

安装包脚本在 `windows/installer/mat.iss`，装好 Inno Setup 后执行：

```bat
iscc windows\installer\mat.iss
```

### Android

```sh
flutter devices                       # 确认设备已连上
flutter run -d <device-id>

# 打 Release APK（真机用 arm64 + armeabi-v7a 即可）
flutter build apk --release --target-platform android-arm64,android-arm
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

导入走系统相册选择器（SAF），可以多选，也可以授权一个文件夹整批导入；导出写到 `Pictures/Mat`，同时登记进媒体库，相册里能直接看到。

> APK 是 debug 签名，安装时需要允许「未知来源」。已经装过旧版本可以直接覆盖升级。

### iOS

```sh
flutter run -d <device-id>          # 首次会自动跑 pod install
flutter build ios --release         # 产物 build/ios/iphoneos/Runner.app
```

签名走 Xcode 自动管理：先在 **Xcode → Settings → Accounts** 登录 Apple ID，打开 `ios/Runner.xcworkspace`，在 `Signing & Capabilities` 里把 Team 设为你的团队，Xcode 会自动注册 App ID 并生成描述文件。之后命令行构建也能用同一份描述文件：

```sh
cd ios
xcodebuild -workspace Runner.xcworkspace -scheme Runner -configuration Release \
  -destination "generic/platform=iOS" -derivedDataPath ../build/ios_device build

xcrun devicectl device install app --device <UDID> \
  ../build/ios_device/Build/Products/Release-iphoneos/Runner.app
```

免数据线的安装需要先在 Xcode 里把 iPhone 配成无线设备，`xcrun devicectl list devices` 能看到 `available (paired)` 即可。

> 用免费个人团队（Personal Team）签名时，描述文件 **7 天过期**，到期应用无法启动，需要重新安装一次。想长期使用需要加入 Apple Developer Program。

> 本项目关闭了 Flutter 的 Swift Package Manager（`flutter config --no-enable-swift-package-manager`）。SPM 解析会调用 `sandbox-exec`，在受限环境里会失败；iOS 依赖走 CocoaPods，不需要 SPM。

---

## 使用方法

1. **导入**：点「选择照片」，或把照片拖进窗口（移动端为系统相册选择器）
2. **选模板**：桌面右侧「模板」或手机画廊，248 个样式、76 个品牌布局，支持搜索、分类与爱心收藏
3. **加滤镜**：可选暖阳、清雾、柔片、黑白，强度 0–100%。默认「原色」，只对照片生效，不改变纸张、文字或 Logo
4. **调样式**：边框比例、四边微调、底色、署名与字段、Logo 标识、图内文字位置
5. **导出**：选格式与画质，可限制最长边、自定义文件名；支持整组导出与 2–4 套多规格导出

导出面板会显示成片实际像素尺寸。桌面可通过预览右上角「…」移出照片或清空批次。手机在选图页点批次标题管理照片，清空需确认，不删除原图。

**手机 · 画廊与暗房**：从画廊导入照片，已有批次时点「继续编辑」。在暗房横滑切换选片，顶部按钮查看原图；点「同图对比」在同一张照片上挑模板，点下方原片条切换照片。选择即时生效，「完成」返回暗房。

**桌面 · 整组校样**：右侧挑模板，底部看整组照片各自的成片效果。点校样切换当前照片，长按可勾选；左侧照片抽屉仍可管理批次。

标识页管理品牌与 PNG，文字页设置署名和字幕，细节页调整边框、画布和组合输入。样式默认整组共用。手机默认导出勾选范围，桌面默认导出整组；多张合成的模板默认导出当前组合。

---

## 项目结构

```
lib/core/        模板、成片布局与绘制、照片与批次状态、导出管线
lib/ui/          工作台界面（桌面与移动两套布局）、模板库、检查器
lib/platform/    文件/图像/EXIF/编码的平台适配接口
macos/           Swift 侧 PhotoPlatform 实现（ImageIO、Finder 打开方式）
windows/runner/  WIC 实现的 photo_bridge（解码、编码、EXIF 拼接）
android/         Kotlin 侧 PhotoBridge（SAF 导入、MediaStore 导出、EXIF 拼接）
assets/          模板预览、品牌素材、字体
test/            单元与 Widget 测试
tool/            构建与校验脚本（含 build_windows.bat）
```

界面与成片的规范基线见 [DESIGN.md](DESIGN.md)。

---

## 测试

```sh
flutter analyze
flutter test
```

合成测试图在 `test_fixtures/`，不含私人照片。

---

## 常见问题

**Windows 报 `Building with plugins requires symlink support`**
没开开发者模式。设置 → 系统 → 开发者选项 → 打开「开发人员模式」，然后重开终端。

**Windows 启动提示缺少 `VCRUNTIME140.dll`**
安装微软 VC++ 2015–2022 运行库。Windows 10/11 一般已自带。

**Windows 在压缩包里直接双击 `Mat.exe` 报找不到 DLL**
压缩包内是虚拟路径，DLL 加载不到。先完整解压到本地文件夹再运行。

**macOS 提示「已损坏，无法打开」**
这是隔离属性而非文件损坏，执行 `xattr -cr /Applications/Mat.app` 即可。

**Android 导出的照片在相册里找不到**
文件在 `Pictures/Mat`，媒体库索引可能延迟几秒；也可以从应用导出完成页点「在相册中查看」。

**Android 导入大图失败**
单张解码有内存上限，超大图会单独报错但不会中断整批其余照片。
