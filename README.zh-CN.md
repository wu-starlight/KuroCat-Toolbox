# KuroCat-Toolbox

**陪伴在 KuroCat 桌宠身侧的 macOS 轻量效率工具箱**

<p>
  <a href="https://github.com/wu-starlight/KuroCat-Toolbox/releases/latest"><img src="https://img.shields.io/github/v/release/wu-starlight/KuroCat-Toolbox?style=flat-square&color=1f6feb&label=Release" alt="Latest Release"/></a>
  <img src="https://img.shields.io/badge/Platform-macOS-555555?style=flat-square" alt="Platform: macOS"/>
  <a href="https://github.com/chanke17/KuroCat/releases/tag/v1.7.3"><img src="https://img.shields.io/badge/Upstream-KuroCat%20v1.7.3-2ea44f?style=flat-square" alt="Upstream KuroCat v1.7.3"/></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/wu-starlight/KuroCat-Toolbox?style=flat-square&color=8957e5" alt="MIT License"/></a>
</p>

<p>
  <a href="README.md">English</a> | <b>简体中文</b> ·
  <a href="docs/user-guide.zh-CN.md">使用指南</a> ·
  <a href="https://github.com/wu-starlight/KuroCat-Toolbox/releases/latest">GitHub 下载</a>
</p>

</div>

---

## 上游基线与平台说明

