<div align="center">

# 🐱 KuroCat-Toolbox

**Нативный котик для рабочего стола и набор полезных инструментов (macOS / Windows / Linux / UOS)**

<p>
  <a href="https://github.com/wu-starlight/KuroCat-Toolbox/releases/latest"><img src="https://img.shields.io/github/v/release/wu-starlight/KuroCat-Toolbox?style=flat-square&color=1f6feb&label=Release" alt="Последний релиз"/></a>
  <a href="https://github.com/wu-starlight/KuroCat-Toolbox/releases"><img src="https://img.shields.io/github/downloads/wu-starlight/KuroCat-Toolbox/total?style=flat-square&color=2ea44f&label=Downloads" alt="Всего загрузок"/></a>
  <a href="https://github.com/wu-starlight/KuroCat-Toolbox/stargazers"><img src="https://img.shields.io/github/stars/wu-starlight/KuroCat-Toolbox?style=flat-square&color=e3b341&label=Stars" alt="Звёзды на GitHub"/></a>
  <img src="https://img.shields.io/badge/Platform-macOS%20%7C%20Windows%20%7C%20Linux%20%7C%20UOS-555555?style=flat-square" alt="Платформы"/>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/wu-starlight/KuroCat-Toolbox?style=flat-square&color=8957e5" alt="Лицензия MIT"/></a>
</p>

<p>
  <a href="README.md">English</a> | <a href="README.zh-CN.md">简体中文</a> | <b>Русский</b> ·
  <a href="https://workshop.kurocat.cc/">🎨 Мастерская и галерея скинов</a> ·
  <a href="https://github.com/wu-starlight/KuroCat-Toolbox/releases/latest">⬇️ Скачать</a>
</p>

<p>
  <img src="assets/demo_typing.gif" width="265" alt="Котик печатает на клавиатуре"/>
  <img src="assets/demo_hunting.gif" width="265" alt="Охота: огромные круглые глаза при быстром движении мыши"/>
  <img src="assets/demo_combo.gif" width="265" alt="Набор текста + мышь + третья клавиша задней лапой"/>
</p>

<sub>Нативно: macOS (Swift + CoreGraphics + IOHIDManager + Rust image-core) · Windows (C++17 + GDI+ + Raw Input) · Linux / UOS (C++17 + GTK3/Cairo + XInput2/evdev)</sub>

</div>

---

## 🧰 Встроенные инструменты (macOS)

Наведите курсор на котика (или нажмите глобальное сочетание клавиш), чтобы открыть компактную нативную панель инструментов:

- **📂 Быстрое меню файлов**: каскадное меню для любимых папок и приложений (`⌃⌥M`), копирование пути по `⌘` и открытие в терминале по `⌥`.
- **📝 Стикеры v2** *(macOS 15+)*: всплывающая колода заметок (`⌃⌥N`) со скрытием разметки Markdown, чекбоксами, 8 цветами бумаги, закреплением отдельных карточек, отменой удаления (10 с), архивом/поиском, вставкой картинок и быстрой заметкой (`⇧⌘Space`).
- **📋 История буфера обмена** *(macOS 14+)*: полностью локальный менеджер буфера обмена (`⌃⌥V`) для текста, изображений и файлов с фильтрацией приватных приложений, поиском и закреплением.
- **✂️ Скриншоты и закрепление на экране** *(macOS 14+)*: нативный захват экрана через `ScreenCaptureKit` (`⌃⌥A`) с привязкой к окнам, пипеткой, 9 редактируемыми векторными аннотациями и закреплением снимков поверх окон.
- **🖼️ Локальная обработка изображений** *(Apple Silicon `arm64`)*: сравнение «до / после» и пакетный экспорт на движке Rust (`MozJPEG`, `OxiPNG`, `ExoQuant` PNG-8, ресайз, автоматический поворот по EXIF и удаление метаданных).

