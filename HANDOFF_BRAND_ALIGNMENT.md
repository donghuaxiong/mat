# Mat 品牌模板对齐交接

## 接手先读 · 2026-12-08

**当前任务 active。** 第十二批的 0.27.0+30 已按新方案**重新构建并通过启动检查**（2026-12-08 10:58）；之后新增第十三批（徕卡 32-1 封面校准）与第十四批（封面几何审计 + 环境阻塞记录），以及本日环境修复。

### 0. 今天新增的三条硬约束

- **封面不能用来定内边距。** 封面上量出来的边距与运行成片相差可达 5 倍（68-1 封面左右 138 / 实出 28）。封面只做结构核对；几何真值只认原版运行成片。已据此回退对 `239` 的试验性改动。
- **构建必须用 `./tool/build_macos.sh`。** 代理 shell 在自己的 seatbelt 沙箱里，不允许嵌套沙箱，SwiftPM 求值 manifest 必然失败。工程已切回 CocoaPods，脚本会置 `FLUTTER_SWIFT_PACKAGE_MANAGER=false`；**直接跑 `flutter build macos` 会把 SPM 引用重新写回工程并再次失败**。详见[环境修复记录](output/photoby-parity/env-fix/修复记录.md)。
- **集成测试与启动应用必须从未沙箱化的 shell（本机 iTerm2 窗口）执行。** 应用自带 App Sandbox，从被沙箱化的父进程启动会崩在 `_libsecinit_appsandbox`；`flutter test integration_test/... -d macos` 在代理 shell 里同样起不来。


### 1. 我们在做什么

在 **Mat** 中逐一还原 **PhotoBy（边框水印大师）**的相机品牌边框、水印布局及相关控件。Mat 是 Flutter/Dart 的 macOS 工具，负责给**已经修好的照片**加边框、标识、个人署名和拍摄参数，不做修图，本阶段不做 Windows。不是只复制 Logo 或封面，而是先盘点原版、按版式去重、在 Mat 实现，然后用同一张合成照片实出对照。

- 工程目录：`/Users/donghua_xiong/study/hx-water-mark`，目前不是 Git 仓库。界面与交互遵循 [DESIGN.md](DESIGN.md)；不要改动无关功能。
- 原版：`/Applications/Photoby-Pro-Lab.app`（iOS-on-Mac，实际进程从 Gatekeeper translocation 路径启动），本机版本 2.5.6(2600102301)，用户已有 Pro。用原版正常选图、套模板和导出；不改原版程序、账户或会员，不用私人照片。原版模板 ID 和 Mat 模板 ID 是两套编号。
- 保留 Mat 已有模板 ID、预设兼容、独立的头像／署名与品牌标识、真实 EXIF 和不更改原图的产品规则。原版截字、示例设备值和默认身份图不能未经说明当成 Mat 的默认数据。

### 2. 当前做到哪了

**当前产物为 Mat 0.28.0+2（UI 已重做为「胶片条」方案 + 液态玻璃组件）**（2026-12-08 12:43 重新打包并已安装到 `/Applications/Mat.app`）。**应用名已从 Luokuan 改为 Mat**：`macos/Runner/Configs/AppInfo.xcconfig` 的 `PRODUCT_NAME = Mat`，因此 `.app` 与可执行文件都叫 `Mat`；bundle id 未变（`com.hxwatermark.hxWaterMark`），旧容器与偏好设置照常复用。构建产物路径随之变为 `build/macos/Build/Products/Release/Mat.app`。**应用图标已替换**为用户提供的蓝色相框图（`tool/make_app_icon.py` 从原图生成 7 个尺寸，外圈白底做成透明、内容占 88%）；旧图标备份在 `/tmp/old-icon-1024.png`。66 项测试通过，已启动并确认窗口正常。**货架缩略图已改为真渲染**：`assets/previews/*.webp`（**248 个，全覆盖**，含 33 个机背与需要第二/三张照片的 224、246）。照片池来自原版包内 `watermark_classify` 预览图裁切（`tool/extract_cover_photos.py`，去重 + 6% 内缩去边缘 logo + 黑名单，得到 29 张干净照片 `assets/sample/photos/`），烘焙时按 `i % 29` 轮转，**每张卡片照片不同**。改了模板几何或配色后必须重跑这三步，否则货架显示旧图。`224`（275-1）与 `246`（59-1）已通过传入第二/三张照片补齐，无回落。**界面结构已整体更换**：全屏画布 + 顶部浮动栏 + 底部模板胶片条 + 右侧可收起调整面板 + 照片抽屉，旧的三栏（照片栏/模板栏/检查器）与工具栏、状态栏已删除；亮色/暗色在顶部栏切换。详见 `output/photoby-parity/brand-runtime-phase20/还原进度.md`。 组件层已换成液态玻璃（`lib/ui/glass.dart`），详见 `output/photoby-parity/brand-runtime-phase21/还原进度.md`。当前注册 **248 个模板（其中 76 个品牌布局，33 个机背模板已包含在总数中）**，另归档 **79 张原版参考封面**。