- **上游版本**：本项目直接基于开源项目 **[chanke17/KuroCat](https://github.com/chanke17/KuroCat)** 的 **`v1.7.3`** 版本（MIT License）源码构建。
- **100% 复用上游桌宠能力**：桌面宠物本体的全部能力——包括键鼠输入捕获、2.5D 渲染、皮肤系统、听歌耳机、手柄模式、多语言界面与更新校验等——均完全复用自上游源码，未改动核心桌宠行为；想了解桌宠详细特性，请直接查阅[上游项目仓库](https://github.com/chanke17/KuroCat)。
- **目前仅支持 macOS**：本项目在之上新增的全部效率工具箱能力当前**仅面向 macOS 发布**（主程序支持 macOS 11+ 通用架构，各工具具体系统/芯片要求见下文）。

---

## macOS 效率工具箱

### 唤出方式

- **悬停工具栏**：将鼠标悬停在小猫身上约 200 ms，即可在桌宠身侧弹出紧凑的快捷工具栏（开启「完全鼠标穿透」时按住 `⌥ Option` 悬停唤出）。
- **全局快捷键**：所有工具均可在「设置 → 工具」中自定义全局快捷键，即使隐藏小猫或处于鼠标穿透状态也能随时调用。
- **拖图片给小猫** *（Apple Silicon）*：将支持的图片文件或包含图片的文件夹直接拖到小猫身上，小猫会立刻睁圆眼睛进入期待姿态，准备就绪后自动在图片处理窗口打开。

<p align="center">
  <img src="assets/tools/tool-rail.gif" width="365" alt="悬停小猫呼出侧边工具栏"/>
</p>

### 内置工具

- **快捷文件菜单**（`⌃⇧Z`）
  - 为常用文件夹、应用程序以及 Finder 替身/软链接生成即点即开的级联菜单。
  - `⌘ + 点击` 复制完整路径；`⌥ + 点击` 在终端 / iTerm 中打开该目录（或文件所在目录）。
  - 支持添加多个独立目录菜单。
- **便签**（`⌃⇧X` / 极速速记 `⇧⌘Space`）
  - 紧凑窄条手风琴列表，支持侧边悬停预览与平滑原位展开。
  - 支持实时隐藏 Markdown 语法、可点击的 `☐` / `☑` 待办事项、8 种纸感色卡、内嵌图片，以及单卡撕出钉在桌面（支持四边与四角拖拽缩放）。
  - 内置 10 秒撤销删除提示条、归档与全文搜索管理窗口，以及非激活态极速速记浮框（`⇧⌘Space`，`⌘1` 新建 / `⌘2–9` 追加）。
- **剪贴板历史**（`⌃⇧V`）
  - 100% 本地记录纯文本、RTF/HTML、图片与 Finder 文件。
  - 支持隐私过滤（敏感/临时剪贴板类型、忽略指定应用、自定义正则）、即时混合/模糊/精确/正则检索、条目置顶、侧边预览、纯键盘快捷操作及可选自动粘贴。
- **截图与桌面贴图**（`⌃⇧A`）
  - 基于原生 `ScreenCaptureKit` 的多屏 Retina 抓屏，支持窗口自动吸附与 8 控制点微调。
  - 提供 8 倍像素放大镜与 HEX/RGB 取色器（`Shift` 切换格式、`C` 复制色值）、9 种可二次编辑矢量标注（图形、箭头、画笔、荧光笔、马赛克/模糊、文字、橡皮擦），以及最多 32 张置顶悬浮贴图（滚轮缩放 20%–500%，`⌥ + 滚轮` 调节透明度 20%–100%）。
- **本地离线图片处理** *（Apple Silicon `arm64`，`⌃⇧C`）*
  - 原生独立窗口，内置本地 Rust 引擎，提供分屏实时压缩对比与一键批量导出。
  - 支持 **压缩 / 转格式** 双模式，覆盖 JPEG、PNG（无损优化与 PNG-8 调色板量化）、WebP（有损与无损，保留透明通道）、HEIC、AVIF、TIFF、BMP 与 GIF，支持按像素/百分比/最大边缩放及 90° 旋转。
  - 自动按 EXIF 朝向归正图像并剥离 EXIF / GPS 等隐私元数据，导出时绝不静默覆盖原文件。

<details>
<summary><b>查看全部工具效果预览（点击展开）</b></summary>
<br/>

| 快捷文件菜单 | 便签 |
| :---: | :---: |
| <img src="assets/tools/file-menu.gif" width="420" alt="快捷文件菜单"/> | <img src="assets/tools/sticky-notes.png" width="420" alt="便签"/> |

| 剪贴板历史 | 截图与桌面贴图 |
| :---: | :---: |
| <img src="assets/tools/clipboard.png" width="420" alt="剪贴板历史"/> | <img src="assets/tools/screenshot.png" width="420" alt="截图与桌面贴图"/> |

| 本地离线图片处理 | 拖图片给小猫 |
| :---: | :---: |
| <img src="assets/tools/image-processor.png" width="420" alt="本地离线图片处理"/> | <img src="assets/tools/cat-image-drop.gif" width="420" alt="拖图片给小猫"/> |

</details>

### 使用指南与本地隐私

- **图文使用指南**：各工具的详细操作步骤、快捷键与实用技巧见 [docs/user-guide.zh-CN.md](docs/user-guide.zh-CN.md)。
- **100% 本地与隐私安全**：剪贴板历史、便签、截图、文件列表与图片处理全部在本地完成与存储，绝不上传任何个人文件或输入记录；除可选的 GitHub Releases 更新检查外无任何联网请求。

---

## macOS 安装与权限说明

1. 前往 **[GitHub Releases](https://github.com/wu-starlight/KuroCat-Toolbox/releases/latest)** 下载 `KuroCat-Toolbox-macOS-universal.zip` 解压，将 `KuroCat-Toolbox.app` 拖入「应用程序」打开（常驻顶部菜单栏，无 Dock 图标）。
2. **与原版共存及数据兼容**：使用独立 Bundle ID（`com.wu-starlight.kurocat-toolbox`），可与上游 `KuroCat` 共存，同时共享 `~/Library/Application Support/KuroCat` 本地数据目录。

> **首次打开会被系统拦截（当前发布包为 ad-hoc 签名、未公证）**
>
> 双击会提示「Apple 无法验证 "KuroCat-Toolbox.app" 是否包含可能危害 Mac 安全或泄漏隐私的恶意软件」。这**不是**检测到恶意代码，而是 macOS 对未公证应用的默认拦截。任选一种方式放行：
>
> - **系统设置**：打开 `系统设置 → 隐私与安全性`，滚到底部点「仍要打开」，输入密码后再双击 App，弹窗里选「打开」。
> - **终端**：`xattr -dr com.apple.quarantine /Applications/KuroCat-Toolbox.app`

### 系统权限说明（按需申请）

- **输入监控**：桌宠本体响应全局键盘与鼠标动作所需。
- **屏幕录制**：仅在首次使用截图工具时按需申请。
- **文件和文件夹**：将受保护目录（桌面、文稿、下载等）加入快捷文件菜单时由 macOS 弹窗授权。
- **辅助功能**：默认不申请；仅当你在「设置 → 工具 → 剪贴板」中主动开启「选中后自动粘贴」时才需授权。

<details>
<summary>macOS 本地源码编译</summary>

```bash
chmod +x build.sh
./build.sh
open KuroCat-Toolbox.app
```

</details>

---

## 致谢与开源协议

- **上游项目**：诚挚感谢开源项目 **[chanke17/KuroCat](https://github.com/chanke17/KuroCat)**（**`v1.7.3`**，MIT License），本项目中的桌面宠物核心能力完全复用自上游。
- **开源协议**：基于 [MIT License](LICENSE) 开源。
