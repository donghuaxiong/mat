# PhotoBy 品牌资源与机型布局（本地对齐用）

来源：用户指定已安装的 `/Applications/Photoby-Pro-Lab.app`，边框水印大师 2.5.6（2600102301）。此目录保留用户要求对齐的原包图形，不是 Mat 自行绘制的替代图。品牌及作品权利属于原权利人；导入本地工程不代表取得公开分发许可，正式分发前应确认素材使用权限。

## 内容与边界

- `logos/`：150个标识资源：69个在当前 `logos.json` 的type0/type1登记，6个为已核实本地文件的额外资源，另有 `logos_dji.json` 的68个与 `logos_insta360.json` 的7个子标识。资源文件名不是模板数量或真实机型存在证明。
- `bodies/`：33个机身/机背背景，原包PNG原样复制，未重绘、未去品牌化。
- `thumbnails/`：对应33条机身框的原版缩略图；不是Mat出片截图。
- `silhouettes/`：另26个相机图形标识，不与33条机身布局混算。
- `decorations/`：原版绿叶纹纸、月饼、满月，及由75-1独立装饰区域与绿叶底纸差分得到的龙舟透明蒙版。独立图片非模板数量；派生项记录两个原始SHA及生成SHA，不将派生文件误称原始资源。
- `references/`：78个本轮已核实的原版分类/详细封面，仅用于无照片模板浏览缩略图（30/32/33/59/68/75/79/80/95/96/113/114来自watermarkviews；仅已有运行证据的款式视为经过运行核对），**不得当作用户照片的渲染结果**。
- `provenance.json`：每个文件的原路径、源名、来源配置/行号、目标安全英文路径、原始SHA256与字节大小，及原配置、二进制SHA256。
- `lib/core/brand_catalog.dart`：独立Dart目录，保留品牌、Logo资源、33条机身原始wm/img坐标。照片开口相对于机身应使用 `(imgX-wmX)/wmWidth` 与 `(imgY-wmY)/wmHeight`。

DJI子标识ID为 `dji-logo-N`（源序号1–69中缺32，共68条），Insta360为 `insta360-211` 至 `insta360-217`。Insta360源配置最后两条source id同为6，目录按sourceName分别保留，不丢失后者。它们是组合图形资源，不等于78个新增模板。品牌默认标识仍使用通用 `dji` / `insta360` 第一项。

额外资源为 `Hasselblad8`、`hasselblad2.0_golden`、`Z9`、`XT5`、`gfx100s3`、`GR5`；这些只有资源存在证据，不声称原版当前UI已全部启用，尤其不从后两者文件名推断真实新产品。

## 复现与验证

在项目根目录执行：

```sh
python3 tool/import_photoby_brand_assets.py  # 主题蒙版需 Pillow
dart format lib/core/brand_catalog.dart
dart analyze lib/core/brand_catalog.dart tool/verify_brand_catalog.dart
dart tool/verify_brand_catalog.dart
```

导入脚本不联网、不修改原版。它先核验固定原配置SHA256；若目标图片已存在且字节不同，立即拒绝覆盖。已生成目录和源码可重复生成；不要手改生成的catalog，修改生成器后再重建。

独立验证检查资源路径、150个Logo唯一ID、品牌关联、33个机身开口范围、26个轮廓、78个参考封面、搜索，以及20个EXIF品牌建议案例。品牌识别只是建议：已识别Make优先，未知值返回null，不静默改用户选中的标识。本目录资源接入和静态检查不等于模板渲染、导出或与原版逐款同图一致验收。