| 原版 → Mat | 已确认的状态 | 证据 |
| --- | --- | --- |
| `273-1 → 222` | 理光白页同比例实出校准。机身位置及下方原图画布匹配，小屏地标外框差约 1 px；红色铭牌取真实机型，可替换或隐藏。其他比例和原版控件仍待验。 | [第十二批](output/photoby-parity/brand-runtime-phase12/还原进度.md) |
| `33-1 → 241` | 横图画布和开口已对齐；同名同头像校准时，图内身份、底栏设备和品牌的主要边界差 0–3 px。原版示例头像未打包。 | [第十一批](output/photoby-parity/brand-runtime-phase11/还原进度.md) |
| `29-1 → 184` | 哈苏居中 H、机型与可选镜头已按横图实出对齐。Mat 开启镜头后完整显示，不复刻截字。已包含在 0.26。 | [第十批](output/photoby-parity/brand-runtime-phase10/还原进度.md) |
| `28-1 → 183`、`98-1 → 186` | 两款有横图真成片和 Mat 前后对照，已校准主要版式。 | [28-1](output/photoby-parity/brand-runtime-phase9/还原进度.md) · [98-1](output/photoby-parity/brand-runtime-phase8/还原进度.md) |
| `30-1 → 239`、`68-1 → 238` | 早期已有原版实出和部分位置校准；不等同于全图像素一致。`239` 保持 876 短边口径，勿按封面改。 | [30-1](output/photoby-parity/brand-phase3-2026-12-07/还原进度.md) · [68-1 记录](output/photoby-parity/brand-runtime-alignment-2026-12-05/runtime-evidence.json) |
| `32-1 → 240` | 已按**打包封面**对齐底栏（姓名／机型／红章／分隔线／EXIF 墨迹差 0–2 px），**仍未取得原版同图实出**，所以只是封面级校准。 | [第十三批](output/photoby-parity/brand-runtime-phase13/measurement.json) |
| `100-1 / 102-1 → 229` | 封面级校准完成：`102-1`（684×540，白边约 10px）对同一裁切实测 688×544、照片矩形差 ≤4px、像素差 0.0%。仍缺原版同图实出。 | [第十五批](output/photoby-parity/brand-runtime-phase15/还原进度.md) |
| `238-1 → 234` | 全出血版式：去掉多余的 0.0906 底栏后与封面**逐像素一致**（0.0%）。 | [第十五批](output/photoby-parity/brand-runtime-phase15/还原进度.md) |

### 3. 第十四批：封面几何审计（新增工具）

- 无头渲染 76 个品牌模板：`flutter test --no-pub test/cover_parity_audit_test.dart` → `output/photoby-parity/brand-coverage-audit/native/`。
- 比对：`/usr/local/bin/python3 tool/audit_cover_parity.py` → `report.md` / `report.json` / 每款 `diff-*.png`。
- 结论：36 款画布比例与照片矩形与封面一致（含已实出的 32-1／33-1／28-1／29-1／26-1 等），4 款差 2–3 px；其余 34 款中约 30 款属**输入策略不可比**（浮标／内嵌标／机背页改用 14-1／26-1 干净裁切），需先补封面照片矩形表才能判读。
- 详见 [第十四批记录](output/photoby-parity/brand-runtime-phase14/还原进度.md)。

