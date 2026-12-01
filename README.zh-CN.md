<div align="center">

# 🐱 KuroCat-Toolbox

**原生跨平台桌面萌猫 & 效率工具箱 · 全状态键鼠桌宠 (macOS / Windows / Linux / 统信 UOS)**

<p>
  <a href="https://github.com/wu-starlight/KuroCat-Toolbox/releases/latest"><img src="https://img.shields.io/github/v/release/wu-starlight/KuroCat-Toolbox?style=flat-square&color=1f6feb&label=Release" alt="Latest Release"/></a>
  <a href="https://github.com/wu-starlight/KuroCat-Toolbox/releases"><img src="https://img.shields.io/github/downloads/wu-starlight/KuroCat-Toolbox/total?style=flat-square&color=2ea44f&label=Downloads" alt="Total Downloads"/></a>
  <a href="https://github.com/wu-starlight/KuroCat-Toolbox/stargazers"><img src="https://img.shields.io/github/stars/wu-starlight/KuroCat-Toolbox?style=flat-square&color=e3b341&label=Stars" alt="GitHub Stars"/></a>
  <img src="https://img.shields.io/badge/Platform-macOS%20%7C%20Windows%20%7C%20Linux%20%7C%20UOS-555555?style=flat-square" alt="Platforms"/>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/wu-starlight/KuroCat-Toolbox?style=flat-square&color=8957e5" alt="MIT License"/></a>
</p>

<p>
  <a href="README.md">English</a> | <b>简体中文</b> | <a href="README.ru.md">Русский</a> ·
  <a href="https://workshop.kurocat.cc/">🎨 皮肤工坊 &amp; 广场</a> ·
  <a href="https://github.com/wu-starlight/KuroCat-Toolbox/releases/latest">⬇️ GitHub 下载</a>
</p>

<p>
  <img src="assets/demo_typing.gif" width="265" alt="敲键盘打字"/>
  <img src="assets/demo_hunting.gif" width="265" alt="快速晃鼠标捕猎大圆眼"/>
  <img src="assets/demo_combo.gif" width="265" alt="边打字边拖鼠标 + 3键用脚按"/>
</p>

<sub>Native macOS (Swift + CoreGraphics + IOHIDManager + Rust image-core) · Windows (C++17 + GDI+ + Raw Input) · Linux / 统信 UOS (C++17 + GTK3/Cairo + XInput2/evdev)</sub>

</div>

---

## 🧰 内置效率工具箱（macOS）

将鼠标悬停在小猫身上（或按下全局快捷键），即可呼出紧贴桌宠侧边的原生工具栏，平时零打扰、用时即开即走：

- **📂 快捷文件菜单**：为常用目录创建级联菜单，支持 `⌘` 复制路径、`⌥` 在终端打开、替身/软链接解析，默认全局快捷键 `⌃⌥M`。
- **📝 便签 v2** *（macOS 15+）*：叠卡浮窗（`⌃⌥N`），支持实时隐藏 Markdown 语法、可点击待办、8 色纸感色卡、单卡撕出钉在桌面、10 秒撤销删除、归档/全文检索管理窗口、内嵌图片，以及极速速记（`⇧⌘Space`）。
- **📋 剪贴板历史** *（macOS 14+）*：100% 本地记录文本、RTF/HTML、图片与文件（`⌃⌥V`），支持隐私应用/敏感类型过滤、实时模糊/正则检索、置顶、侧边预览与可选自动粘贴。
- **✂️ Snipaste 风格截图 & 贴图** *（macOS 14+）*：原生 `ScreenCaptureKit` 多屏 Retina 抓屏（`⌃⌥A`），支持窗口级吸附、放大镜取色、9 种可二次编辑矢量标注，以及最多 32 张独立缩放/透明度贴图窗口。
- **🖼️ 本地离线图片处理** *（Apple Silicon `arm64`）*：Squoosh 风格分屏实时对比与批量导出，底层采用共享 Rust 引擎（`MozJPEG`、`OxiPNG`、`ExoQuant` PNG-8、Lanczos3/Catmull-Rom 缩放、自动 EXIF 朝向归正并剥离隐私元数据）。

详见 [docs/tools-module.md](docs/tools-module.md) 与 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

---

## ✨ 桌宠核心特性

