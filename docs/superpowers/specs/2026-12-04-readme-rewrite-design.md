# README 重写设计方案（首版 macOS 发布）

- 日期：2026-12-04
- 状态：已确认
- 变更规模：小型文档改动（重写 [README.md](../../../README.md) 与 [README.zh-CN.md](../../../README.zh-CN.md)，清理过时上游文案）

## 目标与定位

为 **KuroCat-Toolbox** 首个正式发布版本重写项目主页 README，彻底脱离上游 `chanke17/KuroCat` 的 README 结构与宣传文案：

- **主角明确**：以围绕 KuroCat 新增的 **macOS 效率工具箱**能力为核心介绍内容。
- **清晰溯源**：明确标注本项目基于上游 **`chanke17/KuroCat` `v1.7.3`**（MIT），说明**桌宠本体的全部能力完全复用自上游**，不重复搬运上游特性介绍与配图，引导需要了解桌宠本体的读者前往上游仓库。
- **平台范围诚实**：明确当前工具箱能力仅面向 **macOS**（主程序 `macOS 11+` Universal，部分工具按系统与芯片门控），移除 Windows / Linux 下载与编译章节。
- **中英双语**：[README.md](../../../README.md) 为英文默认首页，[README.zh-CN.md](../../../README.zh-CN.md) 为简体中文版；顶部仅保留 `English | 简体中文`，移除未同步维护的俄文版 [README.ru.md](../../../README.ru.md)（避免保留过时的上游文档）。

## 非目标

- 不改动 [THIRD_PARTY_NOTICES.md](../../../THIRD_PARTY_NOTICES.md)、[LICENSE](../../../LICENSE)、[docs/tools-module.md](../../../docs/tools-module.md) 或任何构建脚本与代码。
- 不复刻上游的 `demo_*.gif` 桌宠动图、6 态皮肤预览表格或跨平台（Windows / Linux / UOS）安装指南。

## 方案对比与选型

- **方案 A：极简纯工具箱导向（已选）**：不展开桌宠特性列表，在开篇直接声明「完整复用上游 `chanke17/KuroCat` `v1.7.3` 桌宠能力」，随后全文聚焦工具入口、5 大内置工具、隐私承诺、macOS 安装与权限、上游版本溯源与第三方致谢。最契合「不复用上游 README、突出工具能力」的诉求，维护成本最低。
- **方案 B：工具箱 + 桌宠速览卡片（未选）**：在工具之前增加一段桌宠能力摘要。虽对陌生读者友好，但仍会重复上游已介绍的内容，不如方案 A 纯粹。

## 文档结构设计（英文 `README.md` / 中文 `README.zh-CN.md` 保持一一对应）

1. **Hero 头部**：
   - 使用 [assets/brand/kurocat-icon.svg](../../../assets/brand/kurocat-icon.svg) 作为简洁品牌图标（暂不放上游桌宠 GIF，后续补充工具截图时再替换/追加）。
   - 标题 `KuroCat-Toolbox` + 一句话定位（围绕 KuroCat 桌宠打造的 macOS 轻量效率工具箱）。
   - 徽章：Latest Release、Platform (`macOS`)、Upstream (`KuroCat v1.7.3`)、License (`MIT`)。
   - 导航：`English | 简体中文`、GitHub Releases 下载链接。
2. **关于上游与平台说明（Upstream Base & Platform Scope）**：
   - 明确说明基于 **`chanke17/KuroCat` `v1.7.3`**（MIT），桌宠核心能力（输入捕获、2.5D 渲染、皮肤生态、听歌耳机、手柄模式、多语言与校验更新等）**100% 复用上游源码**，桌宠功能详情与问题反馈详见上游仓库。
   - 明确当前版本**仅针对 macOS 发布工具箱功能**。
3. **macOS 效率工具箱（Toolbox Capabilities）**：
   - **唤出与交互方式**：悬停猫身 200ms 呼出肉垫风格工具栏（完全穿透模式下按住 `⌥`）、全局快捷键、直接拖图片/文件夹到小猫本体触发图片处理（Apple Silicon）。
   - **5 大内置工具**：
     1. **快捷文件菜单（Quick File Menu）**：常用目录级联菜单、`⌘` 复制路径、`⌥` 终端打开、Finder 替身/软链接解析，默认 `⌃⌥M`。
     2. **便签 v2（Sticky Notes v2，macOS 15+）**：窄条手风琴列表 + 悬停预览 + 原位展开卡（`⌃⌥N`），实时隐藏 Markdown、可点击待办、8 色纸卡、单卡撕出钉住与四边/四角缩放、10 秒撤销删除、归档/全文搜索窗口、内嵌图片与极速速记（`⇧⌘Space`）。
     3. **剪贴板历史（Clipboard History，macOS 14+）**：本地记录文本、RTF/HTML、图片与文件（`⌃⌥V`），支持隐私应用/敏感类型过滤、混合/模糊/精确/正则检索、置顶、侧边预览与可选自动粘贴。
     4. **Snipaste 风格截图 & 贴图（Screenshot & Pin，macOS 14+）**：原生 `ScreenCaptureKit` 多屏 Retina 抓屏（`⌃⌥A`）、窗口吸附、像素放大镜与 HEX/RGB 取色、9 种可二次编辑矢量标注，以及最多 32 张可缩放/调透明度的置顶贴图。
     5. **本地离线图片处理（Offline Image Processor，Apple Silicon `arm64`）**：原生 AppKit + `shared/image-core` Rust 引擎，Squoosh 风格分屏对比与批量导出；压缩/转格式双模式（JPEG/PNG/PNG-8/WebP/HEIC/AVIF/TIFF/BMP/GIF）、缩放与 90° 旋转、自动 EXIF 朝向归正并剥离隐私元数据、绝不覆盖原文件，支持直接拖图片给小猫唤出。
   - **可配置与本地隐私**：附 [docs/tools-module.md](../../../docs/tools-module.md)（JSON 配置与快捷键说明）链接；强调所有数据与处理 **100% 本地运行**，除可选 GitHub Release 更新检查外零联网。
4. **macOS 安装、权限与源码编译**：
   - 下载 `KuroCat-Toolbox-macOS-universal.zip` 拖入「应用程序」，说明版本兼容（`macOS 11+` Universal，及 `14+` / `15+` / `arm64` 工具要求）。
   - 权限按需说明：输入监控（桌宠本体）、屏幕录制（截图）、文件与文件夹（文件菜单）、辅助功能（仅开启剪贴板自动粘贴时按需授权）。
   - 与原版共存说明：独立 Bundle ID（`com.wu-starlight.kurocat-toolbox`），兼容复用 `~/Library/Application Support/KuroCat` 本地目录。
   - 折叠块：`./build.sh` 本地编译步骤。
5. **致谢、上游版本与开源协议（Acknowledgments & License）**：
   - **仅致谢上游项目**：仅致谢 **`chanke17/KuroCat`（基线版本 `v1.7.3`，MIT License）**，README 中不提及或链接 `THIRD_PARTY_NOTICES.md`，也不罗列任何工具灵感或底层库名称。
   - 开源协议仅链接至 [LICENSE](../../../LICENSE)（[THIRD_PARTY_NOTICES.md](../../../THIRD_PARTY_NOTICES.md) 保留在仓库根目录静默存档以维持开源合规）。