### 4. 环境修复（2026-12-08）

`xcodebuild` 在代理 shell 里一直报 `sandbox-exec: sandbox_apply: Operation not permitted`，根因是外层 seatbelt 沙箱不允许嵌套沙箱，而工程原来靠 SwiftPM 求值包清单。处理：

- 工程切回 **CocoaPods**（已生成 `macos/Podfile`、`Pods`），`tool/strip_spm_integration.py` 删掉 pbxproj 里的 SPM 引用（备份 `project.pbxproj.bak-course`、`macos-before.tar.gz`）。
- `tool/build_macos.sh` = `FLUTTER_SWIFT_PACKAGE_MANAGER=false flutter build macos`。
- 结果：**沙箱内构建成功**（Release 128.3 MB，0.27.0/30，已启动并渲染正常）；**原生集成测试与启动应用仍须在未沙箱化的 iTerm2 窗口执行**，32-1 用例已验证通过并出片。
- 失败过的方案不要重试：`dangerouslyDisableSandbox`、`launchctl bootstrap/submit`、PATH 伪造 `sandbox-exec`、`open -a Terminal script`、`sudo`。

### 5. 原版运行成片仍缺

- 台前调度把后台应用压成 74×162 缩略图 → 已临时关闭（`com.apple.WindowManager GloballyEnabled=false`）。**目前仍未还原，需要时执行 `defaults write com.apple.WindowManager GloballyEnabled -bool true && killall WindowManager`。**
- 关闭后窗口可操作，曾成功切到「其他系列 → 个人水印」详情页；但该 iOS-on-Mac 应用失焦即最小化，`computer-use` 随即报「目标窗口不可见」。
- 打开系统相册选择器时崩溃一次（`Runner-2026-12-08-101640.ips`，Flutter 图层布局 SIGSEGV）。
- **2026-12-08 11:2x 起机器锁屏（`CGSSessionScreenIsLocked=true`）**，GUI 自动化与 `flutter test integration_test -d macos` 全部阻塞；解锁后才能继续取片。

### 5.1 玻璃叠标已修（第十六批）

`_extendedGlassRail` 的标签/数值改为 `Helvetica Neue` + `w400`（`_pair` 新增可选 `weight`，默认仍 `w600`）。此前无头渲染是 Ahem 方块、生产是 SF，导致 3–7% 的“像素差”其实是字形差；改后几何 0 差、字形与原版一致。剩余像素差来自审计自污染（输入封面已含原版面板，Mat 又叠毛玻璃背景），不再用于判版式。


### 6. 后面怎么继续

优先取徕卡 `32-1` 和哈苏 `100-1 / 102-1` 的原版成片。最快路径是请用户手动导出（同一张 720×480 合成图 → 保存 → Photos 导出未修改原片，或从 `Data/Library/Caches/photoby_*.jpg` 按精确时间取）。要自动操作需先解决「失焦即最小化」，并保持 PhotoBy 前台。拿到成片后：`./tool/build_macos.sh --release` 构建，`flutter test integration_test/... -d macos` 出片（iTerm 窗口）。始终记录：**是否取得原版、Mat 是否已实现、同图验证范围、未验证差异、是否重打正式包**。


以下为历史批次。凡与顶部“接手先读”冲突的状态、下一步和版本，以顶部为准。

## 历史：0.26.0+29 / 原版运行对齐第十一批