- **🎮 打字 & 游戏全状态捕获（真全键无冲 NKRO）**
  - **macOS**：双层 `IOHIDManager`（内核 HID 硬件层）+ `CGEventTap`，不受中英文输入法干扰，完整支持 `WASD` 长按、组合键、独立修饰键（`⌘ / ⇧ / ⌥ / ⌃ / Fn`）、方向键与 `F1–F12`。
  - **Windows**：原生 `Raw Input API (RIDEV_INPUTSINK)` 硬件扫描码监听，支持 DirectX/Vulkan 游戏内按键与锁视角鼠标微动。
  - **Linux & 统信 UOS / 麒麟**：双层 `XInput2` + 内核 `evdev`，**UOS / Deepin / Ubuntu X11 下双击即用、免 `sudo`**；纯 Wayland 加入 `input` 组即可开启硬件级监听。
- **🌀 2.5D 球面转头 & 捕猎大圆眼**
  - 猫头、双耳、双眼与胡须随鼠标光标产生真实的 2.5D 透视转头；快速晃动鼠标触发**捕猎模式**。
- **🐾 趣味交互彩蛋**
  - **3 键「用脚按」 & 4 键「用尾巴按」**、**手柄模式**（Xbox / PlayStation / Switch）、**听歌自动戴 2.5D 耳机**、**键盘跑马灯流光**、**摸头互动 & 打瞌睡**、**完全鼠标穿透**与**开机自启**。