Подробности — в [docs/tools-module.md](docs/tools-module.md) и [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

---

## ✨ Возможности питомца

- **🎮 Полный захват ввода для работы и игр (настоящий NKRO)** на macOS (`IOHIDManager` + `CGEventTap`), Windows (`Raw Input`) и Linux / UOS (`XInput2` + `evdev`).
- **🌀 2.5D-поворот головы и охотничьи глаза**, **режим геймпада**, **наушники при воспроизведении музыки**, **подсветка клавиатуры**, **поглаживание и сон**, **полный пропуск кликов**.
- **🎨 Скины и темы**: 5 встроенных окрасов плюс совместимость с сообществом [Мастерской скинов](https://workshop.kurocat.cc/) (`.kurocat` и `.kurokb`).
- **🌍 Три языка интерфейса**: 简体中文 / English / Русский.
- **🔐 Проверенные обновления**: загрузка только с GitHub Releases с обязательной проверкой SHA-256 (и подписи кода на macOS).

<details>
<summary><b>🖼️ Шесть состояний встроенных скинов (нажмите, чтобы раскрыть)</b></summary>
<br/>

| Классический чёрный кот | Сиамский кот |
| :---: | :---: |
| <img src="assets/preview_black.jpg" width="420" alt="Классический чёрный кот"/> | <img src="assets/preview_siamese.jpg" width="420" alt="Сиамский кот"/> |

| Американский короткошёрстный | Рыже-белый кот |
| :---: | :---: |
| <img src="assets/preview_shorthair.jpg" width="420" alt="Американский короткошёрстный"/> | <img src="assets/preview_orangeWhite.jpg" width="420" alt="Рыже-белый кот"/> |

<p align="center">
  <img src="assets/preview_tabby_windows.png" width="520" alt="Классический чёрный и полосатый табби сидят и печатают"/>
</p>

</details>

---

## 📦 Скачать и запустить

Готовые сборки — в **[GitHub Releases](https://github.com/wu-starlight/KuroCat-Toolbox/releases/latest)**:

### 🍎 macOS (Universal: Apple Silicon и Intel · macOS 11+)
1. Скачайте `KuroCat-Toolbox-macOS-universal.zip`, распакуйте и перетащите `KuroCat-Toolbox.app` в **Программы**.
2. Выдайте доступ в **Системные настройки → Конфиденциальность и безопасность → Мониторинг ввода** и перезапустите приложение.
3. Приложение использует отдельный Bundle ID (`com.wu-starlight.kurocat-toolbox`), но сохраняет совместимость локальных данных с `~/Library/Application Support/KuroCat`.

<details>
<summary>🛠️ Сборка из исходников на macOS</summary>

```bash
chmod +x build.sh
./build.sh
open KuroCat-Toolbox.app
```

</details>

### 🪟 Windows (Windows 7 SP1 / 8 / 10 / 11 x64)
1. Скачайте `KuroCat-Toolbox-Windows-x64.exe` и запустите двойным щелчком.
2. При включённом полном пропуске кликов используйте **`Ctrl + Alt + Shift + P`**, **`Alt`** или значок в трее.

### 🐧 Linux и UOS / Kylin (x86_64 и ARM64)
1. Распакуйте `KuroCat-Toolbox-Linux-x86_64.tar.gz` / `KuroCat-Toolbox-Linux-arm64.tar.gz` и выполните `bash install.sh`.
2. Или установите пакет `.deb`:
   ```bash
   sudo apt install ./KuroCat-Toolbox-Linux-amd64.deb
   ```

---

## 🔒 Приватность

Вся обработка ввода, заметок, буфера обмена, скриншотов и изображений происходит **исключительно локально**. Кроме необязательной проверки обновлений на GitHub Releases, приложение не отправляет никаких сетевых запросов.

## 🙏 Благодарности и лицензия

- Проект изначально основан на **[chanke17/KuroCat](https://github.com/chanke17/KuroCat)** (лицензия MIT).
- Информацию о сторонних компонентах с открытым исходным кодом см. в [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- Распространяется по [лицензии MIT](LICENSE).