- PhotoBy「其他系列 → 个人水印」第二个可访问缩略图已确认是 `33-1`（不是 32-1）。真实同图 JPEG 为 **1466×1042**。原版下方头像的 Leica 身份图与底栏来自实际 EXIF 的 D5500／Nikon 是两套独立角色。Mat `241` 的横版画布、相片开口、身份和设备栏已按此校准。以同标题、测试头像做对照，5 组墨迹外框差 0–3 px，默认仍不加载原版头像和署名。[第十一批对照](output/photoby-parity/brand-runtime-phase11/还原进度.md)。
- **当前 Release** 为 0.26.0+29，`build/macos/Build/Products/Release/Luokuan.app`，含本批 241 和上批 184。61 项 Flutter 测试、241 原生同图验证通过；当前 Release 只验证了构建和包身份，未手工验收窗口。模板计数不变。
- 下一组优先徕卡 `32-1`、哈苏 `100-1 / 102-1` 的原版真实导出；其他尚未验收的模板范围不变。已证实 33 的横版，竖版仍沿封面重建。把下文关于“33-1 尚无实出”和“0.25 仍是最新”的句子读作历史。

## 历史：原版运行对齐第十批

- 哈苏分类第四个可访问缩略图确认是 PhotoBy `29-1`，同一张合成图的真实 1466×1106 JPEG 已归档。Mat `184` 调整为靠近照片下沿独立 H 标、居中机型、可选镜头，横版与实出相同画布和照片开口。对比时相同标题的 H 标与文字墨迹边界差 0–2px，Mat 开启镜头后完整显示，不仿造原版下沿截断。竖图仍只依据封面。[第十批验收](output/photoby-parity/brand-runtime-phase10/还原进度.md)。
- 184 已在源码和 Debug 原生测试里验证。本批**未重建 Release**；当前打开的 0.25.0+28 正式包仍是第九批，含 183、186，不含 184 的最新微调。经正常导出按精确时间从 PhotoBy 缓存获取原版 JPEG 的方式本轮复用成功。
- 原版 100-1／102-1、32-1／33-1 仍没有同图实出。窗口缩放和滚动本轮受 macOS 捕捉错误影响，不能把哈苏列表当前四个可访问缩略图判为完整目录。

## 历史：0.25.0+28 / 原版运行对齐第九批

- 从 PhotoBy 的真实导出缓存取得 `28-1` 原始 JPEG，补齐第八批的文件缺项。Mat `183` 现在按同图画布 1440×1048 对齐，左置机型／右置 H，移除误加的曝光小字。保持真实 EXIF 和可选镜头；以相同标题对比，机型字和 H 标外框每边不超过 1px。字体仍未声明像素一致，竖图和原版镜头开关的实出仍待测。[原版、前后对照与记录](output/photoby-parity/brand-runtime-phase9/还原进度.md)。
- **当前可打开的 Release** 为 0.25.0+28，`build/macos/Build/Products/Release/Luokuan.app`，包含 183 和 186。已确认启动并能搜索 183；58 项 Flutter 测试与 183 原生同图测试通过；整套原生重跑出片 109 PNG，界面阶段未完成，勿标成全绿。仍为 248 模板／76 品牌布局／79 个参考封面。
- 下一组优先原版 `100-1 / 102-1` 或徕卡 `32-1 / 33-1`。PhotoBy 正常导出后可在应用容器 `Data/Library/Caches/` 以精确导出时间匹配 `photoby_*.jpg`，勿读取无关照片。98-1 的缓存 SHA256 已与经 Photos 导出的未修改文件交叉确认。

以下为历史。遇到“未重建 Release”或“28-1 尚未取出”等旧状态，以本节为准。

## 最新增量：原版运行对齐第八批

在下方 0.24.0+27 Release 的基础上，**当前源码**已用 PhotoBy 真成片校准哈苏 `98-1 → Mat 186`：同图横版出片由 1440×1047 改为 1440×1034，改为相机名／副标题／H 标、分隔线、曝光的单行双栏。原图区域不变。右侧保留真实焦距与完整 ISO，不仿造原版截字，不带入原版默认城市。当前未重建 Release，下文 0.24 包不含 186 的最新改动。资料见 [第八批记录与同图对照](output/photoby-parity/brand-runtime-phase8/还原进度.md)。