- **🎨 皮肤工坊、多配色 & 统计**
  - 内置多款原生皮肤（经典小黑猫 / 挖煤暹罗猫 / 美短 / 橘白猫 / 狸花猫），兼容社区 [皮肤工坊 & 广场](https://workshop.kurocat.cc/) 的 `.kurocat` 皮肤与 `.kurokb` 键盘。
- **🌍 三种界面语言**：简体中文 / English / Русский，三端均可在「设置 → 语言」中切换。
- **🔐 自动更新校验**：应用内更新仅从 GitHub Releases 下载，并在安装前严格校验 SHA-256（macOS 额外校验代码签名）。

<details>
<summary><b>🖼️ 查看内置皮肤 6 态效果预览（点击展开）</b></summary>
<br/>

| 经典小黑猫 | 挖煤暹罗猫 |
| :---: | :---: |
| <img src="assets/preview_black.jpg" width="420" alt="经典小黑猫预览"/> | <img src="assets/preview_siamese.jpg" width="420" alt="挖煤暹罗猫预览"/> |

| 美短（银虎斑加白） | 橘白猫 |
| :---: | :---: |
| <img src="assets/preview_shorthair.jpg" width="420" alt="美短六态预览"/> | <img src="assets/preview_orangeWhite.jpg" width="420" alt="橘白猫六态预览"/> |

<p align="center">
  <img src="assets/preview_tabby_windows.png" width="520" alt="原版小黑猫与狸花猫对比"/>
</p>

</details>

---

## 📦 快速安装与使用

前往 **[GitHub Releases](https://github.com/wu-starlight/KuroCat-Toolbox/releases/latest)** 下载对应平台安装包：

### 🍎 macOS (Apple Silicon & Intel 通用 · macOS 11+)
1. 下载 `KuroCat-Toolbox-macOS-universal.zip` 解压，将 `KuroCat-Toolbox.app` 拖入「应用程序」打开（常驻顶部菜单栏，不占 Dock）。
2. 首次使用按底部提示前往 **系统设置 → 隐私与安全性 → 输入监控** 勾选 `KuroCat-Toolbox`，然后在菜单栏重启应用。
3. 开启「完全鼠标穿透」后，可通过菜单栏图标或 **按住 `⌥ Option` 右键/拖动小猫**。
4. **老用户无缝兼容**：`KuroCat-Toolbox` 使用独立 Bundle ID（`com.wu-starlight.kurocat-toolbox`），可与原版 `KuroCat` 共存，同时本地数据继续兼容 `~/Library/Application Support/KuroCat`（皮肤、便签、剪贴板、工具配置不丢失）。

<details>
<summary>🛠️ macOS 本地源码编译</summary>

```bash
chmod +x build.sh
./build.sh
open KuroCat-Toolbox.app
```

</details>

### 🪟 Windows (Windows 7 SP1 / 8 / 10 / 11 x64)
1. 下载单文件 `KuroCat-Toolbox-Windows-x64.exe`（零运行时依赖），双击即用，常驻右下角系统托盘。
2. 开启「完全鼠标穿透」后可通过 **`Ctrl + Alt + Shift + P`**、按住 **`Alt`** 或系统托盘图标随时操作。

<details>
<summary>❓ Windows 常见问题 & 本地编译</summary>

- **游戏里只跟鼠标不跟键盘？** 右键小猫 →「以管理员身份重新启动」。
- **进游戏小猫消失？** 若游戏使用「独占全屏」，请改为「无边框窗口 / 窗口化全屏」。

**本地编译（MSVC / MinGW / CMake）：**
```bat
cd windows
build.bat
:: 或使用 CMake
cmake -B build && cmake --build build --config Release
```

</details>

### 🐧 Linux & 统信 UOS / 银河麒麟 (x86_64 & ARM64)
支持 **Ubuntu 20.04+ / Debian 11+ / Deepin / 统信 UOS / 银河麒麟 / Arch / Fedora**：

1. **免密码安装（推荐 UOS / 麒麟）**：下载 `KuroCat-Toolbox-Linux-x86_64.tar.gz` 或 `KuroCat-Toolbox-Linux-arm64.tar.gz` 解压，执行 `bash install.sh`（安装至 `~/.local`，无需 sudo；卸载执行 `bash uninstall.sh`）。
2. **`.deb` 安装包**：
   ```bash
   sudo apt install ./KuroCat-Toolbox-Linux-amd64.deb
   ```

<details>
<summary>❓ Linux / Wayland / 源码编译说明</summary>

- **Wayland 会话**：执行一次 `sudo usermod -aG input $USER` 并重新登录即可启用 `evdev` 内核级监听。
- **源码编译**：
  ```bash
  sudo apt install g++ pkg-config libgtk-3-dev libcairo2-dev libx11-dev libxi-dev
  cd linux && chmod +x build.sh build_deb.sh
  ./build.sh        # 编译可执行文件
  ./build_deb.sh    # 一键打包 .deb 安装包
  ```

</details>

---

## 🌐 生态与文档

| 项目 / 入口 | 链接 | 说明 |
| :--- | :--- | :--- |
| **在线皮肤工坊 & 广场** | [workshop.kurocat.cc](https://workshop.kurocat.cc/) | 兼容原版社区生态：照片取色捏猫、贝塞尔花纹画板、免费下载 `.kurocat` 皮肤与 `.kurokb` 键盘 |
| **工具箱模块文档** | [docs/tools-module.md](docs/tools-module.md) | 悬停工具栏、文件菜单、便签、剪贴板、截图与图片处理协议与设计说明 |
| **KuroCat-Toolbox MCP Server** | [mcp/README.md](mcp/README.md) | 零依赖 Node.js MCP Server：让 Claude / Cursor / Antigravity 直接 AI 捏猫与安装皮肤 |
| **皮肤格式规范** | [中文](docs/skin-format.md) · [English](docs/skin-format.en.md) · [Русский](docs/skin-format.ru.md) | `.kurocat` v1/v2 完整字段规范与坐标图解 |

---

## 🤝 参与贡献

- **代码与问题反馈**：欢迎提交 [Issue](https://github.com/wu-starlight/KuroCat-Toolbox/issues) 或 Pull Request！
- **投稿社区皮肤 / 键盘**：兼容的 `.kurocat` / `.kurokb` 作品可投稿至 [KuroCat-Workshop](https://github.com/chanke17/KuroCat-Workshop)。

<details>
<summary><b>📁 项目目录结构</b></summary>

```text
KuroCat-Toolbox/
├── Sources/                    # macOS 原生 Swift 源码（桌宠 + 工具箱）
├── Resources/                  # macOS Info.plist、多语言与图标资源
├── build.sh                    # macOS Universal 编译脚本
├── windows/                    # Windows 原生 C++17 (Win32 + GDI+ + Raw Input)
├── linux/                      # Linux & UOS 原生 C++17 (GTK3 + Cairo + XInput2 + evdev)
├── shared/                     # 共享代码：Rig 坐标、皮肤格式、更新校验、Rust 图片引擎
├── mcp/                        # KuroCat-Toolbox MCP Server (Node.js 零依赖)
├── docs/                       # 规范、设计与进度文档
└── .github/workflows/build.yml # 全平台自动构建与发版工作流
```

</details>

---

## 🔒 隐私承诺

KuroCat-Toolbox 的所有键鼠监听、便签、剪贴板历史、截图与图片处理均**100% 在本地运行与存储**，绝不记录或上传按键与个人文件；除可选的 GitHub Releases 更新检查外无任何联网请求。

## 🙏 致谢与开源协议

- 本项目最初基于 **[chanke17/KuroCat](https://github.com/chanke17/KuroCat)**（MIT License）二次开发并扩展独立工具箱能力。
- 工具箱模块改编/使用了 Noty、Maccy、SuperMenu、MozJPEG、OxiPNG、ExoQuant 等开源项目，完整第三方声明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
- 基于 [MIT License](LICENSE) 开源。
