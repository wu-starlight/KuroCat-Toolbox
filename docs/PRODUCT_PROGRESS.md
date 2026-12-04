# KuroCat 产品更新进度、Bug 追踪与开发铁律文档

> **所有 AI Agent 与开发者在修改代码、回退提交或发版前，必须先完整阅读本文档！**  
> 每次完成功能改动、Bug 修复或版本发布后，必须同步更新本文档对应条目。

最后更新：2026-12-04（当前基线版本：`v1.0.0`）

---

## 一、不可违背的产品铁律（修改 / 回退前必查红线）

> 以下条目均为用户明确确认过的核心体验规范。**任何后续重构或 `revert` 操作都绝不允许破坏或顺手回退以下任何一条！**

1. **【红线 · 视觉】被拎起时的前臂必须和坐着时的前臂保持完全一致的外观与配色**
   - 拖拽拎起状态下的前臂（`drawDragLimb` 非背侧前臂）必须严格复刻坐姿（`drawIdleFrontLeg`）的绘制顺序与材质逻辑：
     1. 肩部从透明平滑渐隐（`0.04 → 0.32`）过渡到 `palette.legs`（或胸毛底色规则一致）；
     2. 完整映射叠加皮肤自定义 `leftArm` / `rightArm` 区域与花纹（如三色柯基 `mori-corgi-sanse` 的黑段/白爪袖）；
     3. 再绘制 `palette.paws` 爪套与爪缝线条。
   - **三端（macOS / Windows / Linux）及网页工坊必须保持一致**，绝不允许出现“坐着白转黑转白、拎起来变成黑转棕”之类的割裂。
   - **回退拖拽姿态时，绝不允许把前臂配色统一修复一起回退丢掉！**

2. **【红线 · 交互】拖拽拎起姿态与交互规范**
   - **默认姿态**：保持经典**正面拎起长猫**样式（`v1.5.2` 形态，携带键盘与鼠标/数位板），不要擅自改成 3/4 侧身拱背或出现双下巴、后颈峰遮挡耳朵。
   - **原位跟手拖拽**：按住哪儿就从哪儿原位拖动窗口，**不要**每次拖拽都强制把小猫窗口跳/滑到后颈对齐光标。
   - **听歌保留耳机**：听歌触发 2.5D 耳机与飘动音符时，拖拽期间必须继续绘制 `drawMusicHeadphones`（锚定至 `headCenter` 随摆动自然贴合），不可消失。

3. **【红线 · 性能】喷枪（Airbrush）等笔刷渲染性能不可回退**
   - 喷枪笔画会沿路径密集盖章（`stepDist = max(1.4, radius * 0.34)`），严禁每帧逐点实时计算径向渐变或每帧缓存全未命中：
     - macOS：必须使用按颜色缓存的 64×64 预烘焙 `CGImage` 印章；
     - Linux：必须使用按颜色缓存的 64×64 `cairo_surface_t*` 印章；
     - Windows：使用缓存的 64×64 PARGB 印章 + `InterpolationModeBilinear`（禁止软光栅 `HighQualityBilinear`）。

4. **【红线 · 跨端一致性】四端坐标源与发版顺序**
   - `shared/rig.json` 是头部与身体坐标换算参数的唯一来源；改参数必须先改 `shared/rig.json` → 跑 `python3 scripts/gen-rig.py` → 跑 `bash scripts/check-rig.sh`。
   - 任何核心修复与交互改动必须同步覆盖 **macOS (`Sources/`)、Windows (`windows/src/`)、Linux (`linux/src/`)** 三端；修改版本号必须同步更新 6 处：`Resources/Info.plist`、`Sources/AppDelegate.swift`、`windows/resource.rc`、`windows/app.manifest`、`windows/src/main.cpp`、`linux/src/main.cpp`。
   - 若皮肤格式或上限升级（如 `formatVersion 2`、`minAppVersion`），必须**先发布桌宠新版本，再上线皮肤工坊**。

5. **【红线 · 安全】自动更新必须校验后才能安装**
   - 唯一可信来源是 GitHub Release（`wu-starlight/KuroCat-Toolbox`）：`/repos/wu-starlight/KuroCat-Toolbox/releases/latest` 为每个资源返回 `"digest": "sha256:<hex>"`。
   - 安装包仅从 GitHub Release 下载，且**只有 SHA-256 与 GitHub 公布的 digest 一致时才允许安装**；下载地址由常量 + 校验过的版本号拼出，**绝不使用 JSON 里返回的 URL**。
   - 若某版本未提供 SHA-256 digest，点击更新只打开下载页，**绝不安装未校验的文件**。
   - macOS 额外校验解压出的 `KuroCat-Toolbox.app` 代码签名（正式签名版需与当前 App 的 designated requirement 一致）；**禁止再用 `osascript … with administrator privileges` 提权替换**，目录不可写时改为打开下载页。
   - 共享实现：`shared/UpdateVerify.hpp`（Windows / Linux），测试：`tests/update-verify/update_verify_test.cpp`。

6. **【红线 · 提交前校验】**
   - macOS 本地/CI 提交前必须通过：`bash scripts/check-rig.sh`、`bash scripts/check-skins.sh`、`bash scripts/check-eye-closure.sh`、`tests/skin-format/parse_test.cpp`、`tests/update-verify/update_verify_test.cpp`、`./build.sh`（内置 `third_party/mediaremote-adapter` 支持 `cmake` 或 `clang` 回退）；改动耳机/音乐检测时另需 `scripts/gen-music-players.py --check` 与 `tests/music-players/music_players_test.cpp`。
   - 皮肤工坊提交前必须通过：`node scripts/validate-community.mjs`。

---

## 二、明确待修 Bug 与待办进度（Backlog）

