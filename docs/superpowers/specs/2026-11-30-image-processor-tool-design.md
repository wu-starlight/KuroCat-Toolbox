# KuroCat 图片处理工具设计文档（Squoosh 风格 · Rust 共享引擎 + macOS Apple Silicon 首版）

- 日期：2026-11-30
- 状态：已完成评审自检，待最终批准
- 首版交付范围：跨平台 `shared/image-core` Rust 静态库引擎（C ABI）+ macOS Apple Silicon（`arm64`）原生工具与 `Tools` 框架泛化；Intel Mac（`x86_64`）不提供此能力且保持 Universal 构建兼容；Windows / Linux 后续直接链接同一 `shared/image-core` 静态库并补齐原生窗口壳
- 关联文档：[docs/PRODUCT_PROGRESS.md](../../PRODUCT_PROGRESS.md)、[docs/tools-module.md](../../tools-module.md)、[docs/superpowers/specs/2026-11-30-tools-module-design.md](2026-11-30-tools-module-design.md)、[THIRD_PARTY_NOTICES.md](../../../THIRD_PARTY_NOTICES.md)

---

## 1. 背景与意图（Intent & Why）

KuroCat 的 `Tools` 模块目前仅内置了 `fileMenu`（SuperMenu 快捷文件菜单）。用户希望在小猫悬停工具栏中新增一个**图片处理工具按钮**，用于解决日常高频的轻量图片处理需求：

- **格式互转**（例如截图 PNG 转轻量 JPEG / HEIC，或常见格式互转）；
- **高质量图片压缩瘦身**（Squoosh 同款 MozJPEG 压缩、OxiPNG 无损深度优化，以及 Squoosh 风格 PNG 调色板量化压缩）；
- **调整尺寸**（按像素 / 百分比 / 最大边缩放，兼顾照片与像素画）。