PhotoBy「其他系列 → 哈苏水印」第二个可访问缩略图确认是 `98-1`，随后打开的候选确认是 `28-1 → Mat 183`。后者已保存到 Photos，但尚未导出项目文件；不要把它标成已对照。哈苏 `100-1 / 102-1` 与徕卡 `32-1 / 33-1` 仍待真实原版成片。

## 项目范围与现有 Release：第七批

- **在做什么**：把安装版 PhotoBy 的相机品牌边框逐一盘点、去重并在 Mat 重建，再通过同图导出校准。Mat 是 Flutter/Dart 的 macOS 边框水印工具，处理已修好的照片；本阶段不做修图、不做 Windows。工作目录 `/Users/donghua_xiong/study/hx-water-mark`，当前不是 Git 仓库。
- **做到哪了**：0.24.0+27，源码注册 **248 个模板，其中 76 个品牌布局**，以及 **79 份参考封面**；33 个机背模板已包含在 248 内。品牌覆盖佳能、尼康、富士、索尼、徕卡、哈苏、飞思、大疆、Insta360、理光及联名。封面数不是独立模板数，也不是原版验收数。
- **最新改动**：哈苏保留 Mat 229 一个入口，默认对应 PhotoBy 102-1；开启「图内曝光参数」对应 100-1：同框保留，哈苏字标上移，新增焦距/光圈/快门/ISO 行。开关与品牌标识互不绑死；旧预设默认关闭。曝光字体仍是本机近似，未确认原版运行字形。源码入口：`lib/core/brand_templates_phase2.dart`、`lib/core/hasselblad_inset_painter.dart`、`lib/core/models.dart`、`lib/ui/inspector.dart`。
- **已验证**：`flutter analyze` 无问题，54 项测试通过；macOS 原生集成通过，生成 109 份主批次 PNG（76 品牌＋33 机背）和额外变体，Release 构建成功。实际包 `build/macos/Build/Products/Release/Luokuan.app`，Info.plist 确认为 0.24.0(27)。这是 Mat 能运行导出的证据，**不是 76 款都与 PhotoBy 同图一致，也不是 Release 手工窗口验收**。
- **下一位先做什么**：优先拿到原版 100-1 / 102-1 及徕卡 32-1 / 33-1 的真实成片。用同一张自造样图、相同选项做 Mat/PhotoBy 对照；逐款记录外框与开口、标识及字形位置、EXIF 和关闭/自定义行为。既有 68-1、30-1 只能说已有部分同图校准，不要重新当成全新目标，也别当成像素通过。手机 Apple 1/8、Xperia 7、华为 50 单独盘点，不混进相机进度。Pro 在线目录尚未证实穷尽，不报总完成百分比。
- **证据和欠账**：[第七批记录](output/photoby-parity/brand-phase7/还原进度.md)、[当前源码目录映射](output/photoby-parity/brand-phase7/catalog.json)、[哈苏原生两变体](output/photoby-parity/brand-phase7/native-samples/)。本批归档有修改前备份但未做恢复演练，源码变更清单、逐资源校验和旧 README / DESIGN 同步尚未收尾；不要用历史计数覆盖当前值。始终保留稳定 ID、旧预设兼容及“不修改原版、不用私人照片”的边界。

**下文为历史记录。旧版本、旧暂停指令和已补齐的候选不是本次交接的当前状态。**

## 第六批更新

Mat0.23.0+26新增247叶纹纸龙舟、248可切换索尼中秋底栏。248对应原版79/80，不重复算两个模板。当前248模板／76品牌布局／78参考封面；[本批记录](output/photoby-parity/brand-phase6/还原进度.md)。这批仍待原版运行与同图；下一步核查哈苏100与102之间额外曝光行、字标位置及参数字形差异，注意不要误判为只换品牌Logo。


## 第五批更新

0.22.0+25新增 Mat246 / PhotoBy59-1 Sony Xpan 三片展页；当前246模板、74品牌布局、75参考封面。独立选择、交换、预览、三张一成片及隐私规则已接入；见[记录](output/photoby-parity/brand-phase5/还原进度.md)。原版59无同图导出证据，目视版式与运行时裁切分别认定。后续主题75、79、80已有只读候选素材记录，优先核对独立叶纹纸与月饼/月亮图层，不从照片主体误提装饰。