| 优先级 | 状态 | 问题描述与明确要求 | 涉及端 | 备注 |
|---|---|---|---|---|
| **P1** | 🟡 已重构，待 Windows 原环境复测 | **B站直播姬能选窗口但捕获空白**：Windows 绿幕改为全新普通 HWND（APPWINDOW、固定标题栏/边框），进入/退出重建并重绑输入、会话通知和定时器；客户区独立定尺，使用不透明绿幕 DIB + WM_PAINT/WM_PRINT，禁用穿透、全屏自动隐藏与 1px 移屏。 | Windows | 已通过 MinGW 交叉编译与指定源码自检；尚未在直播姬 / OBS / 抖音实机验收 |
| **P0** | ✅ **已发布（v1.6.0）** | **被拎起的手臂与坐下的手臂状态/颜色不一致（回归）**：已在 macOS / Windows / Linux 三端 `drawDragLimb` 恢复与坐姿 `drawIdleFrontLeg` 完全一致的肩部透明渐隐（`0.04→0.32`）+ `legs` + `leftArm`/`rightArm` 自定义花纹 + `paws` 爪套（`0.74→0.85`）；同时按用户要求取消了强制把窗口滑到后颈对齐光标的行为，恢复原位跟手拖拽。 | macOS / Windows / Linux | 已通过测试并渲染三色柯基坐姿 vs 拎起对比图验证 |
| **P1** | 🟡 跟进中 | **社区旧版头壳（`skull`）皮肤原文件迁移**：社区皮肤 `Dora`、`手绘侏儒兔` 仍使用 `skull` 部位（工坊打开会弹一键迁移提示，原文件暂未改，待与作者沟通）。 | KuroCat-Workshop | 见 `KuroCat-皮肤工坊修复交接.md` |
| **P1** | 🟡 长期规划 | **网页专属造型同步到桌宠端**：社区皮肤「大喵」「奶咪」使用的造型目前仅网页工坊支持，导入桌宠会退化为普通小猫（工坊已加 ⚠ 提示）。 | 三端渲染器 | 后续版本按需补齐 |
| **P0** | ✅ **已纳入 v1.6.2** | **自动更新无完整性校验**：三端此前从 `kurocat-download.app.workbuddy.host` 下载 `version.json` 与安装包，没有任何签名/哈希校验，下载地址也来自 JSON；macOS 还可通过 `osascript … with administrator privileges` 提权。镜像被攻破即可向所有点「立即更新」的用户推送任意程序（并继承输入监控权限）。现改为以 GitHub Release 的 SHA-256 为准校验后再安装，见红线第 5 条。 | macOS / Windows / Linux | 已合并至 `main`（[#64](https://github.com/chanke17/KuroCat/pull/64)） |
| **P1** | ✅ **已纳入 v1.6.2** | **完整多语言 + 俄语**：英文界面此前仍有大量中文（macOS 全部更新弹窗、`showInfoAlert`「好」、Linux GTK 对话框、换装间、皮肤导入/删除提示等）。现三端所有界面文案改为 简体中文 / English / Русский 三语，设置里可选；皮肤解析错误、Linux 安装脚本、`.desktop`、macOS 权限说明也已本地化。README 默认改为英文（`README.zh-CN.md`、`README.ru.md`），皮肤格式文档新增英文/俄文版。 | macOS / Windows / Linux / 文档 | 已合并至 `main`（[#65](https://github.com/chanke17/KuroCat/pull/65) / [#68](https://github.com/chanke17/KuroCat/pull/68)） |
| **P1** | ✅ **已纳入 v1.6.2** | **混合分辨率双屏切换焦点时桌宠消失**。全屏判断改为按前台窗口实际所在的屏幕比较。 | macOS | [#51](https://github.com/chanke17/KuroCat/issues/51) / [#53](https://github.com/chanke17/KuroCat/pull/53) |
| **P1** | 🟡 签名流程已接入，待凭据 | **Windows 发布物签名与安全产品拦截**。签名版待 SignPath 配置及发版验证，Defender 隔离待 Microsoft 分析。 | Windows | [#41](https://github.com/chanke17/KuroCat/issues/41) / [#25](https://github.com/chanke17/KuroCat/issues/25) |
| **P1** | 🟡 已补恢复逻辑，待原环境复测 | **云桌面按键与自启 UAC**。登录自启使用普通权限，补齐虚拟 Delete 键映射，普通键只走回退通道时重新注册原始输入和键盘钩子。 | Windows | [#57](https://github.com/chanke17/KuroCat/issues/57) / [#67](https://github.com/chanke17/KuroCat/pull/67)，纳入 v1.6.2 |
| **P1** | 🟡 已调整检测，待原环境复测 | **实际全屏后桌宠仍然显示**。检查覆盖所在屏幕的可见窗口，包括高于普通层级的全屏窗口。 | macOS | [#59](https://github.com/chanke17/KuroCat/issues/59)，纳入 v1.6.2 |
| **P1** | ✅ **已纳入 v1.7.0** | **Linux X11 高 DPI 下视线与抚摸区域偏移**。XInput2 光标使用根窗口像素，比较前将 GTK 窗口几何换算到同一坐标系。 | Linux | GTK 回退与 Wayland 坐标路径沿用现有逻辑 |
| **P1** | 🟡 已加鼠标位置回退，待原环境复测 | **Wayland 原生窗口中的光标无法驱动视线跟随**。XWayland 坐标停更时以现有 evdev 鼠标位移估算，收到实际坐标后重新对齐。 | Linux | [#39](https://github.com/chanke17/KuroCat/issues/39) / [#67](https://github.com/chanke17/KuroCat/pull/67)，纳入 v1.6.2 |
| **P2** | ✅ **已纳入 v1.6.2** | **无键鼠输入时听歌动画掉帧**。Windows 和 Linux 播放音乐时至少按约 30 FPS 调度，macOS 已随 v1.6.1 修复。 | Windows / Linux | [#52](https://github.com/chanke17/KuroCat/issues/52) / [#67](https://github.com/chanke17/KuroCat/pull/67) |
| **P2** | ✅ **已纳入 v1.6.2** | **身体倾斜时缓存花纹方向不一致**。Linux 缓存中立姿态下的花纹，绘制时套用身体变换，与 macOS 和 Windows 的动态花纹行为一致。 | Linux | [#56](https://github.com/chanke17/KuroCat/issues/56) / [#67](https://github.com/chanke17/KuroCat/pull/67) |
| **P2** | 🔴 待处理 | **耳机杯位置与猫耳不匹配**。 | 三端渲染器 | [#60](https://github.com/chanke17/KuroCat/issues/60) |
| **P2** | ✅ **已纳入 v1.6.2** | **经典小黑猫手柄模式**：长尾绕三圈悬住面朝小猫的手柄，单键和双键实时抬爪并显示气泡。支持 Xbox、PlayStation、Nintendo Switch 首次选择和设置切换。 | macOS / Windows / Linux | [手柄设计](gamepad-mode-design.md) |
| **P2** | ✅ **已纳入 v1.6.2** | **始终保持狩猎姿态**：设置开启后保持捕猎圆眼和低伏姿势，暂停自动睡眠和摇鼠眩晕。 | macOS / Windows / Linux | [#70](https://github.com/chanke17/KuroCat/pull/70) |
| **P2** | ✅ **已纳入 v1.6.2** | **按键气泡随系统键盘布局**：气泡显示当前布局的基础字符，猫爪和键盘动画仍依据实体键位。 | macOS / Windows / Linux | [#71](https://github.com/chanke17/KuroCat/pull/71) |
| **P2** | 🟢 已建机制 | **官网桌宠与工坊 `renderer.js` / `spec.js` 保持单源同步**：通过 `scripts/sync-web-renderer.sh` 与 `scripts/sync-web-spec.sh` 由 `check-rig.sh` 自动卡点。 | 官网 / 工坊 | CI 已强制校验 |
| **P2** | 🟡 macOS 已实现（含 arm64 图片处理），待 Win/Linux 原生壳移植 | **Tools 工具模块（悬停工具栏 + 文件菜单 + 便签 + 剪贴板 + 截图 + 图片处理 + 全局快捷键）**：macOS 已有可扩展工具框架、「便签 v2」（macOS 15+）、「剪贴板」（macOS 14+）、「截图」（macOS 14+）与「图片处理」（仅 Apple Silicon `arm64`，共享 `shared/image-core` Rust 引擎）；Windows / Linux 需按同一 JSON 协议补齐 rail、文件菜单和快捷键，并按 `notes.json` + `<storageDir>/images/` 与 `history.json + blobs/` 格式移植便签与剪贴板，同时复用同一 Rust C ABI 补齐图片处理原生窗口壳。 | macOS / Windows / Linux | 便签改编自 [Noty](https://github.com/aimen08/noty)（MIT），剪贴板改编自 [Maccy](https://github.com/p0deje/Maccy)（MIT）；图片处理使用 MozJPEG / OxiPNG / ExoQuant / fast_image_resize / image / png（BSD / IJG / Zlib / MIT / Apache-2.0），见 [docs/tools-module.md](tools-module.md) 与 `THIRD_PARTY_NOTICES.md` |
| **P1** | ✅ **已发布（v1.6.3）** | **渐变手臂/前腿抬手抓鼠标时出现明显水平分割线**：三端 `drawLimb` 此前会在自定义 `partGradients` 或 `paws != legs` 的手臂上直接叠加 `steps * 0.72` 硬边缘爪套（`colorpoint` 下 `drawLimb` 亦未优先使用 `partGradients`，且 Windows 渐变终点落在 `1.0` 而非 `0.78`）。现已在 macOS / Windows / Linux 统一改为平滑过渡爪套（`0.70 → 0.86` 透明渐显，与 `drawDragLimb` 一致），当 `paws == partGradients.to` 时跳过叠加，坐姿与抬手完全一致。 | macOS / Windows / Linux | 已通过 `dongfeng` 与 `curve-regions-demo` 坐姿/抬手渲染对比及全部回归校验 |
| **P1** | ✅ **已发布（v1.6.3）** | **手柄模式扩展到全部普通皮肤**：按渲染风格判定，支持呆猫、狸花猫和导入皮肤。手柄尾巴沿尾根至尾尖复用渐变、色块、尾尖色、花纹和 v2 尾巴贴图。小豆泥和大比格保持各自的键鼠姿态，连接手柄时隐藏键位提示。 | macOS / Windows / Linux | [手柄设计](gamepad-mode-design.md) |
| **P1** | ✅ **已发布（v1.6.3）** | **Windows 手柄布局提示被遮挡、空闲设备抢占输入**：首次布局提示置顶且初次展示不抢焦点。按实际输入在各 XInput 槽位与 Raw Input HID 之间切换，支持旧版 XInput DLL 和带尾部填充的 HID 报告。 | Windows | 待实体手柄复测 |
| **P1** | ✅ **已发布（v1.6.3）** | **比格瞳（`beagle`）多姿态对齐源 PSD 修正**：修正皮肤工坊、官网与三端桌宠的左右耳及睡姿耳/眼眶反转问题；常态头放大并拉宽眼距、左爪收于左耳后方消除截断感；睡姿补齐露出的白色后脚；拎起态头部保持不动、补齐双后脚且四肢/尾巴/双耳围绕根部定点摆动，去除误画汗滴；生气态按 PSD 交替显示一点汗与两点汗。 | 皮肤工坊 / 官网 / macOS / Windows / Linux | 已更新图集、预览图与全部回归校验 |
| **P1** | ✅ **已发布（v1.6.3）** | **手柄尾巴外弧被右脸颊和右肩键截断**：尾根仍从臀后伸出，前后层在外弧悬空处共用同一条曲线，跨过脸颊和肩键的部分连同第一圈绘制在前景。 | macOS / Windows / Linux | [手柄设计](gamepad-mode-design.md) |
| **P2** | ✅ **已纳入 v1.7.0** | **换肤过渡动画**：切换皮肤时新猫从左侧滑入、两猫顶头、旧猫从右侧滑出淡出（约 2 秒），设置可关闭（默认开启）。小豆泥、大比格及手柄姿态保持即时切换。时长与位移曲线由 `shared/SkinSwap.hpp` 统一供 Windows / Linux 使用，与 macOS 一致。 | macOS / Windows / Linux | [#76](https://github.com/chanke17/KuroCat/pull/76) |
| **P0** | ✅ **已纳入 v1.7.2 / v1.7.3** | **Linux/Wayland 全屏检测 `BadWindow` 崩溃（#111）与 AT-SPI 焦点类型校验**：`isOtherWindowFullscreen()` 增加 `gdk_x11_display_error_trap_push/pop`；`PasswordFocus.hpp` 加固 D-Bus `GVariant` 类型与空指针校验。 | Linux | 已随上游 `v1.7.3` 同步 |
| **P1** | ✅ **已纳入 v1.7.2 / v1.7.3** | **跨不同 DPI 显示器拖拽弹回（#104）、自定义布局轮询重键（#112）与 GDI+ 临时位图复用池防闪退**：Windows 拖拽中 `WM_DPICHANGED` 不再读取旧坐标回写；`pollAsyncFallback` 按前台 `HKL` 解析主键区 VK；GDI+ 临时离屏位图改为带锁 RAII 复用池并新增 `%LOCALAPPDATA%\KuroCat\crash.log`。 | Windows | 已随上游 `v1.7.3` 同步 |
| **P1** | ✅ **已纳入 v1.7.2 / v1.7.3** | **系统级「正在播放」耳机识别（#95 + #106）**：macOS `NowPlayingMonitor`（内置 `third_party/mediaremote-adapter` + 汽水音乐兜底，加固管道读取与 EOF 清理）、Windows WinRT `SMTC` + 会话峰值、Linux MPRIS `Playing`，支持浏览器放歌并排除 GarageBand/Logic 等 DAW 空闲与自身音效误触。 | macOS / Windows / Linux | 设计见 [music-detection-design.md](music-detection-design.md) |
| **P2** | ✅ **已纳入 v1.7.2** | **密码框安全输入模式闭眼（#107）**：密码框获焦时小猫自动闭眼，暂停打字动画、键帽气泡、按键音效与今日击键/KPM 统计。 | macOS / Windows / Linux | Secure Event Input / AX / UIA / AT-SPI |

---

## 三、历史版本更新与 Bug 修复全量记录

### `v1.0.0`（2026-12-04，独立品牌首发）

#### 版本号重置为 `v1.0.0`（本仓库独立版本起点）
- `wu-starlight/KuroCat-Toolbox` 自此使用自己的版本序列，首个 GitHub Release 为 `v1.0.0`；本地沿用上游血缘的 `v1.0.0`–`v1.7.3` 旧标签不再作为本项目发布依据（远端从未推送过标签）。
- 六处版本号（`Resources/Info.plist`、`Sources/AppDelegate.swift`、`windows/resource.rc`、`windows/app.manifest`、`windows/src/main.cpp`、`linux/src/main.cpp`）统一为 `1.0.0`，`CFBundleVersion` 重置为 `100`。
- Windows 崩溃日志此前硬编码 `v1.7.3`，现改为复用 `APP_VERSION`（`%ls`），避免版本号出现第七处副本。
- 首个 Release 由 [.github/workflows/build.yml](../.github/workflows/build.yml) 在推送 `v*` 标签时自动构建并发布，产物只保留 macOS（`KuroCat-Toolbox-macOS-universal.zip`）；Windows / Linux 仍随 `main` / PR 编译做三端回归，但不再出包。`Info.plist` 版本与标签名不一致会让构建直接失败。
- Release 正文由维护者在网页手写，CI **不**再自动生成：`generate_release_notes` 在「正文已存在」时的行为是追加，每次重发 v1.0.0 都会往末尾多插一行 `Full Changelog`。
- **已知影响**：已安装上游 `1.7.3` 构建的机器不会被更新器提示（`isVersion` 判定 `1.0.0` 不更新），需手动下载覆盖安装。

#### 工具播种改为「配置不存在才写入」（修复只剩一个按钮）
- **问题**：便签 / 剪贴板 / 截图 / 图片处理四个工具此前用 `UserDefaults` 一次性标记控制播种（`KuroCat.DefaultStickyNotesSeeded`、`KuroCat.DefaultClipboardSeeded`、`KuroCat.DefaultScreenshotSeeded`、`KuroCat.Tools.SeededImageProcessorV1`）。标记与文件不配对：配置文件一旦被删除或丢失，标记仍为 `true` → 永不重建，rail 上只剩无条件重建的 `quick-access.json` 一个按钮。已实测复现（四个标记均为 `1`、`tools/` 只剩 `quick-access.json`、`KuroCat.ToolHidden` 为空）。
- **修复**：`ToolConfigLoader` 去掉四个一次性标记与 `defaults` 参数，改为只看配置是否存在；并把四处重复的「扫描同类型配置」和「写盘」抽成 `hasToolConfig(toolsDirectory:filename:type:)` 与 `writeDefaultConfig(_:to:filename:)`。
- **「隐藏/停用」不受影响**：它只由 `ToolPreferences.setHidden` 写 `KuroCat.ToolHidden`，不删除配置文件，因此隐藏态维持、恢复显示仍走设置开关。
- **单测同步**：`tests/tools/main.swift` 中四处「删除后不重建」断言改为「删除后重建」，移除对已废弃标记的断言与不再使用的 `UserDefaults` 夹具。
- **验证**：`bash scripts/check-tools.sh` → `all tool tests passed`（exit 0）。

#### 发布签名与公证现状（决策记录）
- **现状**：CI 产物为 ad-hoc 签名、未公证。用户双击会被 Gatekeeper 拦截（「Apple 无法验证 …」），需在 `系统设置 → 隐私与安全性 → 仍要打开` 放行，或执行 `xattr -dr com.apple.quarantine` 去除隔离标记；每次更新后还要重新授予「输入监控」。放行步骤已写入 [README.zh-CN.md](../README.zh-CN.md) / [README.md](../README.md) 的安装章节。
- **原因**：彻底消除拦截需要 Apple Developer Program 付费会员（Developer ID Application 证书 + `notarytool` 公证 + `stapler` 装订）。当前无付费账号，因此**明确不做公证**，改为文档化放行步骤。
- **本次撤回的尝试**：曾改动 `build.sh`（Developer ID 身份加 `--options runtime --timestamp`）与 `.github/workflows/build.yml`（动态解析签名身份 + `notarytool submit` / `stapler staple`），因无会员账号全部回滚，工作区与 `ee249c0` 一致。
- **将来具备会员条件时的落地路径**：Secrets 放入 Developer ID Application 的 `MACOS_SIGN_P12_BASE64` / `MACOS_SIGN_P12_PASSWORD` → 去掉 workflow 里硬编码的 `KUROCAT_SIGN_IDENTITY=KuroCat-Toolbox Code Signing`，改为 `security find-identity` 解析实际身份 → 打包前 `notarytool submit --wait`、装订后 `stapler staple/validate`，再重新压缩上传。
- **免费可选改进（不消除拦截，只保授权）**：把自签或 Apple Development 证书配进 `MACOS_SIGN_P12_BASE64`，可让「输入监控」授权跨版本保留；Gatekeeper 首次打开拦截依旧存在。

#### 默认全局快捷键统一为 `⌃⇧` 组合（macOS）
- 将五个内置工具的默认快捷键统一改为用户当前配置：快捷文件菜单 `⌃⇧Z`、便签 `⌃⇧X`、剪贴板 `⌃⇧V`、截图 `⌃⇧A`、图片处理 `⌃⇧C`；极速速记保持 `⇧⌘Space`。
- 图片处理工具此前没有默认快捷键（「恢复默认」还会误回退到文件菜单的 `⌃⌥M`），现补齐 `⌃⇧C` 一次性播种与「恢复默认」按钮；五个默认值均沿用一次性标记，仅在用户从未配置过时写入，清除后不复活，也不会抢占已被其他工具占用的组合。
- 同步更新设置页「恢复 ⌃⇧V」按钮文案、README / 中英文使用指南 / `docs/tools-module.md` 与工具单测。

#### 工具图文使用指南与 README 配图（macOS）
- 新增中英文用户使用指南 [docs/user-guide.zh-CN.md](user-guide.zh-CN.md) 与 [docs/user-guide.md](user-guide.md)，覆盖工具栏呼出与五大内置工具的操作步骤、快捷键与实用技巧，并在 [README.md](../README.md) / [README.zh-CN.md](../README.zh-CN.md) 增加入口链接；已从公开 README 与使用指南中移除开发者向 JSON 配置说明及 `tools-module.md` 链接。
- 在 `assets/tools/` 接入 7 张工具实机截图与录屏（`tool-rail.gif`、`file-menu.gif`、`sticky-notes.png`、`clipboard.png`、`screenshot.png`、`image-processor.png`、`cat-image-drop.gif`），并用 `ffmpeg` 将大体积 GIF 压缩至 GitHub 友好尺寸（`cat-image-drop.gif` 由 `58.31 MB` 压至 `1.8 MB`，`tool-rail.gif` 由 `3.24 MB` 压至 `2.6 MB`），同步嵌入中英文使用指南与 README 预览图集。

#### README 首版发布重写（macOS 焦点）
- 完全重写英文 [README.md](../README.md) 与中文 [README.zh-CN.md](../README.zh-CN.md)，移除上游桌宠特性展示、动图、6 态皮肤预览及 Windows / Linux 下载与编译章节，改以 `assets/brand/kurocat-icon.svg` 为头图并聚焦 macOS 效率工具箱能力介绍。
- 明确说明本项目基于上游 `chanke17/KuroCat` `v1.7.3`（MIT）源码构建且桌宠本体能力 100% 复用上游、当前工具箱仅支持 macOS；README 致谢仅保留上游 `chanke17/KuroCat`（`v1.7.3`）与 `LICENSE`，`THIRD_PARTY_NOTICES.md` 保留在仓库根目录供合规存档。
- 删除未同步维护的俄文版 `README.ru.md` 及语言切换入口。

#### 图片处理：压缩 / 转格式双模式与 WebP（macOS）

- **双模式面板**：右侧顶部新增 `[ 压缩 | 转格式 ]`。压缩模式逐张保持原格式（PNG / JPEG / WebP / HEIC / AVIF），混合批量不会把透明 PNG 转成白底 JPEG；BMP / TIFF / GIF / PSD / ICO 等回退 PNG（有透明通道）或 JPEG，并显示「当前源格式将按 PNG/JPEG 压缩输出」。转格式模式按 `JPEG / PNG / WebP / HEIC / AVIF` ─ `GIF / TIFF / BMP` 分组，进入时默认质量 90，批量统一目标格式。移除 `MozJPEG` / `OxiPNG` 引擎黑话。
- **WebP 编码**：`shared/image-core` 引入 `webp` 0.3 + `libwebp-sys` 0.9.6，静态编译 Google `libwebp`（零 GPL、无 Homebrew `.dylib`），支持有损 1–100 与无损开关并保留透明通道；C ABI 新增 `KURO_FMT_WEBP` 与 `webp_lossless`。
- **快速旋转**：顶栏 `↺` / `↻`，`KuroProcessOptions.rotate_quarter_turns` 在缩放前旋转 90°；左侧原图同步旋转（旋转编码期间右侧回退画面也使用同一方向，不再拉伸未旋转原图），90°/270° 时宽高输入与输出尺寸对调，预览 / 复制 / 保存 / 批量一致；空队列时旋转按钮禁用，避免误旋转下一张图；同时修复旋转时对 `targetWidth` / `targetHeight` 使用两个 `inout` 别名触发的 Swift 独占访问崩溃（已用 `rotateRightTapped` 回归测试复现旧崩溃并验证修复）。
- **复制与缓存**：`⌘C` 改为写入真实压缩字节 + UTType + 按需生成的 TIFF 位图表示，不再写入数 MB 未压缩 NSImage。复制 / 保存复用匹配 `(选中项, 设置)` 的预览编码缓存。
- **预览底色**：顶栏「底色」下拉可切棋盘格 / 白 / 黑 / 深灰；纯色会同时给画布外围着色，切换时弹出说明 Toast，不透明图也能立即看到反馈。仅影响预览，不影响导出透明通道。
- **界面 Bug 修复**：置顶按钮改用 `pin` / `pin.fill` SF Symbol 与强调色浅底 / 描边 + 「已置顶」文案，去掉 emoji；`SplitCompareCanvasView` 显式 `clipsToBounds` / `masksToBounds` 并在 `draw` 中裁剪，右侧面板与顶栏使用不透明语义底色并加 1px 分割线，放大平移不再覆盖右侧面板和顶栏。同时给左侧画布区补最小宽度约束，修复首次窗口布局把 880pt 窗口压成 257pt（只剩右侧面板）的问题，并新增窗口宽度回归测试。
- **交互与审计修复**：竖直分屏线整条任意高度可拖动并在缩放 / 平移 / 布局后刷新光标；PNG-8「减少调色板」与抖动默认开启，>2 MP 调色板直方图均匀采样（重映射仍覆盖全像素，透明 / 半透明像素始终纳入直方图，采样不会丢失 `tRNS`）；尺寸输入框失焦恢复合法值并同步纵横比；清空队列或删除最后一张时重置尺寸 / 百分比 / 旋转；补齐 `tif` / `heif` / `ico` / `psd`；批量完成弹窗正确维护 `isModalPanelActive`，摘要区分「共节省 / 共增加」；压缩模式质量在切换转格式后恢复，复制时 TIFF 通用表示改为按需生成。
- **批量队列条滚动**：缩略图条改用自绘细滚动指示条（3pt 轨道 + 4pt 圆角滑块，可直接点击 / 拖动），**队列全部放得下时自动隐藏**；内容溢出时左右边缘渐隐并显示 chevron 翻页按钮，垂直滚轮 / 双指上下滚动自动转为横向滚动。`+` 与「清空队列」仍固定在右侧，列表边缘不再像被 `+` 硬截断。
- **批量导出反馈与目录隔离**：点击「全部应用并导出」后按钮立即变为「正在导出…」并显示不确定进度条，首张完成后切换为 `已完成 / 总数` 的确定进度条与取消按钮，不再出现「后台处理但没有任何反馈」；导出前会在用户选择的目标文件夹内创建唯一的 `KuroCat Export yyyy-MM-dd HH-mm-ss` 包装文件夹，所有输出放入其中，避免平铺打乱目标目录结构或覆盖原有文件。
- **设置**：第 4 页新增「默认模式」，原「默认输出格式」改为「转格式默认格式」；`ToolPreferences` 新增 `imageDefaultMode`，旧配置缺键时回退压缩并保持兼容。

#### 拖图片给小猫（macOS，Apple Silicon）

- **入口**：把受支持的图片文件或包含图片的文件夹直接拖到桌宠本体。拖入悬停时 `CatPhysics.isImageDropHovering` 将 `huntIntensity.target` 拉到至少 `0.85`，小猫立即睁圆眼睛、微微前倾并轻摆尾巴；睡眠与哈欠被打断，拖走 / 松手后由原有弹簧自然回落。`alwaysHunt`、拎起拖拽与眩晕状态保持原行为，未修改任何红线渲染函数或 `shared/rig.json`。
- **优先级与判定**：`.kurocat` / `.kurokb` / 键盘 JSON 皮肤文件始终优先走原有换肤流程，不触发期待姿态；未命中皮肤且图片处理工具可用（`toolsEnabled`、存在未隐藏的 `ImageProcessorTool`、`arm64` 切片）时才接管图片拖放。悬停期间按 pasteboard `changeCount` 缓存分类，只做扩展名 / 目录顶层快速判定，不枚举目录。
- **松手与状态清理**：松手后头顶先弹出三语「正在加载图片…」，目录展开与逐张元信息 / 缩略图检查全部在后台队列完成，窗口只在批次就绪后打开（或置前）；加载完成显示「打开图片处理工具」，空文件夹显示「没有找到可处理的图片」且不打开空窗。`draggingExited` / `draggingEnded` / `concludeDragOperation` / `performDragOperation` 均立即清零 `isImageDropHovering`，取消拖拽不会卡在圆眼状态。Intel 切片始终不接管图片拖放。
- **测试**：`tests/tools/main.swift` 新增拖放分类单测（皮肤优先于图片、工具不可用时忽略图片、受支持后缀 / 目录快速判定、空目录展开为空、混合目录只保留图片）。

#### 剪贴板 Maccy 2.x 完整对齐（macOS）
- **不再整条误丢**：只拦截无支持类型或含 Concealed / Transient / AutoGenerated 的剪贴板；`dyn.*`、WebKit 归档、Microsoft OLE 临时类型仅剔除单个 flavor，同条合法文本/图片保留。
- **悬停与自动预览**：行悬停选中且不在键盘滚动后抢回选中；有选中项时约 1 秒自动展开预览，手动关闭后在本次打开周期内不再自动弹回；悬停选中不滚动列表。
- **快捷键补齐**：`⌃Space` / `⌥Space` 切换预览；`⌥1–9`、`⌥⇧1–9`、`⌘⇧1–9`（自动粘贴模式）与 `⌘[` / `⌥;` 等符号置顶键均可触发，并按 `pasteByDefault` 决定是否消费；`⌃H` / `⌃W` 删除搜索字符/词。
- **左侧预览**：预览在左侧展开时列表与预览顺序、顶栏侧边栏图标方向一致。
- **Toast 修复**：`ClipboardStore` 改为多播 toast，`history.json` 损坏备份提示不再因绑定顺序或多工具共享而丢失。
- **行徽章**：快捷键徽章显示完整修饰符号并随实时按住的 `⌥/⇧` 变化，置顶项显示 `pin.fill`。
- **窗口与搜索**：浮窗可拖拽缩放并持久化（主内容最小 `280×220`，预览宽度不重复累加）；搜索 150ms 防抖、激活时顶部锚定缩高、清空恢复。
- **预览增强**：长文本（≥1000 字节）使用只读 `NSTextView`；来源应用显示本地化名称与 11×11 图标；Handoff 通用剪贴板 JPEG 可读取、预览与 OCR。
- **设置补齐**：新增排序方式、置顶位置、清空时不再提示；清空确认条支持「不再提示」并可在设置复位。
- **范围**：仅 macOS 14+ 剪贴板工具；主程序仍为 macOS 11+ Universal。

#### 工具 rail 逐项动画与悬停提示（macOS）
- **逐项入场/退场**：悬停小猫出现工具按钮时，按钮改为自上而下逐个弹出（`0.30s`，每项延迟 `0.03s`，从上方 10pt 落位、`0.97 → 1` 缩放、淡入）；移开后自下而上逐个收起（`0.16s`，每项延迟 `0.025s`，向上 8pt、缩到 `0.97`、淡出），全部结束后再关闭面板。面板本体不再做整块淡入。
- **动画状态处理**：退场途中指针重新回到小猫触发显示时，会取消关闭并让按钮立即（不再二次级联）反向弹回；`hideNow()`（隐藏猫、全屏、OBS 等强制路径）保持瞬时；系统开启“减少动态效果”时全部瞬时切换。按钮用 layer `transform` + 透明度动画，不改变命中区域与拖放区域。
- **悬停 tips**：鼠标在按钮上停留约 `0.25s` 后才显示工具标题（悬停意图），快速扫过按钮不再反复弹出 / 收起提示窗口，避免窗口排序拖住主线程导致小猫跟随动画卡顿；深色底 + 暖杏 1px 描边 + 奶油色 11pt 文字，位于远离小猫的一侧，贴近屏幕边缘时自动翻边并夹取在可视区域内；移除系统 `toolTip` 避免两套提示重叠。提示为 `ignoresMouseEvents` 的独立小面板，不遮挡按钮点击。
- **范围**：仅 macOS（Windows / Linux 暂无工具 rail）。

#### 便签新建颜色循环与标题输入框（macOS）
- **新建自动轮换颜色**：读取列表上一条（插入位置前一条）的颜色，使用 8 色盘的下一个并循环；空列表从 `lemon` 开始。所有入口（rail `+`、列表“新建”、`⌘N`、极速速记、全部便签、删空占位）统一走 `StickyNotesStore.nextNoteColorIndex`。
- **移除默认颜色配置**：设置页“默认便签颜色”、`ToolPreferences` 覆盖项、`sticky-notes.json` 的 `defaultColor` 与播种值全部删除；旧配置中的该键被静默忽略。
- **展开态标题输入框**：`StickyNoteCardView` 顶栏标题改为淡墨底 + 细描边的可见输入框，收起窄条保持纯文字。（现已改为仅悬停 / 编辑时显示，见「便签底栏保存状态与标题框悬停」。）

#### 便签按钮三态反馈（macOS）
- **撤销手型光标**：便签底部「新建 / +N / 全部」、溢出列表、展开卡顶栏 / 底栏按钮、8 色色卡、叠卡窄条行与极速速记目标圆点不再使用 `.pointerStyle(.link)`，恢复系统箭头光标。
- **三态底色**：统一 `StickyNoteHoverButtonStyle`，悬停叠加 `0.08`、按下叠加 `0.14` 底色，不做缩放；禁用色卡不高亮，开启「减少动态效果」时瞬时切换。

#### 便签底栏保存状态与标题框悬停（macOS）
- **保存状态下移**：展开卡顶栏的「正在保存… / 刚刚保存 / N 分钟前」移到下方底栏，居中夹在 8 色色卡与右侧按钮之间；俄语长文案单行缩放，不撑高底栏。
- **标题框悬停显示**：标题输入框常态只显示文字，悬停或编辑时淡入淡墨底 + 描边（`0.12s`，减少动态效果时瞬时）；框宽按标题文字测量收缩，限制在 `72–180pt`，不再拉满整行。

#### 便签钉住浮窗阴影（macOS）
- **修复钉住浮窗黑边并保留阴影**：`PinnedNotePanel` 关闭系统窗口阴影（`hasShadow = false`），改为与叠卡面板一致的透明 `shadowInset` + SwiftUI 自绘柔和阴影；窗口外扩边距，存储与拖拽仍以卡片尺寸为准。既消除圆角卡片外的硬黑边，又保留悬浮层次感。

#### 便签尺寸、钉住缩放与按钮提示（macOS）
- **尺寸对齐 Noty**：展开卡与钉住浮窗默认尺寸改为 Noty 中档 `460×380`；已有 `pinnedWidth/Height` 的便签保留各自尺寸。
- **钉住四边 / 四角缩放**：钉住浮窗在可见卡片外圈增加 6pt 边 / 12pt 宽 × 6pt 高角拖拽手柄与对应光标，拖动即连续缩放，下限 `280×220`，松手持久化；内部点击与顶栏拖拽不受影响。
- **按钮提示**：顶栏钉住 / 待办 / 查找 / 收起、底栏归档 / 全部 / 新建 / 删除 / 关闭与叠卡底部按钮补充自绘深色提示（暖杏描边、奶油色 11pt），悬停约 0.25s 后显示在光标上方并自动翻边 / 钳制；层级高于便签库与钉住窗口，叠卡 / 钉住关闭或按钮按下时立即隐藏。

#### 便签悬停预览与指针（macOS）
- **修复悬停预览黑边**：预览卡片自绘的 9pt SwiftUI 阴影会在紧贴卡片的浮窗内被硬裁切，透明浮窗的窗口阴影也会沿卡片边缘留下硬边；现关闭卡片自绘阴影与浮窗窗口阴影，预览卡片保持纯平。
- **可点击控件手型指针（已被「便签按钮三态反馈」取代）**：叠卡窄条、底部“新建 / +N / 全部”、溢出列表项、展开卡顶栏与底栏按钮、色卡圆点、极速速记目标圆点曾统一使用 `.pointerStyle(.link)`，现已恢复箭头光标并改为三态底色。

#### 独立项目重塑（`KuroCat-Toolbox`）
- 仓库与独立品牌迁移至 `wu-starlight/KuroCat-Toolbox`，按 MIT 协议保留原作者版权声明（`LICENSE` 保留 `Copyright (c) 2026 chanke17` 并追加 `wu-starlight`）并在多语言 README 标注致谢溯源。
- **三端应用标识与自动更新**：macOS App 改为 `KuroCat-Toolbox.app` / Bundle ID `com.wu-starlight.kurocat-toolbox`（继续兼容 `~/Library/Application Support/KuroCat` 数据目录）、LaunchAgent 改为 `com.wu-starlight.kurocat-toolbox.plist`；Windows `app.manifest` / `resource.rc` 与 Linux `build_deb.sh` / `kurocat.desktop` 同步改名；三端自动更新与 `shared/UpdateVerify.hpp` 指向 `wu-starlight/KuroCat-Toolbox` 并移除原作者 WorkBuddy 镜像与 `kurocat.cc` 官网入口，保留社区皮肤工坊（`workshop.kurocat.cc`）兼容。
- **CI 与清理**：`.github/workflows/build.yml` 发布产物改为 `KuroCat-Toolbox-*`；停用并移除原作者 `.github/workflows/pages.yml`、`scripts/homepage/` 及 `homepage/` 官网静态资源（保留 `homepage/pet/renderer.js` 与 `homepage/pet/spec.js` 以维持 `check-rig.sh` 校验）；`FileMenuTool.swift` 改用运行时 KVC 设置 `preferredImageVisibility`，修复旧版 Xcode SDK（如 GitHub Actions `macos-latest`）编译失败问题。

#### 可扩展工具框架
- 新增 `Sources/Tools/`：配置模型与注册表、原生文件菜单、悬停工具 rail、Carbon 全局快捷键、快捷键录制控件。
- **悬停工具 rail 肉垫底**：`ToolRailButton` 常态改为与经典小黑猫同色的黑色（`0.085/0.085/0.095`）不透明底板 + 暖杏 1px 描边 + 柔和投影，模板图标统一奶油色，解决按钮直接浮在桌面/壁纸上没有承托面、深浅壁纸下对比度不稳定的问题；hover 提亮为炭黑并在右上角淡入 `pawprint.fill` 爪印，按压加深，拖拽文件时保持主题色高亮；圆角从 `7` 调整为 `11`（continuous）。
- 工具实例由 `~/Library/Application Support/KuroCat/tools/*.json` 声明，一个文件一个按钮，最多 32 个；目录变化 300ms 内自动重载。
- 菜单栏新增「🧰 工具」子菜单：启用/停用工具、重新加载、打开配置文件夹、显示配置错误。

#### 快捷文件菜单（适配 SuperMenu，MIT）
- 左键点击工具按钮在按钮**右侧**弹出文件列表（菜单与按钮垂直居中对齐、间隔 6pt），不再从按钮下方展开；右键弹出「打开配置文件夹 / 设置… / 隐藏」菜单，隐藏后可在设置里重新启用。
- 设置第 4 页改为「工具 / Tools / Инструменты」：下拉切换文件菜单与便签；选中文件菜单时提供启用、显示隐藏文件、图标大小、排序、终端、全局快捷键、复制路径/终端修饰键。
- 工具菜单打开期间小猫窗口临时降到菜单下方，子菜单不再被猫挡住。
- 悬停小猫 200ms 后在屏幕内侧显示工具按钮；文件夹懒加载子菜单，`.app` 作为叶子项。
- 支持 ⌘ 复制路径、⌥ 在终端打开、Finder 别名/符号链接解析、失效项提示、大目录上限与图标异步加载。
- 首次访问桌面/文稿/下载等目录时遵循 macOS「文件与文件夹」授权；拒绝后显示「无法读取」并可跳转系统设置。
- 完全穿透模式下 rail 需要按住 ⌥；任一 OBS 模式、全屏隐藏、猫隐藏时 rail 不显示。

#### 全局快捷键
- 每个工具实例可绑定一个全局快捷键，设置新增第 4 个「快捷键」页；首个文件菜单默认 `⌃⇧Z`。
- 组合键要求至少两个修饰键并拒绝系统保留组合；冲突时保留旧绑定并提示。
- 快捷键通过 Carbon 注册，不新增辅助功能权限；按下时短暂激活菜单栏应用并在鼠标位置弹出，关闭后还给原 App。

#### 便签（Sticky Notes，macOS 15+）
- 新增内置工具类型 `stickyNotes`，核心编辑器、8 色纸感色卡、待办与叠卡外观改编自 [Noty](https://github.com/aimen08/noty)（MIT，见 `THIRD_PARTY_NOTICES.md`），去掉了屏边药丸、SQLite/AES-GCM、iCloud、内嵌图片与 Sparkle。
- **平时零存在感**：点击工具栏便签按钮在按钮旁、按 `⌃⇧X` 在光标旁弹出叠卡；再次触发 / 点击外部 / `Esc` 收起并归还焦点。
- 实时隐藏 Markdown 语法符、`☐`/`☑` 可点击待办、`- [ ] ` 自动转换、中文输入法安全、`⌘F` 页内查找。
- **单卡临时钉住**：点 `📌` 时叠卡收起、便签原地撕成独立可拖动/缩放浮窗；仅本次运行有效，重启全部收回。OBS / 全屏 / 休眠 / 停用工具时隐藏，恢复后还原。
- 存储改为原子写入的 `<storageDir>/notes.json`（250ms 防抖、损坏自动备份）；启动期零磁盘 IO，首次唤出才加载。启动时若不存在任何 `stickyNotes` 类型配置则写入默认 `sticky-notes.json`（`order: 10`）；没有一次性标记，文件丢失或手动删除会在下次启动重建，「隐藏/停用」只写 `KuroCat.ToolHidden`、不删文件，隐藏状态不受影响。
- 新增单色模板图标 `Resources/NotyIconTemplate.pdf`（图标键 `noty`）与 `note` → SF Symbol `note.text`；主程序构建目标仍为 macOS 11.0（arm64 + x86_64 Universal），便签全部 `@available(macOS 15.0, *)` 门控，旧系统静默跳过配置。

#### 便签 v2（Noty 能力对齐，macOS 15+）
- **10 秒撤销删除**：`⌘⌫`、垃圾桶或右键删除后底部居中弹出带环形倒计时的「便签已删除 · 撤销」，撤销恢复原便签并清理删除最后一张卡生成的空白占位卡；提示条层级为 `popUpMenuWindow + 2`，叠卡的外部点击监听会豁免它。
- **归档 + 全部便签窗口**：`StickyNote.archived` 向后兼容 v1 `notes.json`；叠卡、`+N`、空白卡清理全部改用 `activeNotes`。新增普通 `NSWindow`（不调用 `setActivationPolicy(.regular)`、无 Dock 图标）的「全部便签 / 已归档」管理窗口，支持全文搜索、实时编辑、恢复与永久删除。
- **极速速记 `⇧⌘Space`**：全局快捷键、右键便签按钮、菜单栏「🧰 工具 → 极速速记…」触发；`popUpMenuWindow + 2` 非激活浮框，`⌘1` 新建、`⌘2–9` 追加，中文输入法组合期间不会误提交。
- **内嵌图片**：粘贴 / 拖入 / 右键插入 / 等比缩放 / 复制 / 预览 / 删除，文件保存在 `<storageDir>/images/`；图片 token 在 Markdown 开关任何状态下都隐藏且不会被当成链接；损坏回退时绝不清理孤儿图片。
- **字体 / 字号 / Markdown**：9 种精选字体、`10–24 pt`（`⌃=` / `⌃-`）、Markdown 开关通过共享 `StickyNotesDisplayPrefs` 实时生效，设置页修改不重载工具注册表。
- **完整快捷键与焦点安全**：`⌘B/I/E/L/T/⌫` 仅在编辑区为第一响应者时生效；`⌘F/./P/N/⇧⌘A/⌥⌘A/⌘W` 精确匹配修饰键；叠卡 `Esc` 严格限定 `deckPanel`，钉住浮窗补齐 `Esc`。
- **瓦片拖拽排序 + 右键菜单**、悬停预览卡提升到顶层且不拦截点击、顶栏动态「正在保存… / 刚刚保存 / N 分钟前」。
- **`.accessory` Edit 主菜单**：安装最小 `NSApp.mainMenu` Edit 子菜单（不显示菜单栏），修复全应用 `⌘V`/`⌘C`/`⌘X`/`⌘Z`/`⇧⌘Z`/`⌘A` 派发。

#### 便签 v2 收尾修复
- **图片插入按行补换行**：光标位于行中/行首/EOF 时自动补齐必要换行，图片不再覆盖行内文字；EOF 处图片的选中框可正确定位。
- **钉住卡 `Esc` 优先级**：查找栏打开时 `Esc` 先关闭查找栏，再按一次才关闭钉住卡。
- **钉住卡「全部便签」跨 reload 可用**：直接由 `PinnedNoteManager` 打开管理窗口，不再依赖创建时的旧 `StickyNotesTool` 闭包。
- **管理窗口新建后自动选中**新便签并清空搜索；移除未使用的 `StickyNotesStore.delete(id:)`、`sortedNotes`、`activeNote`。

#### 便签手风琴列表重构（方案 A）
- **窄条标题列表**：点击便签按钮不再直接显示宽叠卡，而是弹出 `212 pt` 窄条名称列表，从上到下按 `45 ms` 级联丝滑入场；空便签库首次打开自动新建并直接展开一张空白便签。
- **独立悬停预览**：悬停窄条在右侧弹出独立 `ignoresMouseEvents = true` 预览 `NSPanel`，靠近屏幕右边缘自动翻到左侧并纵向钳制；带轻微透明度与 `6 pt` 滑入动画（减弱动态效果时立即显示）。
- **原位手风琴展开**：点击窄条原位展开为 `360×300 pt` 便签卡，下方条目平滑下移、上方条目保持不动，未选中条目维持 `212 pt` 窄宽左对齐；展开卡顶栏新增 `chevron.up` 收起按钮。展开前先同步扩窗、收起动画结束后延迟 `0.34 s` 缩窗，期间点开另一条会取消待执行缩框，避免裁切已展开卡片。
- **底部快捷条**：`212 pt` 紧凑底栏提供 `+ 新建`、`+N` 溢出搜索与 `全部`；从 `+N` 选中排序靠后的便签时保持其在可见切片内且不重复、不超过 `maxVisibleTabs`。
- **反向退场**：关闭列表时由底部向顶部反向级联淡出；若有展开卡，先把卡片缩回收起态再退场。退场期间禁止列表交互，开启「减弱动态效果」时立即关闭；钉住、全部便签、极速速记与 OBS/全屏隐藏路径保持即时关闭。
- **生命周期**：删除/归档已展开便签且仍有其他便签时收起回纯列表并隐藏预览；删除最后一张（即使当前为列表态）会展开自动新建的占位便签；撤销该删除时会重新展开恢复的便签。仅剩一张未编辑空白便签时重新打开也会直接展开。收起列表时 `⌘N` 可新建并展开。缩框定时器完成后会自复位，不会阻塞后续列表高度调整。保留 `notes.json` 格式、拖拽排序、右键菜单、单卡钉住、10 秒撤销、极速速记与全部便签窗口；同步删除旧叠卡 `slice` / `shingleHeight` / `panelSize(shingleCount:hasOverflow:)` / `previewOffsetY`。

#### 剪贴板（Clipboard，macOS 14+）
- 新增内置工具类型 `clipboard`，核心监听、隐私过滤、去重、搜索与毛玻璃浮窗改编自 [Maccy](https://github.com/p0deje/Maccy)（MIT，见 `THIRD_PARTY_NOTICES.md`）；去掉 SwiftData、SwiftPM 依赖、Paste Stack、App Intents、内联编辑与 `NSGlassEffectView`。
- **捕获与隐私**：纯文本、RTF/HTML、PNG/TIFF/JPEG/HEIC、Finder 多文件；忽略 `ConcealedType` / `TransientType` / `AutoGeneratedType` / WebKit 归档 / `dyn.*` / Microsoft OLE 类型，支持 `ignoredApps`、`ignoreRegexps`；Retina 截屏丢弃冗余 TIFF、大 TIFF 转 PNG、单条 20 MB 上限；KuroCat 写回时带自有标记防自循环。
- **浮窗交互**：点击 rail 按钮或按 `⌃⇧V` 在按钮/光标旁弹出非激活毛玻璃浮窗，实时精确/模糊/正则/混合搜索，中/日输入法组合安全；置顶、侧边预览、`⌘1-9` / 置顶字母键、`⌥P` / `⌥⌫` / `⌥⌘⌫` / `⌥⇧⌘⌫` / `⌥⌘P` / `⌘,` 完整键盘流；再次触发、外部点击、失焦或 `Esc` 收起。
- **权限策略**：默认仅写回剪贴板（`pasteByDefault=false`），不申请新权限；用户在「设置 → 工具 → 剪贴板」主动开启自动粘贴时才引导辅助功能授权，未授权运行时退回仅复制 + 猫头 Toast。
- **持久化**：`<storageDir>/history.json`（v1，`pinOrder` 按条目 id）+ SHA-256 `blobs/`；250ms 防抖原子写、损坏自动备份、删除/淘汰/清空自动回收孤儿图片；调低 `maxItems` 非破坏性生效；「暂停记录」为本次运行态。
- 新增单色模板图标 `Resources/MaccyIconTemplate.pdf`（图标键 `maccy`）与 `clipboard` → `doc.on.clipboard`；主程序构建目标仍为 macOS 11.0（arm64 + x86_64 Universal），剪贴板全部 `@available(macOS 14.0, *)` 门控，旧系统静默跳过配置并追加系统 `-framework Vision`。

#### Snipaste 风格截图（macOS 14+）
- 新增内置工具类型 `screenshot`（原创实现，无外部源码复用）：`Sources/Tools/Screenshot/` 下提供 `ScreenCaptureKit` 多屏原生 Retina 抓屏、窗口级吸附、冻结遮罩、像素放大镜/取色、9 种可二次编辑矢量标注、双层参数工具栏、复制/保存/多窗口贴图。
- **兼容门控**：主程序构建目标仍为 macOS 11.0（arm64 + x86_64 Universal）；`ScreenCaptureKit` 弱链接（`otool -L` 显示 `(weak)`），全部 14+ API 在 `@available(macOS 14.0, *)` 内。macOS 11–13 不注册工具、不播种 `screenshot.json`、不注册快捷键，`ToolRegistry.ignoreUnsupportedType("screenshot")` 静默跳过同步来的配置。
- **权限**：仅按需请求「屏幕录制」，不新增辅助功能权限；窗口吸附只用 `CGWindowListCopyWindowInfo`，并只吸附 `layer == 0` 的普通应用窗口（排除 Dock/菜单栏全屏层）。
- **配置与设置**：`type: "screenshot"`（`saveDirectory` / `imageFormat` / `includeKuroCat`）；设置「工具」页可切换并即时生效，含屏幕录制权限状态。
- **交互**：选区 8 控制点带对应拉伸光标，拉伸时隐藏工具栏；放大镜 `Shift` 切换 HEX/RGB、`C` 复制色值；`Esc` 取消，工具栏含关闭/另存为/贴图/确认；遮罩内自绘 tooltip。
- **默认值**：单色 PDF 模板图标 `Resources/crop_image_icon.pdf`（图标键 `screenshot`）；快捷键 `⌃⇧A`（一次性标记，清除后不复活）；贴图上限 32 张，缩放 20%–500%，透明度 20%–100%。
- **单测覆盖**：配置解析/回退、macOS 14 门控与静默跳过、播种与删除后重建、图标与默认快捷键、偏好覆盖、窗口层过滤、选区状态机与跨屏激活、8 控制点/反拖、Quartz↔AppKit 坐标、标注命中/变换/局部擦除随动/Undo 上限 200、Retina 导出坐标、工具栏三段避让、贴图缩放/透明度钳制。

#### 图片处理（Image Processor，Apple Silicon `arm64`）

- 新增内置工具类型 `imageProcessor`，原生 AppKit 独立窗口（默认 `880×580`，最小 `720×480`），核心编解码与缩放由共享 Rust 静态库 `shared/image-core`（C ABI `kuro_image.h`）完成；无 WebView / Electron，运行期零联网、不新增系统权限。
- **`arm64` 专属门控**：Universal 包仅 `arm64` 切片链接 `libkuro_image.a` 并注册/播种工具；`x86_64` 切片不传 `-DKURO_HAS_IMAGE_CORE`、不导入头文件、不链接静态库，不含 `kuro_img_` 符号。Intel Mac 上 `type: "imageProcessor"` 配置被静默跳过；`build.sh` 新增 `KUROCAT_ARCH_ONLY=arm64` 本地快速构建开关，默认仍输出完整 Universal 包。
- **Squoosh 风格单图精调 + 批量套用**：左侧原图 / 右侧真实编码字节再解码的分屏对比（可拖分割线、适应 / 1:1 / 缩放 / 平移、棋盘格透明底、实时体积增减）；参数变化 150ms 防抖后台重编码并丢弃过期 generation；≥2 张图自动展开缩略图队列，单图调参后一键「全部应用并导出」，后台最多 2 并发、进度条、可取消；完成弹窗汇总成功 / 失败数与失败原因、原图 / 输出总体积与带符号的总节省，并提供「在 Finder 中显示」定位全部输出文件。
- **格式与参数**：输出 JPEG（MozJPEG，质量 1–100）、PNG（OxiPNG 快速 / 标准 / 极限无损，可选 ExoQuant PNG-8 调色板 256/128/64/32/16 色 + 默认抖动 + OxiPNG 二次压缩）、WebP（静态 `libwebp`，有损 / 无损，保留透明通道）、TIFF / BMP / GIF，以及系统支持的 HEIC / AVIF（macOS `ImageIO`）。尺寸支持像素 / 百分比 / 最大边、锁定纵横比、不放大原图与 Lanczos3 / Catmull-Rom / Bilinear / Nearest；支持旋转 90° 与预览底色切换。
- **隐私与元数据**：解码时按 EXIF Orientation 归正为直立 sRGB，所有导出统一剥离 EXIF / GPS 等元数据；输入上限单文件 100 MB、单边 16384 px、总像素 100 MP，文件夹仅扫一级最多 200 张，动图只处理首帧并提示。队列元信息记录的是**按 EXIF 归正后的显示尺寸**（Orientation 5–8 交换宽高），与缩略图、画布及默认缩放框一致，避免竖拍照片勾选「调整尺寸」后被静默缩小。
- **导出安全**：绝不静默覆盖原文件；同扩展名默认加 `<outputSuffix>`（默认 `_compressed`，清洗路径分隔符 / `..`、最长 32 字符），改扩展名默认保留原名，冲突自动编号 `_1` / `_2`…；批量导出在锁内预占文件名，`⌘S` 保存面板阻止直接选中原路径，并用解析符号链接 + 文件标识（`fileResourceIdentifier`）识别大小写变体或别名，杜绝覆盖源文件。
- **内存与解码**：当前选中图只解码一次，画布原图与预览编码共用同一份 RGBA（`CGDataProvider` 直接引用缓存，不再复制）；解码在缓存锁外进行，同一张图的并发请求等待首个解码完成后复用结果，切换选中/清空时以 epoch 丢弃过期插入。100 MP 图稳态不再额外保留第二份全尺寸缓冲。
- **配置与入口**：`image-processor.json` 的 `defaultFormat` / `defaultQuality` / `outputSuffix`；设置「工具」页可覆盖默认格式、质量、后缀并录制全局快捷键（默认不预占）；新增单色矢量模板图标 `Resources/ImageProcessorIconTemplate.pdf`（图标键 `image`，分屏对比相框风格，缺失时回退 SF Symbol `photo`），并同步对齐 5 个工具栏 PDF 模板图标（`MenuBarIconTemplate` / `crop_image_icon` / `NotyIconTemplate` / `MaccyIconTemplate` / `ImageProcessorIconTemplate`）的 `18×18pt` 画布居中与光学视觉尺寸；支持 rail 按钮、拖图到按钮、菜单栏「🧰 工具」、窗口拖放、`⌘V` 与「+ 添加图片」。
- **构建与 CI**：`build.sh` 编译前自动 `cargo build --release --target aarch64-apple-darwin`，`arm64` 链接 Rust 静态库与 `ImageIO` / `UniformTypeIdentifiers`；`.github/workflows/build.yml` 新增 Rust 工具链、Cargo 缓存、`check-image-core.sh` 与 `check-tools.sh`；原有签名与资源复制流程不变。
- **二进制体积（实测偏差）**：`arm64` 切片由基线 `6,243,304 B` 增至 `12,223,824 B`，增量 `5,980,520 B`（约 `5.70 MiB`），高于设计预期的 `~1.5–3 MB`；为满足 MozJPEG / OxiPNG / ExoQuant / fast_image_resize 功能与性能要求，按要求保持既定 release profile（`opt-level` / LTO / strip 设置）不变，不做额外裁剪。
- **开源合规**：登记 `mozjpeg` / `mozjpeg-sys`（BSD-3-Clause / IJG / Zlib）、`oxipng`（MIT）、`exoquant`（MIT）、`webp`（MIT OR Apache-2.0）、`libwebp-sys`（MIT）与静态内置 Google `libwebp`（BSD-3-Clause）、`fast_image_resize` / `image` / `png`（MIT OR Apache-2.0）及灵感来源 Squoosh（Apache-2.0，未复制代码）；明确不含 GPL / LGPL 或 `libimagequant`。
- **测试**：`scripts/check-image-core.sh` 覆盖尺寸计算、预乘 Alpha 缩放、MozJPEG、OxiPNG、ExoQuant PNG-8、背景合成与 C ABI panic 安全；`scripts/check-tools.sh` 覆盖配置解析 / 回退、arm64 播种与 x86_64 静默跳过、`ToolPreferences`、队列 / 防抖取消与端到端编解码。

#### 上游同步改进（对齐上游 `v1.7.0` – `v1.7.3`）
- **3D 立体机械键盘、机械轴音效与呼噜白噪音（`v1.7.0` / `v1.7.1`）**：三端键帽升级为按下下沉的立体机械键帽；`shared/KeySound.hpp` + 三端音频引擎提供零外部音频资源的阻尼多模态合成音效（红轴 / 茶轴 / 青轴 / 麻将音 + 音量调节）与摸头、睡眠或常驻呼噜白噪音（生气/眩晕平滑停止，隐藏/全屏/休眠立即静音，空闲释放声卡并支持断流退避重连）。
- **macOS 触控板模式（`v1.7.0`，#86）**：无外接鼠标、连接内置触控板或 Magic Trackpad 时，桌上小鼠标切换为玻璃触控板，支持设置自动检测 / 始终触控板 / 始终鼠标（见 [trackpad-mode-design.md](trackpad-mode-design.md)）。
- **系统级「正在播放」耳机识别（`v1.7.1` / `v1.7.2`，#95 + #106）**：macOS 内置 `third_party/mediaremote-adapter`（`build.sh` 支持 `cmake` 优先与无 `cmake` 时的 `clang` 编译回退）读取系统 Now Playing 并结合 `shared/music-players.json` 兜底（含汽水音乐）；Windows 引入 WinRT `SMTC` + 会话峰值；Linux 采纳 MPRIS `Playing`（含浏览器，排除自身 PID）。
- **密码框自动闭眼隐私保护（`v1.7.2`，#107）**：三端识别密码框焦点（Secure Event Input / AX / UIA / AT-SPI）时小猫自动闭眼，暂停打字动画、气泡、音效与击键统计。
- **三端耳机小黑猫新图标与版本号同步至 `v1.7.3`（#84）**：同步更新 `Resources/AppIcon.icns`、`windows/kurocat.ico`（补齐 `resource.rc` 任务栏图标）与 `linux/kurocat.svg`；保留 `KuroCat-Toolbox` 独立标识、自更新校验与全部 Tools 模块，跳过上游官网、README 重排、赞赏入口（#90）及已在 `v1.7.3` 撤回的实验性贴边扒边功能（保留 `1.7.2` 越界复位保护）。
- **跨端输入、渲染与稳定性加固（`v1.7.0` – `v1.7.3`）**：
  - **macOS**：修复改键工具抢占键盘时的 `IOHIDManager` 泄漏（#87）、`NowPlayingMonitor` 管道读取与 EOF 清理、比格犬皮肤 `CGContext` 状态泄漏及熟睡+跑马灯换肤过渡动画。
  - **Windows**：自绘浅/深色统一设置控件与防闪烁（#101）、GDI+ 主合成提速（#83）与带锁 RAII 临时离屏位图复用池、单次按键跨源去重 `KeyboardState.hpp`（#75/#88）、跨不同 DPI 显示器拖拽防弹回（#104）、自定义布局回退轮询（#112）、直播绿幕普通窗口重构及本地崩溃日志 `%LOCALAPPDATA%\KuroCat\crash.log`。
  - **Linux**：键帽/手柄气泡/编辑提示接入 PangoCairo 系统字体回退与缓存（#108）、自定义皮肤转头花纹烘焙缓存修复、XWayland 全屏 `BadWindow` 防护（#111）、桌面光标冻结修复（#110）、AT-SPI `GVariant` 校验加固及 X11 HiDPI 光标对齐（#74）。
- **换肤过渡动画**：三端切换皮肤时播放「新猫滑入 → 顶头 → 旧猫滑出」过渡，外观设置新增开关（[#76](https://github.com/chanke17/KuroCat/pull/76)）。

### `v1.6.3`（2026-11-30）

- **抬手/抓鼠渐变爪套平滑过渡**：修复 macOS / Windows / Linux 三端 `drawLimb` 与 `drawIdleFrontLeg` 在带 `partGradients`（如 `dongfeng`）或 `paws != legs` 皮肤上出现 `0.72` 硬分割线的问题，统一为 `0.70 → 0.86` 平滑渐变过渡并同步修复 Windows 重点色前臂渐变终点（`1.0 → 0.78`）。

- **普通皮肤手柄模式**：三端统一开放标准与呆猫渲染风格，按皮肤尾巴数据绘制缠绕段。三端的键位选择卡优先可见，小豆泥和大比格使用普通姿态，暂缓未确认设备的键位提示。
- **手柄尾巴层级**：三端在悬空外弧交接前后层，尾巴连续越过右脸颊和右肩键，接入前景第一圈。光影从缠绕段开始，统一白描边保留在底层。
- **Windows 手柄提示与识别**：键位选择窗置顶并保持非激活展示。综合每个 XInput 槽位和 HID 设备的实际输入锁定最近使用的手柄，补充 `xinput1_3.dll` 兜底，接受尾端有额外字节的 HID 报告。
- **比格瞳（`beagle`）多姿态还原**：皮肤工坊、官网及三端桌宠同步修正左右耳/睡姿耳/眼眶反转，常态放大头部并拉宽眼距、优化左爪层级，睡姿露出白色后脚，拎起态头部保持不动并补齐双后脚、四肢/尾巴/耳朵围绕根部定点摆动，生气态支持一点汗与两点汗交替显示。

### `v1.6.2`（2026-11-29）

#### 手柄模式
- 经典小黑猫用长尾绕三圈悬住朝向自己的手柄。单键抬同侧爪，双键抬双爪，按键气泡即时跟随输入，摇杆可驱动视线。
- 首次连接时可确认 Xbox、PlayStation 或 Nintendo Switch 布局，之后可在「设置 → 互动 → 手柄模式」里改选、自动询问或关闭。macOS 读取 Game Controller，Windows 读取 XInput 和 Raw Input HID，Linux 读取 evdev 或 joydev。

#### 按键气泡与多语言界面
- 按键气泡根据系统公开的当前键盘布局显示基础字符，实体键位继续驱动猫爪和键盘动画。输入法候选及组合文本沿用按键标签（#69 / #71）。
- macOS 权限提示按文案宽度调整显示和点击区域，三端缩短容易被截断的俄文设置标签（#68）。

#### 桌宠互动与 OBS
- 三端双击打开缩放编辑框后，点击框外自动退出。角点缩放和旋转仍在框内操作。
- 三端「设置 → 互动」新增「始终保持狩猎姿态」。开启时保持捕猎圆眼和低伏姿势，暂停自动睡眠和快速晃鼠触发的眩晕（#70）。
- 三端启用 OBS 绿幕时暂停键盘流光，退出绿幕后恢复原本的流光设置。
- Windows 自动戴耳机需要应用或输出设备测到音量峰值。停播后仍保留原有的短暂静音缓冲。

#### 全屏、输入和音乐动画（含 #67）
- **macOS** 检测实际覆盖窗口所在屏幕的全屏窗口，并在睡眠唤醒后恢复全屏检测（#59）。
- **Windows** 自启注册表命令改为普通权限启动。普通按键只通过回退通道到达时恢复键盘输入，支持云桌面没有扫描码的 Delete 键（#57）。
- **Linux** 在 XWayland 光标坐标停更时用已有 evdev 相对位移保持视线跟随，精确坐标恢复后重新对齐。抚摸和悬停判定仅使用精确坐标（#39）。
- **Windows / Linux** 持续播放音乐时保持约 30 FPS 的动画调度，沿用 #54 提供的修复（#52）。
- **Linux** 复杂皮肤的身体花纹保留缓存，并在显示时随身体倾斜和压缩（#56）。

#### Windows 发布签名
- 版本标签构建可使用 SignPath。配置 `SIGNPATH_API_TOKEN` 仓库 Secret 和 `SIGNPATH_ORGANIZATION_ID`、`SIGNPATH_PROJECT_SLUG`、`SIGNPATH_SIGNING_POLICY_SLUG` 三项仓库变量后，发布流程会验证签名，再用签名文件生成 EXE 和 ZIP（#41）。
- 仓库当前尚未配置 SignPath。Defender 检测结果需由 Microsoft 分析（#25）。

#### 多屏全屏判断（#53）
- macOS 以重叠面积最大的屏幕为准判断前台窗口是否全屏，解决焦点切到外接大屏后桌宠被误隐藏的问题（#51）。

#### 多语言（#65）
- **界面语言**：新增俄语，三端设置里的语言选项改为 简体中文 / English / Русский；默认仍为简体中文。
  - macOS：`AppLanguage` + `L(zh, en, ru)`（`UserDefaults` 键 `KuroCat.Language` 取值 `zh` / `en` / `ru`）；新增 `Resources/*.lproj/InfoPlist.strings`（输入监控权限说明三语）。
  - Windows：`CatSettings::language`（注册表 `Language` = 0/1/2，同时继续写 `LanguageEnglish` 兼容旧版）+ `pickLang()`。
  - Linux：`settings.language`（配置 `language=0/1/2`，继续写 `isEnglish`）+ `T()` / `TS()`；`.desktop` 加 `Name[ru]`/`Comment[ru]`，`install.sh` / `uninstall.sh` 按终端语言输出，新增 `INSTALL.en.txt` / `INSTALL.ru.txt`。
  - 共享：`shared/UiLanguage.hpp`（`kuro_i18n::tr()`），`SkinSpec.hpp` / `KeyboardSkinSpec.hpp` / 两端 `SkinLibrary.hpp` 的错误信息随界面语言切换；`parse_test` 增加英/俄抽查（默认仍断言中文）。
  - 修复英文界面残留中文：macOS 更新弹窗与 `showInfoAlert`、Linux 更新/换装间/删除对话框、Windows 换装间与托盘气泡、内置皮肤名等。
- **文档**：`README.md` 改为英文版，中文移至 `README.zh-CN.md`，新增 `README.ru.md`，三份顶部互相切换；新增 `docs/skin-format.en.md`、`docs/skin-format.ru.md`。

#### 自动更新校验（#64）
- **安全修复 · 自动更新校验**：三端改为先请求 GitHub Release API 获取版本号与资源 SHA-256，再从 GitHub（失败时回退 WorkBuddy 镜像）下载，**哈希一致才安装**；下载地址只由常量 + 校验过的 tag 拼接。GitHub 不可达时镜像只做新版提示，点击更新改为打开下载页。
- **macOS**：使用 CryptoKit 校验 SHA-256，并用 Security 框架校验新 `KuroCat.app` 代码签名（正式签名版需与当前 App 的 designated requirement 一致，本地 ad-hoc 构建仅做哈希校验）；移除 `osascript` 管理员提权路径，目录不可写时提示并打开下载页。
- **Windows**：`fetchWorkBuddyPath` 改为通用 `fetchHttpsPath`（带 GitHub `Accept` 头、256 MB 上限），保留 `MZ`/大小检查并新增 SHA-256 校验。
- **Linux**：`curl --proto '=https'` / `wget --https-only`，校验通过后才 `tar -xzf … --no-same-owner`。
- 默认下载页改为 `https://github.com/chanke17/KuroCat/releases/latest`，镜像页仅在 GitHub 不可达时使用。
- 新增共享实现 `shared/UpdateVerify.hpp` 与测试 `tests/update-verify/update_verify_test.cpp`。

### `v1.6.1`（2026-11-28）
- 修复 macOS v2 皮肤头身裁剪和音乐播放时的渲染帧率，调整拎起下巴、爪尖与暹罗猫坐姿前臂。

### `v1.6.0`（2026-11-28）
- 支持 12 拆件像素图层及头部、四肢变形，并在应用内更新提示中展示更新日志。
- 恢复三端原位跟手拖拽及坐姿与拎起前臂的配色一致性。

### `v1.5.4`（2026-11-27）
- **交互优化**：拖拽时**点击处即平滑对齐小猫后颈**（三端同步新增 `scruffPinchCanvasPoint`，按住拖拽时窗口平滑将后颈滑到光标处，惯性取纯鼠标位移，轻点/双击不跳动）。
- **性能优化**：修复**带喷枪（Airbrush）皮肤严重卡顿**问题（macOS 预烘焙 64×64 `CGImage` 印章、Linux 预烘焙 64×64 `cairo_surface_t*` 印章、Windows 降级软光栅 `HighQualityBilinear` 为 `Bilinear`）。
- **拖拽回退与保留**：将拖拽动画回退至经典正面拎起样式，完整保留**听歌拖拽保留 2.5D 耳机与飘动音符**以及 `v1.5.3` 全部皮肤工坊/Rig 升级。
- **已知回归（P0 待修）**：本次回退误带回了旧版 `drawDragLimb` 前臂配色逻辑，已在 v1.6.0 恢复前臂与坐姿统一。

### `v1.5.3`（2026-11-27）
- **皮肤格式与四端坐标统一**：
  - 引入唯一坐标源 `shared/rig.json`、`scripts/gen-rig.py`、`shared/Rig.hpp` 与 582 点跨端回归测试 `scripts/check-rig.sh`（C++ / Swift / 官网 JS / 工坊 JS 逐点一致）。
  - 支持 `formatVersion: 2`、`minAppVersion` 版本提示，皮肤花纹数量上限由 `256` 提升至 **`1024`**。
- **皮肤工坊（`workshop.kurocat.cc`）重大修复**：
  - 修复头壳（`skull`）花纹转头时与眼睛滑脱问题：钢笔工具改为「头 / 脸」，打开旧皮肤弹出一键迁移提示条。
  - 新增「转头检查」三视图（向左转 / 正脸 / 向右转）、顶部版本兼容标签（`桌宠 x.y.z+ 可用`）、拆件画板体型与眼睛参考位校准。
- **听歌拖拽修复**：修复听歌时拖拽导致 2.5D 耳机与音符消失的问题（三端同步）。
- **设置界面与历史 P0/P1 整合**：
  - Windows & Linux 设置窗口统一为与 macOS 一致的极简纯白 3 标签页 UI。
  - 修复 Windows 蓝牙/浏览器音频检测回归、主副键交换拖拽、托盘隐藏、更新弹窗崩溃（#49）、高 DPI 重命名皮肤弹窗裁切（#35）、垂尾末端沿曲线绘制（#37）及 macOS 键盘跑马灯多模式（#45）。

### `v1.5.2`（2026-11-27）
- 跨平台性能大修、内存与安装包瘦身、macOS 极简纯白设置 UI。
- 修复 Windows `CatSettings` 字段名与 `WM_HOOK_KEY_EVENT` 消息 ID 冲突。

### `v1.5.1`（2026-11-26）
- 同步 Windows / Linux / macOS / MCP 四端版本号字符串，修复自动更新弹窗死循环问题。

### `v1.5.0`（2026-11-26）
- 新增 Douni 风格（比格犬/特殊造型 `BeagleAtlas`）、`.kurokb` 自定义键盘皮肤系统、2D 拖拽物理、旋转编辑框、原生设置 UI，修复暹罗猫生气表情渲染。

### `v1.4.9`（2026-11-26）
- 新增**听歌自动戴 2.5D 耳机与节拍律动**（三端同步）。
- 修复 Win11 蓝牙音频检测、更新弹窗、macOS 坐姿喷枪渲染、倒三角打哈欠嘴型、银河麒麟 Win+D 显示桌面与 150% DPI 窗口适配。
- 官网 Three.js / GSAP 自托管移除外部 CDN 依赖；MCP 升级至 1.4.9。

### `v1.4.8`（2026-11-26）
- 三端同步支持 `soft` / `airbrush` / `smudge` 柔边笔刷花纹渲染与打哈欠嘴型优化；修复 `tailInFront` 与 Linux X11 `None` 宏编译问题。

### `v1.4.7`（2026-11-26）
- 合并性能/移植/镜像三分支：对齐坐姿前臂根部与打字肩膀、大幅降低 macOS 空闲/跑马灯/睡眠 CPU 占用（#15）、修复水平翻转文字与鼠标映射、支持自定义皮肤目录、PR #34/#28 动画与手写笔握持中点对齐、瞳色覆盖，修复 #9/#11/#30。

### `v1.4.6`（2026-11-25）
- 修复皮肤图层顺序 / `points` / `partGradients`、颈部挂件 `lieS` 钳制与后腿体型参数；上线新版 `kurocat.cc` 官网并合并整点报时 Toast（#31）。

### `v1.4.5`（2026-11-25）
- 修复皮肤眼睛/嘴巴/`headBody`/花纹/`dazed` 渲染 Bug；强化皮肤删除与重命名入口；新增可开关水平键盘、滚轮/双指缩放、跨版本持久化按键/撸猫统计；全平台支持 `hindLeg` 部位与未知未来部位向前兼容跳过。

### `v1.4.4`（2026-11-25）
- 推出正面拎起长猫拖拽动画、拖拽动画开关，修复数位板/生气/OBS 绿幕捕获问题；发布零依赖 KuroCat MCP Server 并绑定 `kurocat.cc` 与 `workshop.kurocat.cc` 域名。

### `v1.4.3`（2026-11-25）
- 优化拎起动画避开耳朵、橘白背毛与浅色毛发睡眠眼皮可见度；修复 macOS 睡眠帧率（#20）与双色猫白前腿/卷尾接缝（#22）。

### `v1.4.2`（2026-11-25）
- Windows 移除 `.bat` 更新脚本改为原生自更新、补齐 `VERSIONINFO`/`asInvoker` manifest，将皮肤工坊提升至一级菜单；补充 SignPath 代码签名与隐私政策文档。

### `v1.4.0` – `v1.4.1`（2026-11-25）
- 正式上线本地 `.kurocat` 自定义皮肤系统、换装间、饰品挂件、2.5D 数位板与压感笔自动识别、团球睡与三段晕倒动画、经典黑猫白描边（三端）、Windows 置顶看门狗与 WPS/UIPI 权限提示。

### `v1.3.0` – `v1.3.7`（2026-11-23 – 2026-11-24）
- 4 款内置毛色、重绘暹罗猫、按键徽章与键帽字符显示、悬停甩尾彩蛋、OBS 透明/绿幕直播捕获模式、应用内自更新与国内镜像检查；修复卡键/卡爪（#11）、Windows Alt 菜单闪烁（#9）。

### `v1.2.0` – `v1.2.1`（2026-11-23）
- 全平台开机自启动、修复 Windows 穿透解锁与 GDI+ 暹罗猫肩膀渐变环绕伪影。