体验上参考 [GoogleChromeLabs/squoosh](https://github.com/GoogleChromeLabs/squoosh)（Apache-2.0），采用**单图所见即所得精调 + 多图批量套用**：处理单张图时能拖动分屏滑块直观对比真实压缩前后画质与实时体积变化；一次拖入多张图时，可在单图上调好参数后一键应用到全部图片并批量导出。

技术选型上，用户明确偏好**直接使用成熟开源算法库而非自研核心算法**，接受引入 Rust 构建链，并明确**不为 Intel 老款 Mac（`x86_64`）提供此工具能力**。因此本设计采用**「跨平台 Rust 静态库引擎（`shared/image-core` → C ABI）+ 各端原生桌面窗口壳」**架构：
- 核心编解码与算法 100% 复用业界成熟、MIT / Apache-2.0 / BSD 合规的 Rust 生态（`mozjpeg`、`oxipng`、`exoquant`、`fast_image_resize`、`image`），严格避开 GPLv3 的 `libimagequant`；
- 三端（macOS / Windows / Linux）未来共享同一份静态库，编解码结果逐字节一致，同时彻底避开 WebView 在 Win7 与 Linux `glibc 2.28`（统信 UOS / 银河麒麟）上的依赖灾难；
- macOS Universal 包仅在 `arm64`（Apple Silicon）切片中编入并启用此工具，`x86_64`（Intel）切片不链接 Rust 静态库，免去本机与 CI 额外安装 `x86_64-apple-darwin` 交叉目标，同时保持 `KuroCat.app` 对 Intel Mac 的正常启动兼容。

---

## 2. 目标、非目标与反目标（Goals, Non-Goals, Anti-Goals）

### Goals（必须达成）

1. **无缝接入 Tools 框架与 `arm64` 门控**：
   - 新增内置工具类型 `type: "imageProcessor"`，实现 `KuroTool` / `KuroToolType` 并注册至 `ToolRegistry`，使用现有图标键 `"image"`（SF Symbol `photo`）。
   - **Apple Silicon (`arm64`) 专属启用**：`KuroCat.app` 继续产出 Universal（`arm64 + x86_64`）包；在 `arm64` 上编译链接 `libkuro_image.a` 并启用全部能力，在 `x86_64` 上不生成默认配置、不注册工具、不展示按钮、不注册快捷键，且遇到用户同步过来的 `type: "imageProcessor"` JSON 时静默跳过不报红错。
   - 在 `arm64` 上首次启动或老用户升级时，自动一次性生成默认配置 `~/Library/Application Support/KuroCat/tools/image-processor.json`（用户后续删除或隐藏不再强制重建）。
   - 支持点击悬停按钮、全局快捷键、菜单栏「🧰 工具」入口，以及**直接把图片文件拖放到悬停栏的图片按钮上**四种唤起方式。
2. **Tools 框架泛化**：
   - 解除 `ToolRailController`、`AppDelegate` 与设置第 4 页对 `FileMenuTool` 的硬编码假设：右键菜单、Toast 回调、拖放接收、菜单栏子菜单与设置页均按工具类型动态适配。
   - 设置窗口第 4 页从「SuperMenu」升级为通用的「工具 / Tools / Инструменты」，顶部切换所有已加载工具，公共区管理「启用」与「全局快捷键」，下方展示各工具专属设置。
3. **跨平台 Rust 静态库引擎（`shared/image-core`）**：
   - 使用业界成熟开源 crate（全部 MIT / Apache-2.0 / BSD，无 GPLv3）：
     - **`mozjpeg`**（BSD/IJG，关闭 `nasm_simd` 走纯 C 编译，免装 `nasm`）：Squoosh 同款 JPEG 极限压缩（progressive + trellis 量化）；
     - **`oxipng`**（MIT）：Squoosh 同款 PNG 无损深度优化；
     - **`exoquant`**（MIT）：支持 Alpha 半透明通道的高画质 PNG 调色板量化 + 抖动（合规替代 GPLv3 的 `libimagequant`）；
     - **`fast_image_resize`**（MIT / Apache-2.0）：SIMD 加速 `Lanczos3` / `Catmull-Rom` / `Bilinear` / `Nearest` 缩放，正确处理预乘 Alpha；
     - **`image`**（MIT / Apache-2.0）：通用图像编解码（PNG / JPEG / GIF / TIFF / BMP / ICO 等）与元数据剥离的干净编码。
   - 暴露极简、无异常跨界的纯 C ABI（`shared/image-core/include/kuro_image.h`），供 macOS Swift 直接桥接、供未来 Windows / Linux C++ 直接链接。
   - 覆盖 `cargo test` 单元与集成测试（缩放、MozJPEG、OxiPNG、ExoQuant PNG-8 调色板量化、背景合成、尺寸计算与安全命名）。
4. **Squoosh 风格单图精调 + 批量套用（macOS 原生窗口）**：
   - 独立可调大小的轻量原生窗口（默认 `880×580`，最小 `720×480`），延续 KuroCat 极简设置 UI 风格。
   - 支持窗口拖放、按钮拖放、文件选择器、`⌘V` 粘贴剪贴板图片/文件路径。
   - **真压缩分屏对比画布**：左侧原图、右侧由**实际编码后字节再解码**得到的压缩图，支持拖动分屏线、缩放（滚轮/按钮/适应窗口/1:1）、平移与透明棋盘格底纹；底部实时显示前后格式、尺寸、文件大小与增减百分比。
   - **格式与参数控制**：
     - 输出格式：**JPEG（MozJPEG）**、**PNG（OxiPNG 无损 / ExoQuant 调色板量化 + OxiPNG 二次压缩）**、**HEIC**（macOS `ImageIO`）、**TIFF**、**BMP**、**GIF**，以及在 macOS 13+ 运行时自动启用的 **AVIF**（macOS `ImageIO`）。
     - 质量滑块（JPEG / HEIC / AVIF：`1–100`）；PNG 模式提供「无损优化级别（快速 / 标准 / 极限）」与「减少调色板（PNG-8：颜色数 `256/128/64/32/16` + 抖动开关）」。
     - 显式三模式调整尺寸（**像素 / 百分比 / 最大边**）+ 锁定纵横比 + 「不放大原图」开关 + 采样算法（`Lanczos3` / `Catmull-Rom` / `Bilinear` / `Nearest`）。
     - 不透明格式背景填充色（白 / 黑 / 自定义）；与 Squoosh 一致，导出时统一自动归正方向并剥离 EXIF / GPS 等元数据（同时保留正确的 sRGB 色彩表现，最大化压缩率与隐私保护）。
   - **批量队列**：加载 ≥2 张图片时自动展开底部缩略图队列条，点击任意一张切换主画布实时预览，支持追加/移除/清空，并支持一键「全部应用并导出（N 张）」（后台受控并发、进度条、可取消、完成汇总与 Finder 定位）。
5. **导出安全、三语、开源合规与回归测试**：
   - 默认**绝不静默覆盖原文件**。
   - 所有新增 UI、提示与错误信息完整覆盖 **简体中文 / English / Русский** 三语。
   - 全部引入的第三方 Rust crate 版权与协议信息完整登记至 [THIRD_PARTY_NOTICES.md](../../../THIRD_PARTY_NOTICES.md)。

### Non-Goals（本期不做）

- **不支持 Intel 老款 Mac（`x86_64`）的图片处理功能**（用户明确决定忽略 Intel Mac；`KuroCat.app` 主体仍正常为 Intel 提供桌宠与 SuperMenu）。
- **不要求 WebP 编码输出**（用户已确认非必需；macOS 11+ 通过 `ImageIO` 原生支持 WebP **输入解码**转为其他格式；Rust 侧后续若需要加 `webp` crate 仅需少量增量）。
- **本期不实现 Windows / Linux 原生 UI 窗口**（但 `shared/image-core` Rust 引擎、C ABI 与 `tools/*.json` 协议按三端通用标准设计，并在 `docs/PRODUCT_PROGRESS.md` 记录 Win/Linux 窗口移植待办）。
- **不做动图多帧处理**（GIF / APNG / HEICS 输入只处理首帧，并在界面显式提示「动图仅处理首帧」）。
- **不做原图 EXIF / GPS / IPTC 元数据保留**：与 Squoosh 行为一致，所有导出格式统一剥离元数据（像素在解码时已按原 EXIF Orientation 归正为直立），以获得更小体积并保护隐私。
- **不做非压缩类修图功能**：裁剪、旋转/翻转、滤镜调色、水印、AI 抠图/超分。
- **不做目录监听自动批处理或 CLI 命令行模式**。

### Anti-Goals（做了就算失败）

- **绝不引入 GPLv3 / LGPL 传染性依赖**（严禁引入 `libimagequant` / `imagequant` crate）。
- **绝不破坏 Intel Mac（`x86_64`）Universal 包的编译与启动**：`x86_64` 切片绝不能引用 `kuro_image` C 符号或链接 `arm64` 静态库。
- **绝不静默覆盖用户原始图片**：默认策略必须保留原文件（改扩展名、加后缀或冲突自动编号 `_1` / `_2`）。
- **绝不引入 WebKit / WebView 或 Electron**，避免内存常驻暴涨与跨端系统组件依赖问题。
- **绝不在窗口关闭后残留大位图内存**，也不在主线程或 `AppDelegate.renderTick()` 中执行编解码或磁盘 IO。
- **绝不新增敏感系统权限或网络请求**（图片处理 100% 本地离线；Cargo 依赖仅在开发/CI 编译期拉取，运行期零联网）。
- **绝不破坏 [docs/PRODUCT_PROGRESS.md](../../PRODUCT_PROGRESS.md) 中的任何产品红线**。

---

## 3. 约束条件（Constraints）

1. **macOS 构建体系（[build.sh](../../../build.sh) & [.github/workflows/build.yml](../../../.github/workflows/build.yml)）**：
   - `KuroCat.app` 仍通过 `build.sh` 输出 macOS 11.0+ Universal（`arm64 + x86_64`）二进制：
     - **`arm64` 切片**：先执行 `MACOSX_DEPLOYMENT_TARGET=11.0 cargo build --manifest-path shared/image-core/Cargo.toml --release --target aarch64-apple-darwin` 生成 `libkuro_image.a`；随后 `swiftc` 带 `-DKURO_HAS_IMAGE_CORE -import-objc-header "$ROOT/shared/image-core/include/kuro_image.h"` 编译并链接 `libkuro_image.a` + `-framework ImageIO -framework UniformTypeIdentifiers`。
     - **`x86_64` 切片**：**不调用 Cargo、不传 `-DKURO_HAS_IMAGE_CORE`、不传 `-import-objc-header`、不链接 `libkuro_image.a`**，源码中所有 FFI 与注册点均通过 `#if arch(arm64) && KURO_HAS_IMAGE_CORE` 编译期隔离。
   - **CI 兼容（`build-macos`）**：GitHub Actions `macos-latest` 运行在 Apple Silicon 上，需确保已配置 Rust（`dtolnay/rust-toolchain` 或 runner 预装 `cargo` + `aarch64-apple-darwin` target）并缓存 `shared/image-core/target`；`build-windows` 与 `build-linux` 在本期不启用图片工具，构建脚本完全不受影响。
   - **本地调试快捷开关**：`build.sh` 支持环境变量（如 `KUROCAT_ARCH_ONLY=arm64`）跳过 `x86_64` 切片加速本地迭代，默认仍输出完整 Universal 包。
2. **Rust 静态库体积与部署目标**：
   - `shared/image-core/Cargo.toml` 的 `[profile.release]` 启用 `opt-level = "s"`（或 `"z"` 视性能实测）、`lto = true`、`codegen-units = 1`、`panic = "abort"`、`strip = "symbols"`，控制二进制增量在合理范围（目标约 1.5–3 MB）并防止 panic 跨越 FFI 边界。
   - 所有 `extern "C"` 入口统一用 `std::panic::catch_unwind`（或避免 panic 的 `Result` 路径）+ `panic = "abort"` 双重兜底，绝不让未定义行为穿透至 Swift。
   - `mozjpeg-sys` 必须配置 `default-features = false`（禁用 `nasm_simd`），通过纯 C 编译免除 `nasm` 工具依赖；`oxipng` 禁用不必要的 CLI/并行默认开销或仅启用库模式核心压缩（按需保留多线程加速）。
3. **macOS 11.0 API 兼容**：
   - Swift/AppKit 避免使用仅 macOS 12+ 可用的 API；AVIF 编码能力通过运行时查询 `CGImageDestinationCopyTypeIdentifiers()` 动态探测。
4. **Tools 模块既有约定（[docs/tools-module.md](../../tools-module.md)）**：
   - `~/Library/Application Support/KuroCat/tools/*.json` 保持用户只读；界面修改的偏好保存在 `UserDefaults`（`ToolPreferences`）。
   - 全局快捷键沿用 `HotKeyManager`；OBS 模式、全屏自动隐藏、猫隐藏、完全穿透（未按 `⌥`）期间 rail 隐藏行为不变。
5. **多语言**：
   - 所有新增界面文案、按钮、菜单、提示和报错统一走 `L(zh, en, ru)` / `tr(zh, en, ru)`。

---

## 4. 方案对比与决策（Approaches）

在确定当前方案前，系统评估了以下路线：

| 路线 | 内容 | 权衡 | 结论 |
|---|---|---|---|
| **离线 Web 工具 + 浏览器打开** | 类 Squoosh 前端 + WASM，三端点击按钮用浏览器打开（需本地 `127.0.0.1` 静态服务） | UI 与算法三端一份代码，但跳出桌面原生生态、无法把文件拖到工具按钮无缝进窗、需维护本地 HTTP 服务 | 未选 |
| **内嵌 WebView** | `WKWebView` / WebView2 / `webkit2gtk` | 常驻内存暴涨 60–120 MB，且 Win7 缺 WebView2、Linux `glibc 2.28` 下 `webkit2gtk` 依赖断裂 | 放弃 |
| **纯自研 C++17 核心引擎 + 原生窗口** | `shared/ImagePipeline.hpp` 手写重采样/量化/PNG-8 + 系统编码 | 零外部依赖、包体最小，但无损 PNG 与 JPEG 压缩极限不如 Squoosh 成熟库，自研算法维护风险更高 | 未选 |
| **单文件 C/C++ 第三方库（`stb` + `ExoQuant` + `LodePNG`）** | `third_party/` 直编经典 C 库 | 免引入 Rust，但缺少 `oxipng` 与 `mozjpeg` 级别的极限压缩 | 未选 |
| **Rust 静态库引擎（`shared/image-core`）+ 原生窗口壳（已选）** | `mozjpeg` + `oxipng` + `exoquant` + `fast_image_resize` + `image` 编成 C ABI 静态库；macOS 仅在 `arm64` 编入，Intel 优雅降级；未来 Win/Linux 直接复用同一 Rust 引擎 | **核心算法零自研、直逼 Squoosh 原版压缩率、100% MIT/Apache-2.0/BSD 合规、三端效果逐字节一致、原生小窗秒开低内存**；代价是引入 Rust 构建链与约 1.5–3 MB 包体增量，且不覆盖 Intel 老款 Mac | **已选（用户确认）** |

> **开源协议合规清单**（实现时必须同步写入 [THIRD_PARTY_NOTICES.md](../../../THIRD_PARTY_NOTICES.md)）：
> - `mozjpeg` / `mozjpeg-sys`：BSD-3-Clause / IJG / Zlib
> - `oxipng`：MIT
> - `exoquant`：MIT
> - `fast_image_resize`：MIT OR Apache-2.0
> - `image`：MIT OR Apache-2.0
> - 以上全部与 KuroCat 主体 MIT 协议兼容，**不含任何 GPL / LGPL 代码**。

---

## 5. 架构与模块划分

### 5.1 新增与修改文件总览

```text
shared/image-core/
├── Cargo.toml                   # Rust staticlib 配置（crate-type = ["staticlib"]，release 体积优化）
├── Cargo.lock                   # 锁定依赖版本，确保本地与 CI 可复现构建
├── include/
│   └── kuro_image.h             # 稳定纯 C ABI 头文件（供 macOS Swift 与未来 Win/Linux C++ 共享）
└── src/
    ├── lib.rs                   # C ABI 导出、错误处理、内存分配/释放与单元测试入口
    ├── resize.rs                # KuroResizeMode 尺寸计算 + fast_image_resize 预乘 Alpha SIMD 缩放
    ├── quantize.rs              # exoquant Alpha 感知调色板量化 + 抖动 → 索引 PNG 编码 + oxipng 二次压缩
    ├── encode.rs                # MozJPEG / OxiPNG / GIF / TIFF / BMP 编码与透明底色合成
    └── naming.rs                # 安全输出文件名生成、扩展名规范化、体积变化百分比统计

Sources/Tools/
├── ToolModel.swift              # 泛化 KuroTool（primaryFolderURL / acceptsFileDrops / onToast）、arm64 一次性播种、扩展 ToolPreferences
├── ToolRailController.swift     # 泛化右键菜单（按工具动态项 + 传 toolID 打开设置）、ToolRailButton 支持文件拖放
├── FileMenuTool.swift           # 适配泛化后的 KuroTool 协议
└── ImageProcessor/
    ├── ImageProcessorTool.swift       # KuroTool / KuroToolType 实现（#if arch(arm64) && KURO_HAS_IMAGE_CORE）、配置解析、窗口管理
    ├── ImageCodecBridge.swift         # macOS ImageIO 解码（EXIF 归正 + sRGB 规范化）+ 调用 kuro_image C ABI + HEIC/AVIF 系统编码
    ├── ImageJobModel.swift            # 队列项模型、参数状态、防抖代数取消、批量导出协调器（纯 Swift 逻辑，arm64/x86_64 均可单测）
    ├── SplitCompareCanvasView.swift   # 原生分屏对比画布（左右真压缩对比、分割手柄、缩放/平移、棋盘格、空态拖放区）
    ├── BatchQueueStripView.swift      # ≥2 张图时展开的底部缩略图队列条（切换预览、移除、追加、清空）
    └── ImageProcessorWindowController.swift # 独立轻量窗口控制器（布局、置顶开关、右侧参数栏、体积对比条、导入/粘贴/单张与批量导出）

tests/
└── tools/
    └── main.swift               # 扩展：imageProcessor JSON 解析、arm64 播种迁移与 x86_64 静默跳过、ToolPreferences、ImageJobModel 状态与端到端编解码测试
```

同步修改：
- [Sources/AppDelegate.swift](../../../Sources/AppDelegate.swift)：按 `#if arch(arm64) && KURO_HAS_IMAGE_CORE` 条件注册 `ImageProcessorTool.self`、泛化 `installToolToastHandlers()` 与 `showSettingsWindow(tab: 3, toolID:)`、更新菜单栏「🧰 工具」子菜单。
- [Sources/OverlayWindow.swift](../../../Sources/OverlayWindow.swift)：将设置第 4 页从「SuperMenu」升级为通用的「工具 / Tools / Инструменты」，支持在所有工具间切换并展示对应类型配置卡片。
- [build.sh](../../../build.sh)、[scripts/check-tools.sh](../../../scripts/check-tools.sh)、[.github/workflows/build.yml](../../../.github/workflows/build.yml)：集成 `shared/image-core` 的 `arm64` 构建与 `cargo test`；新增 `scripts/check-image-core.sh`。
- [THIRD_PARTY_NOTICES.md](../../../THIRD_PARTY_NOTICES.md)、[docs/tools-module.md](../../tools-module.md)、[docs/PRODUCT_PROGRESS.md](../../PRODUCT_PROGRESS.md)：补全开源许可声明、配置文档与 Win/Linux 移植待办。

---

## 6. 核心详细设计

### 6.1 Tools 框架泛化、`arm64` 门控与配置协议

#### 6.1.1 JSON 配置格式（`~/Library/Application Support/KuroCat/tools/image-processor.json`）

```json
{
  "schemaVersion": 1,
  "id": "image-processor",
  "type": "imageProcessor",
  "title": "图片处理",
  "icon": "image",
  "order": 10,
  "enabled": true,
  "config": {
    "defaultFormat": "jpeg",
    "defaultQuality": 80,
    "outputSuffix": "_compressed"
  }
}
```

字段校验规则（全部可选，缺省使用安全默认值）：
- `defaultFormat`：`jpeg` / `png` / `heic` / `tiff` / `bmp` / `gif` / `avif`（大小写不敏感；若在当前系统不可编码如 macOS 11–12 配了 `avif`，运行时温和回退至 `jpeg` 而不报加载错误）。
- `defaultQuality`：整数，钳制到 `1...100`，默认 `80`。
- `outputSuffix`：字符串，默认 `"_compressed"`；清洗掉路径分隔符（`/`、`\`、`..`），最长 32 字符，允许为空字符串。

#### 6.1.2 `arm64` 门控与老用户一次性播种

- **编译与运行门控**：
  - `ToolRegistry` 增加 `registerUnsupportedType(_ typeID: String)`（或在跳过未知类型时识别本平台故意不启用的内置类型 `imageProcessor`）：在 Intel Mac（`x86_64`）上，若用户目录里存在 `type: "imageProcessor"` 的 JSON，直接静默跳过，**不产生 `ToolLoadIssue` 红错**；同时 `ToolConfigLoader` 不为 `x86_64` 播种 `image-processor.json`。
- **Apple Silicon (`arm64`) 播种规则**：
  - 全新安装（`tools/` 为空）：同时生成 `quick-access.json`（`order: 0`）与 `image-processor.json`（`order: 10`），并置位 `UserDefaults` 标记 `KuroCat.Tools.SeededImageProcessorV1 = true`。
  - 老用户升级（`tools/` 非空且 `SeededImageProcessorV1 == false`）：若目录中尚无 `image-processor.json` 且尚未存在任意 `type == "imageProcessor"` 工具，则自动生成一次 `image-processor.json`，并立即置位 `SeededImageProcessorV1 = true`。此后用户删除或隐藏均不再重建。

#### 6.1.3 `KuroTool` 协议泛化与按钮拖放

在 [ToolModel.swift](../../../Sources/Tools/ToolModel.swift) 中扩展 `KuroTool`（全部新增成员提供默认实现，零破坏性）：

```swift
protocol KuroTool: AnyObject {
    var id: String { get }
    var title: String { get }
    var iconKey: String { get }
    var order: Int { get }
    var isEnabled: Bool { get }
    var onToast: ((String) -> Void)? { get set }

    /// 工具右键菜单中「打开配置文件夹」对应的目录（仅适用目录类工具，nil 时不展示）
    var primaryFolderURL: URL? { get }
    /// 工具按钮是否接受 Finder 文件拖放
    var acceptsFileDrops: Bool { get }

    func activate(from anchor: ToolAnchor)
    func handleDroppedFiles(_ urls: [URL], from anchor: ToolAnchor)
}
```

- `ToolRailController` 右键菜单：
  - `tool.primaryFolderURL != nil` 时展示「打开配置文件夹」；
  - 始终展示「设置…」（触发 `onOpenSettings?(tool.id)`，打开设置第 4 页并自动选中该工具）；
  - 分割线 +「隐藏」。
- `ToolRailButton` 文件拖放：
  - 对 `tool.acceptsFileDrops == true` 的按钮调用 `registerForDraggedTypes([.fileURL])`；
  - 文件拖入按钮上方时高亮提示并暂缓 rail 自动隐藏，松手后将本地文件 URL 传给 `tool.handleDroppedFiles(urls, from: .view(button))`。
- 全局快捷键：`ImageProcessorTool` 自动支持 `HotKeyManager` 绑定，**默认不预占全局快捷键**（用户在设置中自由录制）。
- `toolRail.isUIActiveProvider`：图片处理窗口为非模态工作窗，打开期间**不屏蔽 rail**（方便用户顺手从 SuperMenu 或桌面再拖图）；仅在窗口内正弹出模态 `NSOpenPanel` / `NSSavePanel` 时暂停 rail。

#### 6.1.4 设置第 4 页升级与菜单栏「🧰 工具」子菜单

- **设置第 4 页（[OverlayWindow.swift](../../../Sources/OverlayWindow.swift)）**：
  - 标签页标题从 `SuperMenu` 改为 `tr("工具", "Tools", "Инструменты")`。
  - 顶部「工具」选择器列出 `ToolRegistry.shared.tools` 全部已加载工具，`showSettingsWindow(tab: 3, toolID: String?)` 精准预选指定工具。
  - 公共卡片（全部工具共享）：「启用」开关 +「全局快捷键」录制与状态提示。
  - 类型专属卡片：
    - `FileMenuTool`：保留现有全部 SuperMenu 配置项；
    - `ImageProcessorTool`：默认输出格式、默认质量、默认导出后缀（覆盖值存于 `ToolPreferences`，不回写用户 JSON）。
- **菜单栏「🧰 工具」子菜单（[AppDelegate.swift](../../../Sources/AppDelegate.swift)）**：
  - 顶部动态列出所有已启用且未隐藏的工具作为直接启动项（带图标与标题，点击调用 `tool.activate(from:)`），下方加分割线；
  - 管理操作区：保留「启用工具」「重新加载工具」「打开工具配置文件夹」，新增「工具设置…」（直达设置第 4 页），仅当存在 `FileMenuTool` 实例时展示「打开快速访问文件夹」；
  - 保留底部配置错误列表。

---

### 6.2 跨平台 Rust 核心引擎（`shared/image-core`）

#### 6.2.1 处理管线与职责分工

```text
输入文件 / 剪贴板
  └─▶ macOS ImageIO 薄解码层（读取 EXIF Orientation 归正为直立 sRGB RGBA8888；
      天然覆盖 PNG / JPEG / HEIC / WebP / AVIF / GIF / TIFF / BMP / ICO / PSD）
      （注：未来 Windows/Linux 可直接走 Rust image crate 解码，或系统解码兜底）
              │
              ▼
  ┌──────────────────────────────────────────────────────────────────┐
  │            shared/image-core (Rust staticlib · C ABI)            │
  │  1. kuro_img_compute_dimensions                                  │
  │     KuroResizeMode（Pixels / Percent / MaxEdge + lock + noUpscale）│
  │  2. fast_image_resize                                            │
  │     Premultiplied-Alpha SIMD 缩放（Lanczos3 / CatmullRom /       │
  │     Bilinear / Nearest）                                         │
  │  3. 背景填充合成（目标为 JPEG / BMP 等不透明格式时按指定 RGB 混色） │
  │  4. 格式编码：                                                   │
  │     - JPEG  → mozjpeg（纯 C 模式，progressive + trellis，无 EXIF） │
  │     - PNG   → 无损：png 编码 + oxipng（level 1/2/4 对应快/标准/极限）│
  │             → 减少调色板：exoquant（2..256 色 + Alpha + 抖动）     │
  │               → 索引色 PNG（PLTE + tRNS）→ oxipng 二次无损压缩！  │
  │     - TIFF / BMP / GIF → image crate 干净编码                    │
  │  5. 命名与统计：防覆盖安全文件名规范化 + 体积变化百分比            │
  └──────────────────────────────────────────────────────────────────┘
              │
              ├─▶ JPEG / PNG / TIFF / BMP / GIF：直接返回 Rust 编码字节流（统一剥离 EXIF）
              └─▶ HEIC / AVIF（macOS 13+）：由 Rust 完成高质量缩放后返回 RGBA8，
                  交 macOS ImageIO 硬件编码器写 HEIC / AVIF（同样统一剥离 EXIF，仅保留直立像素与 sRGB 色彩）
```

**为什么这套分工最优雅**：
- **压缩最核心的两大场景（JPEG 和 PNG）完全走 Squoosh 同款顶级引擎**：
  - JPEG 走 **`mozjpeg`**（同质量比常规编码再小 ~10%，且关闭 `nasm_simd` 零汇编工具链依赖）；
  - PNG 无损走 **`oxipng`**，PNG 有损走 **`exoquant`（MIT）+ `oxipng` 二次压缩**（先减色到 8-bit 调色板保留半透明，再用 `oxipng` 压榨 IDAT 块，压缩率直接逼近 Squoosh 网页版！）。
- **苹果生态格式不丢**：HEIC 与 macOS 13+ AVIF 由 Rust 先做 SIMD `Lanczos3` 缩放，再交给苹果硬件加速的 `ImageIO` 编码，速度快、无需塞入体积庞大的 `libaom`（省掉数 MB 二进制与慢编码）。
- **防炸内存保护**：解码前先检查图像头，拒绝单边 `> 16384 px`、总像素 `> 100 MP` 或单文件 `> 100 MB` 的异常大图，并给出三语友好错误提示；目标缩放尺寸强制钳制在 `1...16384 px`。

#### 6.2.2 尺寸模式精确语义（`KuroResizeMode`）

1. **`KURO_RESIZE_PIXELS`（像素）**：参数 `(targetWidth, targetHeight, lockAspect, noUpscale)`。
   - 解锁纵横比：直接输出 `(targetWidth, targetHeight)`（钳制 `1...16384`）。
   - 锁定纵横比：统一按**装入 `targetWidth × targetHeight` 边界盒**计算 `scale = min(targetWidth / srcW, targetHeight / srcH)`；若 `noUpscale == true` 再钳制 `scale = min(scale, 1.0)`。
   - 单图编辑改宽或高时，UI 立即按当前预览图比例联动另一侧；多图切换预览时，输入框保持共享约束值，底部对比条实时显示该图算出的实际目标像素。
2. **`KURO_RESIZE_PERCENT`（百分比）**：参数 `scalePercent`（`1...400`，快捷按钮 `25% / 50% / 75%`），每张图独立按比例缩放。
3. **`KURO_RESIZE_MAX_EDGE`（最大边）**：参数 `(maxEdge, noUpscale)`（快捷按钮 `1920 / 1280 / 1080`），按 `scale = maxEdge / max(srcW, srcH)`；`noUpscale` 默认 `true`（原图更小时保持原尺寸）。

#### 6.2.3 稳定 C ABI（`shared/image-core/include/kuro_image.h`）

设计最小、零异常、内存归属清晰的 C 接口：
- `kuro_img_compute_dimensions(src_w, src_h, params, out_w, out_h) -> KuroImgStatus`
- `kuro_img_process(rgba_ptr, rgba_len, src_w, src_h, options, out_buf, out_err) -> KuroImgStatus`
  - 一步完成「可选缩放 → 可选背景合成 → 目标格式编码（JPEG/PNG/TIFF/BMP/GIF）」，或者当 `options.format == KURO_FMT_RGBA_ONLY`（用于 HEIC / AVIF 转交 `ImageIO`）时输出处理后的 RGBA8 像素缓冲与新宽高！
- `kuro_img_free_buffer(buf)`：释放由 Rust 分配的输出字节缓冲或错误字符串。

> **架构亮点**：把「缩放 + 合成 + 量化 + 编码」收口为一个高层 `kuro_img_process` FFI 调用，避免在 Swift ↔ Rust 之间反复拷贝几十 MB 的中间 RGBA8 内存！

---

### 6.3 macOS 图片处理窗口与交互流（Squoosh 风格）

#### 6.3.1 窗口布局草图

```text
+------------------------------------------------------------------------------+
|  图片处理       [+ 添加图片] [粘贴 ⌘V]   [适应] [1:1] [缩放%]     [📌 置顶]  |
+------------------------------------------------------+-----------------------+
|                                                      |  输出格式              |
|                                                      |  [ JPEG (MozJPEG) ▾ ] |
|              原图        │        压缩预览            |  ─────────────────    |
|                          │                           |  质量            80   |
|       (棋盘格透明底)     ◀│▶     (真实重编码像素)      |  [━━━━━━━●━━]         |
|                          │                           |  (PNG 时显示：        |
|                          │                           |   优化 [快速|标准|极限]
|                                                      |   ☑ 减少调色板        |
|   +----------------------------------------------+   |   颜色 [256▾] ☑ 抖动) |
|   | PNG 2560×1440 · 1.84 MB → JPEG · 246 KB -87% |   |  ─────────────────    |
|   +----------------------------------------------+   |  ☑ 调整尺寸           |
+------------------------------------------------------+  [像素 | 百分比 | 最大边]
|  [缩略图1 ✓] [缩略图2] [缩略图3] ...      [清空队列]  |  宽 [1280] 🔒 高 [720]|
|  (仅加载 ≥2 张图时自动展开)                           |  ☑ 不放大原图         |
|                                                      |  算法 [Lanczos3 ▾]    |
|                                                      |  ─────────────────    |
|                                                      |  透明底色 [白][黑][自定义]
|                                                      |  ═════════════════    |
|                                                      |  [ 复制图片 ] [ 保存… ]|
|                                                      |  [ 全部应用并导出(3) ] |
+------------------------------------------------------+-----------------------+
```

#### 6.3.2 核心交互、性能与窗口行为

1. **空态与输入**：
   - 空态画布支持拖入单图、多图、或文件夹（仅扫一级目录最多 200 张图）、点击打开 `NSOpenPanel`、`⌘V` 粘贴剪贴板文件或位图（自动命名 `clipboard-YYYYMMDD-HHMMSS.png`）。
   - 若输入为动图（`CGImageSourceGetCount > 1`），显示「动图仅处理首帧」温和提示。
2. **实时真压缩预览（防抖与取消）**：
   - 参数变化经 **150ms 防抖**后派发带自增 `generation` 号的后台任务；编码得到真实字节流后再解码为预览 `CGImage` 渲染到右侧画布，确保肉眼看到的是真实 MozJPEG / ExoQuant 压缩效果。
   - **PNG 优化预览速度优化**：OxiPNG「极限」级别较耗时，拖动实时预览时若选 PNG 无损默认按所选级别执行并在底部对比条显示轻量加载转圈；快速切换参数时旧 `generation` 任务自动丢弃。
   - 拖动分屏滑块、缩放和平移画布纯在图层即时重绘，绝不触发重新编码。
3. **单张与批量导出安全规则**：
   - **保存…（`⌘S`）**：`NSSavePanel`，扩展名变化时默认 `<stem>.<newExt>`，扩展名相同时默认 `<stem><outputSuffix>.<ext>`。
   - **复制图片（`⌘C`）**：写入剪贴板并弹小猫头顶 Toast（含体积与压缩比）。
   - **全部应用并导出（N 张）**：选目标目录 → 后台并发度 `2` 流式逐张处理写盘（仅当前激活预览项常驻完整 RGBA 缓冲，其余队列项只留 `96×96` 缩略图与元信息）→ 实时进度条 + 取消按钮 → 同名冲突自动编号 `_1` / `_2` 绝不静默覆盖 → 完成后显示成功/失败数、总节省体积与「在 Finder 中显示」。
4. **窗口层级、Space 与内存回收（适配 `LSUIElement = true`）**：
   - 默认 `.floating`（避免菜单栏应用在去 Finder 拖图时窗口被立即盖住且无法 `⌘Tab` 切回），标题栏提供一键**「📌 置顶」切换按钮**（可切为 `.normal` 并记忆偏好）；**绝不使用 `popUpMenuWindow + 1`**，确保 `NSOpenPanel`/`NSSavePanel` 永远在窗口之上；`collectionBehavior` 使用 `.moveToActiveSpace`（不跟去其他全屏 Space）。
   - 关闭窗口时立即取消在途任务、清空队列与全尺寸缓存，内存回归基线。

---

## 7. 测试与验收计划

1. **Rust 核心引擎测试（`scripts/check-image-core.sh` → `cargo test --manifest-path shared/image-core/Cargo.toml`）**：
   - 验证 `KuroResizeMode` 三模式 + `lockAspect` + `noUpscale` 边界；
   - 验证 `fast_image_resize` 各滤波器缩放尺寸正确、半透明边缘无黑边；
   - 验证 `mozjpeg` 编码输出合法 JPEG 且质量 `50` 体积显著小于质量 `95`；
   - 验证 `oxipng` 无损优化与 `exoquant` PNG-8 调色板量化（校验合法 PNG、半透明 `tRNS` 保留、体积大幅缩减）；
   - 验证 C ABI `kuro_img_process` 与内存释放零崩溃、非法输入返回错误码不 panic。
2. **macOS Swift Tools 单测（扩展 `tests/tools/main.swift` + `scripts/check-tools.sh`）**：
   - `imageProcessor` JSON 解析/缺省/越界回退；
   - `arm64` 一次性播种迁移（删除/隐藏后不重建）与 `x86_64` 静默跳过不报错；
   - `ToolPreferences` 读写、`ImageJobModel` 队列与防抖取消逻辑；
   - 端到端闭环（Swift → `ImageCodecBridge` → `libkuro_image.a` → 校验输出字节与尺寸）。
3. **仓库必跑回归验证（遵循 `AGENTS.md`）**：
   - `bash scripts/check-rig.sh`
   - `bash scripts/check-skins.sh`
   - `bash scripts/check-eye-closure.sh`
   - `bash scripts/check-image-core.sh`
   - `bash scripts/check-tools.sh`
   - `c++ -std=c++17 -O2 -I shared tests/skin-format/parse_test.cpp -o /tmp/parse_test && /tmp/parse_test`
   - `./build.sh`（验证完整 Universal `arm64 + x86_64` 构建成功，且 `lipo -info` 确认双架构、`nm` 确认 `x86_64` 无 Rust 符号残留）

---

## 8. 默认决策清单与留给实现者的空间

### 我们的默认决策（供最终确认）
1. **Intel Mac（`x86_64`）处理**：完全跳过图片处理能力（不编 Rust `x86_64` 静态库、不注册、不播种、遇到同步的 `imageProcessor` JSON 静默跳过不报错），保持 `KuroCat.app` Universal 正常构建与运行。
2. **Rust crate 选型**：`mozjpeg`（关 `nasm_simd` 免 `nasm`）、`oxipng`、`exoquant`（MIT 替代 GPLv3 `imagequant`）、`fast_image_resize`、`image`；先不引入 `webp` 编码（按你确认非必需）。
3. **PNG 优化档位**：提供「快速 / 标准 / 极限」三档（对应 OxiPNG 优化预设 `1 / 2 / 4`，默认「标准」兼顾速度与压缩率），并支持勾选「减少调色板（PNG-8）」后自动叠加 OxiPNG 二次压缩。
4. **缩放模式与批量语义**：显式「像素 / 百分比 / 最大边」三模式；像素锁比例按 `W × H` 边界盒等比装入，默认勾选「不放大原图」。
5. **窗口层级**：默认 `.floating` + 标题栏一键「📌 置顶」切换，绝不用 `popUpMenuWindow + 1`，仅停留在当前桌面（`.moveToActiveSpace`）。
6. **全局快捷键与菜单栏**：默认不预占全局快捷键；菜单栏「🧰 工具」顶部动态列出已启用工具作为直接启动入口并新增「工具设置…」。
7. **默认参数、元数据与安全限制**：默认输出 `JPEG`（质量 80）；与 Squoosh 一致，所有导出格式统一自动归正方向并剥离 EXIF/GPS 元数据（不设易产生格式差异的保留 EXIF 开关）；同名同格式默认后缀 `_compressed` 绝不静默覆盖原图；输入上限单边 `16384 px` / `100 MP` / `100 MB` / 单次文件夹扫描 `200` 张。

### 留给实现者自行决定的细节
- `Cargo.toml` 中各 crate 的精确最新兼容小版本号与 feature 精细裁剪。
- AppKit 内部子视图布局方式（Auto Layout vs 手动 frame 布局，与 `OverlayWindow.swift` 风格协调）。
- 画布缩放步进系数、分屏手柄视觉细节与动效时长。
- `ImageCodecBridge` 内部后台串行/并发队列的 QoS 与缓冲管理细节。