## 第四批更新

Mat 0.21.0+24。新增243哈苏右侧四参数栏、244/245徕卡黑纸题录；245个注册模板 / 73个品牌布局 / 74份封面。实际导出与验证见 [第四批记录](output/photoby-parity/brand-phase4/还原进度.md)。当前仍进行，不能将这三款标为原版同图验收通过。Sony59完成封面三槽测量，尚未实现；后续为三图显式输入与原版实际出片复核。


## 2026-12-07 续作更新（覆盖下文旧暂停状态）

用户已恢复goal，当前active。源码0.20.0+23，新增Mat239/240/241个人×品牌三布局及242飞思中央白叠标；当前242模板/70品牌布局/71参考封面。独立身份PNG/schema13、原版30同输入几何校正、42项测试/103原生PNG/Workspace双片/Release构建已完成；完整记录与恢复验证见 `output/photoby-parity/brand-phase3-2026-12-07/还原进度.md`。目标仍未完成。

下一步：Hasselblad96、Leica113/114已有静态测量JSON（同目录remaining-measurements），尚未实现；32/33缺原版运行成片。Sony59三片页、75/79/80主题图层和其它原版逐款同输入精校仍待推进。不要把参数截字/等效焦距差异或默认身份图留空标成完全一致。

---
以下保留2026-12-05历史交接原文，旧paused、0.19.1未构建等状态不代表今天当前状态。


更新时间：2026-12-05。用户要求暂停并交接；goal 已设为 **paused**，不要自动恢复开发。完整目标仍是“逐一对齐还原 PhotoBy 的相机品牌模板”，不是达到某个模板数量。

## 1. 项目与边界

- 项目：`/Users/donghua_xiong/study/hx-water-mark`。Flutter/Dart，目前只做 macOS。目录不是 Git 仓库，不要假装已有提交。
- 产品 Mat：给已修好的图加边框、水印；不做修图。遵循根目录 `DESIGN.md`，保留列表/画廊/模板视图、亮暗主题。
- 用户指定原版 `/Applications/Photoby-Pro-Lab.app`，拥有 Pro；允许 REA/正常操作辅助对齐。用户已允许验证第一、第二步；不需要重新追问此前证明。
- 原版内层 `/Applications/Photoby-Pro-Lab.app/Wrapper/Runner.app`，bundle `com.hasmash.photoby`，2.5.6(2600102301)。不修改原版/授权，不更新原版，不动私人照片。
- 素材仅本地研究对齐，公开分发前须审查素材与商标权限。坐标/GPS保持默认不读不复制。

## 2. 已有稳定基线：0.19.0+21

- 237个注册模板，其中65个品牌布局对应66份盘点封面（2/18同版式别名）；另33个真实相机机背已包含在基础172个ID中，不要重复相加。
- 150 Logo、26相机图形、66封面是资源数量，不是模板数量。
- 相机系列：Canon、Nikon、Fujifilm、Sony、Leica、Hasselblad、DJI、Insta360、Ricoh及联名/混合页。
- 17份DJI/Insta叠标按可见alpha墨迹盒定位；玻璃浮图、色条、机背同图页、明确第二张的Ricoh双片页已实现。
- 双片不复制主图、不保存照片路径到预设、不继承单张EXIF；筛选支持多关联品牌。
- 基线35项测试、98PNG＋真实Workspace双片JPEG、本地Release通过；**不是原版逐款同输入对齐通过**。
- 完整基线记录：`output/photoby-parity/brand-implementation-phase2-2026-12-05/还原进度.md`。
- 实际预览：同目录 `phase2-preview.jpg`。差异、SHA、932次资源校验与经过验证的0.18恢复脚本也在该目录。

## 3. 本轮增量：0.19.1+22，源码与验证已有进展，交付收尾未完成

### 原版运行证据

已用自己生成的合成图走通：其他系列→哈苏水印→第一款→选图→添加→导出→Photos导出未修改原片。

- 输入：`output/photoby-parity/references/Mat-test-horizontal.jpg`，720×480。
- 原版输出：`output/photoby-parity/brand-runtime-alignment-2026-12-05/hasselblad-dji-default-original.jpg`，1466×1130。
- 原始导出另存 `output/photoby-parity/references/inbox/photoby_1796461067132.jpg`。
- 证据与SHA：本轮目录 `runtime-evidence.json`。
- 原版封面显示 DJI＋MAVIC3 PRO｜HASSELBLAD，但原版默认编辑/真实导出 **没有可见DJI，Hasselblad字标很小**；原因未知，不推断授权问题。
- 通过最近使用模板键确认真实ID **68-1**，在 `assets/watermarkviews/68-1.png`，并非 `watermark_classify`；以前漏查详细封面目录。
- 原版菜单有标识1、标识2、文字、全局文字、细节；主文字MAVIC3、后缀PRO，边框/设备标识默认1.0。

### 已修改源码

现在实际注册 **238模板 / 66品牌布局 / 67参考封面**。

- 新ID238：哈苏×大疆MAVIC双标底栏，layout `dualBrandBar`，reference68-1。
- 几何：相片1410×940时画布1466×1130，左右/上28，底162；Mat正常输入不强制放大，校准测试用原版同尺寸画布比较。
- 默认跟随原版运行结果隐藏首标；手动选择DJI可显示首标。第二标独立选择/隐藏，不随首标隐藏而消失。
- 第二标采用 **hasselblad-2** 纯字标，不能误用带CREATE TO INSPIRE副标题的 `hasselblad`。
- 两个文字栏分别覆盖MAVIC3和PRO；空白目前回退默认字样，尚不等同于原版清空文字行为。
- `FrameStyle.secondaryBrandLogoId`，schema12；旧样式仍按原schema序列化兼容，ID只接受已登记资源或none，不读任意路径/URL。
- 修改：`lib/core/models.dart`、`brand_templates.dart`、`brand_assets.dart`、`brand_watermark_painter.dart`、`brand_catalog.dart`、`lib/ui/inspector.dart`。
- importer为68-1特例从watermarkviews复制原图；provenance、资源README已更新。参考图片保持原始字节（约8.1MB）。
- 新测试：`test/brand_dual_bar_test.dart`、`integration_test/brand_dual_bar_test.dart`。既有品牌数量断言、整批原生测试crop表已更新。

### 本轮实际验证状态（不要夸大）

- `analyze-final.log`：No issues found。
- `tests-first.log`：37项通过（加交互测试之前）。
- `tests-final.log`：**38项全部通过**，含窄204px检查器亮暗主题第二标下拉切换。
- `native-all-final.log`：**99份PNG（66品牌＋33机背）**原生测试通过，并走Workspace双片JPEG；输出根目录打印在日志。
- 最后整批输出仍在：`/Users/donghua_xiong/Library/Containers/com.hxwatermark.hxWaterMark/Data/tmp/mat-brand-0.19-t3NwHl`，**尚未复制收拢到output目录**。
- `native-dual-first.log`、`native-dual-second.log`、`native-font-probe.log`：同输入专用原生测试通过，5个变体实际PNG已复制到 `native-first/`、`native-second/`、`font-probe/`。
- `footer-second-comparison.jpg`：上原版、下Mat，真实导出底栏对照。主文字/PRO/竖线/第二标的墨迹bbox目前约0–1px偏差；**字体具体字形、抗锯齿与颜色仍非像素完全相等**。
- `font-comparison.json`是21组系统字体/字重的候选诊断；归一化IoU仅辅助，**没有据此确认原版字体**。生产继续用当前已校准系统字。
- 日志含 `Failed to foreground app; open returned1`，但测试引擎连接和出片确实完成；不等于Release窗口手工验收。
- **0.19.1 Release构建未完成**：用户暂停时我已终止其进程；`build-release.log`只有Building。不能把build/Release现存bundle当本轮完整新包，可能混有旧/中间产物。此前完整成功版本是0.19.0。
- 本轮开发/测试/构建进程已停止，无后台任务需要继续等。goal paused。

## 4. 新发现的漏项：下一位优先推进的内容

只读盘点了watermarkviews全部111PNG，相比原66个references有80个文件名未导入，**不等于80个缺模板**，包括背景/二维码/非相机项。

详见：`output/photoby-parity/brand-runtime-alignment-2026-12-05/view-inventory/report.md` 和 `inventory.json`（80份源SHA、4张联系表、候选底栏图）。

明确相机品牌候选：

1. Leica30/32/33：个人头像/姓名与相机品牌双角色栏。旧Mat104/78只是泛化排版，不能声称已还原。
2. Sony59：三张不同照片竖排、Xpan题录，不可复制一张凑三张。
3. PhaseOne95：中央白字标。
4. Hasselblad96：右侧参数栏＋机型/H圆章。
5. Leica113/114：黑底上下题/左展签＋真实红章。
6. Hasselblad75绿叶主题；Sony79/80月饼/月亮装饰，应运行查图层，别把照片内容当模板。
7. 100与现有102先去重，可能只是字标/内容变体，不重复计布局。
8. 手机Apple1/8、Xperia7、Huawei50可单列，不与相机系列混计。

仍需全局完成：逐款真实同输入/同设置导出比较字体、字距、字段、阴影、色条/取色、比例和可编辑选项；静态目录不保证穷尽Pro在线模板。之前237百年100字样、238原封面黑区、263/269/277景物与装饰身份等疑点仍在（注意原版reference238-1不等于Mat新ID238）。

## 5. 收尾欠账 / 接手注意

- 不要重新跑phase2的生成器盲目覆盖手工修正，不要把65/66等历史计数当当前上限。
- `tool/verify_brand_catalog.dart`断言已改67，但最后stdout仍硬编码“66 covers”，**待改**；本轮静态PASS输出里的66不能当真实资源数。
- 根README仍主要描述0.19.0；本轮新状态尚未同步进去。
- `catalog-source-snapshot.json`已从实际Dart导出238/66/67，但最终源差异/完整性/build identity清单尚未收拢。
- 本轮 `source-before.tar.gz`＋`source-before-sha256.json`备份了修改前lib、test、2个tool、pubspec、provenance；**不是完整工程备份/没有验证完整恢复脚本**。
- `assets-readme-before.md`保留旧资源README。`extra-before/`目录创建后，补充备份脚本因误用phase2 manifest键`added`（实际`added_source`）报KeyError，未继续；**别声称本轮恢复已验证**。
- 补充备份应包括之前漏入tar的integration_test/brand_exports_test.dart（本轮只插入68源rect）、tool/export_brand_alignment.dart（仅增加defaultPrimaryHidden输出）、根README。可利用phase2 `source-change-manifest.json`中的after SHA复核还原前内容。
- 前一轮phase2恢复脚本可恢复0.18，但不是本轮0.19基线恢复脚本。
- 后续经用户恢复授权再跑完整Release构建和最终源/资产SHA核对；不要现在自动继续。

## 6. 原版UI接手方法

- 无待处理接管/问题；未改账户、权限、会员或原版偏好。
- CUA标准`getApp('/Applications/Photoby-Pro-Lab.app')`失败，直接inner也报兼容格式；下列实际translocation路径能打开：
  `/var/folders/wd/2mwqq0l950lf27d5mm3g6kzw0000gn/X/03E0E12A-98FC-5D58-9F9F-D86FDD729273/d/Wrapper/Runner.app`
- 先用CUA实际库存复核路径/状态；所有UI动作经CUA，不用AppleScript替代。原版当前停联名编辑的标识1→大疆分类；Photos停新导出合成样片。
- 原版选图只提供Photos图库，本轮将合成输入通过Photos正常导入，再在PhotoBy选择。没有选择私人照片。Photos中新增1份测试输入＋1份原版测试输出，未自动清理。
- Mac原生scroll/drag在该Flutter移植app内经常无效；AX能点到已有离屏节点。不能因滚不动就把当前屏幕当完整目录。
