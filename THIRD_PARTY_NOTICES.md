# Third-Party Notices

KuroCat includes code adapted from the following open-source projects and links third-party libraries into the macOS `arm64` build. All listed licenses are compatible with KuroCat's MIT license; no GPL or LGPL code is included.

## SuperMenu

- Project: https://github.com/wu-starlight/SuperMenu
- Used in:
  - `Sources/Tools/FileMenuTool.swift` (menu building, alias resolution, modifier-click handling, terminal launch)
  - `Sources/Tools/HotKeyManager.swift` (Carbon `RegisterEventHotKey` wrapper, key display table)
  - `Sources/Tools/ShortcutRecorderView.swift` (shortcut recorder interaction)
- Adapted, not copied verbatim: strings are localized through KuroCat's `L(zh, en, ru)`, settings are stored in KuroCat's UserDefaults keys, and hotkey handling supports multiple tool instances.

```
MIT License

Copyright (c) 2026 wu-starlight

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Maccy

- Project: https://github.com/p0deje/Maccy
- Used in:
  - `Sources/Tools/ClipboardCore.swift` (history item model, content records, title/OCR, search modes, sorting, pasteboard color parsing)
  - `Sources/Tools/ClipboardMonitor.swift` (pasteboard polling, privacy type filtering, multi-item merge, write-back, clear-formatting, `⌘V` auto-paste)
  - `Sources/Tools/ClipboardState.swift` (action matrix, key chords, slideout controller, popup navigation, application icon cache)
  - `Sources/Tools/ClipboardUI.swift` (frosted floating panel layout, search header, history/pin list, row rendering, slideout preview, footer)
  - `Resources/MaccyIconTemplate.pdf` (template rail icon derived from Maccy's clipboard mark)
- Adapted, not copied verbatim: KuroCat replaces SwiftData with atomic `history.json` + SHA-256 `blobs/`, `@Observable` with `ObservableObject`/`@Published`, Fuse with a zero-dependency weighted subsequence matcher, SwiftHEXColors with a native parser, and the SPM packages (`Defaults`, `Sauce`, `KeyboardShortcuts`, `Settings`, `Sparkle`, `Logging`) with KuroCat's own preferences and Carbon hotkey store. Paste Stack, App Intents, inline item editing, menu-bar status item, App Store review and `NSGlassEffectView` are removed. Strings are localized through `L(zh, en, ru)`.

```
MIT License

Copyright (c) 2025 Alex Rodionov

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Noty

- Project: https://github.com/aimen08/noty
- Used in:
  - `Sources/Tools/StickyNotesCore.swift` (paper palette, note model, tasks, deck pagination, store shape)
  - `Sources/Tools/StickyNotesMarkdown.swift` (live Markdown style engine and IME-safe edit accumulator)
  - `Sources/Tools/StickyNotesEditor.swift` (paper card editor, hidden-syntax layout manager, task text view)
  - `Sources/Tools/StickyNotesUI.swift` (shingled deck, preview card, resizable floating note panel)
  - `Sources/Tools/StickyNotesImages.swift` (image tokens, per-store image files, line-fragment inflation, resize handles and image context menu)
  - `Sources/Tools/StickyNotesExtras.swift` (undo toast, quick capture, all-notes/archive library window)
  - `Resources/NotyIconTemplate.pdf` (template rail icon derived from Noty's card mark)
- Adapted, not copied verbatim: KuroCat removes Noty's edge-docking pill, SQLite/AES-GCM storage, iCloud sync, image cropping toolbar, Sparkle updater and Dock activation; notes are stored in KuroCat's atomic `notes.json`, images in `<storageDir>/images/`, strings are localized through `L(zh, en, ru)`, and the deck is summoned on demand from KuroCat's Tools rail.

```
MIT License

Copyright (c) 2026 Aymen Hamza

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## shared/image-core (Rust static library, macOS arm64)

KuroCat's Image Processor links `shared/image-core` (crate `kuro_image`) as a static library into the Apple Silicon (`arm64`) slice only. The crates below are compiled into `libkuro_image.a`. Versions are pinned in `shared/image-core/Cargo.lock`; their full sources and license files are distributed with each crate from crates.io.

The engine also links transitive dependencies pinned in the same lockfile (for example `tiff`, `gif`, `zune-jpeg`, `rayon`, `flate2`, `zlib-rs`, `webp`, `libwebp-sys`), each under its own MIT, Apache-2.0, BSD or Zlib license.

**No GPL or LGPL code is included.** Palette quantization uses `exoquant` (MIT); the GPL-licensed `libimagequant` / `imagequant` crate is deliberately not used.

### mozjpeg / mozjpeg-sys

- Crates: `mozjpeg` 0.10.13 (`license = "IJG"`), `mozjpeg-sys` 2.2.3 (`license = "IJG AND Zlib AND BSD-3-Clause"`)
- Projects:
  - https://github.com/ImageOptim/mozjpeg-rust
  - https://github.com/kornelski/mozjpeg-sys
- Used in: `shared/image-core/src/encode.rs` (progressive JPEG encoding with MozJPEG trellis quantization; `default-features = false` disables `nasm_simd`).
- Copyright holders: the Independent JPEG Group (Tom Lane, Guido Vollbeding, and contributors); D. R. Commander; Viktor Szathmáry; the Mozilla Foundation and MozJPEG contributors; libjpeg-turbo contributors.
- The bundled JPEG implementation is based in part on the work of the Independent JPEG Group. `mozjpeg-sys` declares the combined license `IJG AND Zlib AND BSD-3-Clause`. Its crate `LICENSE` contains only the IJG attribution header and the libjpeg-turbo BSD-3-Clause text, not the IJG permission grant, so the IJG terms are reproduced in full below (source: IJG `README.ijg`, referenced by the bundled `jpeglib.h`).

IJG terms (Independent JPEG Group):

```
The Independent JPEG Group's JPEG software
==========================================

This software is the work of Tom Lane, Guido Vollbeding, Philip Gladstone,
Bill Allombert, Jim Boucher, Lee Crocker, Bob Friesenhahn, Ben Jackson,
Julian Minguillon, Luis Ortiz, George Phillips, Davide Rossi, Ge' Weijers,
and other members of the Independent JPEG Group.

IJG is not affiliated with the ISO/IEC JTC1/SC29/WG1 standards committee
(also known as JPEG, together with ITU-T SG16).

LEGAL ISSUES
============

In plain English:

1. We don't promise that this software works.  (But if you find any bugs,
   please let us know!)
2. You can use this software for whatever you want.  You don't have to pay us.
3. You may not pretend that you wrote this software.  If you use it in a
   program, you must acknowledge somewhere in your documentation that
   you've used the IJG code.

In legalese:

The authors make NO WARRANTY or representation, either express or implied,
with respect to this software, its quality, accuracy, merchantability, or
fitness for a particular purpose.  This software is provided "AS IS", and you,
its user, assume the entire risk as to its quality and accuracy.

Copyright notices as they appear in the bundled `jpeglib.h`:
Copyright (C) 1991-1998, Thomas G. Lane.
Modified 2002-2009 by Guido Vollbeding.
libjpeg-turbo modifications:
Copyright (C) 2009-2011, 2013-2014, 2016-2017, 2020, 2023, D. R. Commander.
Copyright (C) 2015, Google, Inc.
MozJPEG modifications: Copyright (C) 2014, Mozilla Corporation.
All Rights Reserved except as specified below.

Permission is hereby granted to use, copy, modify, and distribute this
software (or portions thereof) for any purpose, without fee, subject to these
conditions:
(1) If any part of the source code for this software is distributed, then this
README file must be included, with this copyright and no-warranty notice
unmodified; and any recipient of this software must be given the same
permissions as in this README.
(2) Permitted forms of distribution are: distribution of this software in
source form, distribution in object code form, and distribution of executable
programs built from this software.  If you distribute this software in object
code or executable form, you must include a copy of this README file with the
distribution.
(3) If you use this software in a product, an acknowledgment in the product
documentation is required.  The acknowledgment should read something like
"This software is based in part on the work of the Independent JPEG Group".
(4) Permission is granted to modify this software, provided that the modified
software is not represented as being the original software.  If you distribute
modified software, you must cause it to carry prominent notices stating that
you changed the software and the date of any change.  You must also include
this README file with any distribution of modified software.
(5) This software, or any portion of it, may not be sold or otherwise
distributed for profit without the prior written permission of the
Independent JPEG Group.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.  IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

BSD-3-Clause terms:

```
Copyright (C) 2009-2023 D. R. Commander. All Rights Reserved.
Copyright (C) 2015 Viktor Szathmáry. All Rights Reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

- Redistributions of source code must retain the above copyright notice,
  this list of conditions and the following disclaimer.
- Redistributions in binary form must reproduce the above copyright notice,
  this list of conditions and the following disclaimer in the documentation
  and/or other materials provided with the distribution.
- Neither the name of the libjpeg-turbo Project nor the names of its
  contributors may be used to endorse or promote products derived from this
  software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS",
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
ARE DISCLAIMED.  IN NO EVENT SHALL THE COPYRIGHT HOLDERS OR CONTRIBUTORS BE
LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
POSSIBILITY OF SUCH DAMAGE.
```

Zlib terms (for the Zlib-licensed portions bundled by `mozjpeg-sys`):

```
Copyright (C) 1995-2024 Jean-loup Gailly and Mark Adler

This software is provided 'as-is', without any express or implied
warranty.  In no event will the authors be held liable for any damages
arising from the use of this software.

Permission is granted to anyone to use this software for any purpose,
including commercial applications, and to alter it and redistribute it
freely, subject to the following restrictions:

1. The origin of this software must not be misrepresented; you must not
   claim that you wrote the original software. If you use this software
   in a product, an acknowledgment in the product documentation would be
   appreciated but is not required.
2. Altered source versions must be plainly marked as such, and must not be
   misrepresented as being the original software.
3. This notice may not be removed or altered from any source distribution.
```

### oxipng

- Crate: `oxipng` 9.1.5, MIT
- Project: https://github.com/shssoichiro/oxipng
- Used in: `shared/image-core/src/encode.rs` and `src/quantize.rs` (lossless PNG optimization).
- Copyright (c) 2016 Joshua Holmer

```
The MIT License (MIT)
Copyright (c) 2016 Joshua Holmer

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
of the Software, and to permit persons to whom the Software is furnished to do
so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### exoquant

- Crate: `exoquant` 0.2.0, MIT
- Project: https://github.com/exoticorn/exoquant-rs
- Used in: `shared/image-core/src/quantize.rs` (alpha-aware PNG palette quantization, the MIT-licensed replacement for `libimagequant`).
- Copyright (c) 2016 Dennis Ranke

```
Copyright (c) 2016 Dennis Ranke

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
of the Software, and to permit persons to whom the Software is furnished to do
so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```

### webp / libwebp-sys / libwebp

- Crates: `webp` 0.3.1 (`license = "MIT OR Apache-2.0"`), `libwebp-sys` 0.9.6 (`license = "MIT"`)
- Projects:
  - https://github.com/jaredforth/webp
  - https://github.com/NoXF/libwebp-sys
  - https://chromium.googlesource.com/webm/libwebp
- Used in: `shared/image-core/src/encode.rs` (WebP lossy / lossless encoding with alpha preserved).
- `libwebp-sys` compiles the bundled Google `libwebp` C sources statically through `cc`; KuroCat does **not** enable the `system-dylib` feature and does not link Homebrew or any other external `libwebp.dylib`. The bundled `libwebp` is BSD-3-Clause; the Rust wrappers are MIT (with the Apache-2.0 option available upstream).
- Copyright holders: Jared Forth and the `webp` crate contributors; the `libwebp-sys` contributors; Google Inc. and the WebP project contributors.

```
BSD 3-Clause License (bundled libwebp)

Copyright (c) 2010, Google Inc. All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice,
   this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright notice,
   this list of conditions and the following disclaimer in the documentation
   and/or other materials provided with the distribution.
3. Neither the name of Google nor the names of its contributors may be used
   to endorse or promote products derived from this software without specific
   prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE
LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
POSSIBILITY OF SUCH DAMAGE.
```

```
MIT License (webp and libwebp-sys wrappers)

Copyright (c) 2020 Jared Forth and the webp crate contributors
Copyright (c) XianYou, Kornel Lesiński and the libwebp-sys contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### fast_image_resize

- Crate: `fast_image_resize` 6.2.0, MIT OR Apache-2.0
- Project: https://github.com/cykooz/fast_image_resize
- Used in: `shared/image-core/src/resize.rs` (premultiplied-alpha SIMD resizing with Lanczos3, Catmull-Rom, Bilinear and Nearest filters).
- Copyright (c) 2021 Kirill Kuzminykh
- KuroCat uses the MIT option; the Apache-2.0 option and full text are included in the crate's `LICENSE-APACHE`.

```
MIT License

Copyright (c) 2021 Kirill Kuzminykh

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### image

- Crate: `image` 0.25.10, MIT OR Apache-2.0
- Project: https://github.com/image-rs/image
- Used in: `shared/image-core/src/encode.rs` (clean TIFF, BMP and GIF encoding and decoding of supported formats).
- Copyright: the image-rs contributors
- KuroCat uses the MIT option; the Apache-2.0 option and full text are included in the crate's `LICENSE-APACHE`.

```
MIT License

Permission is hereby granted, free of charge, to any
person obtaining a copy of this software and associated
documentation files (the "Software"), to deal in the
Software without restriction, including without
limitation the rights to use, copy, modify, merge,
publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software
is furnished to do so, subject to the following
conditions:

The above copyright notice and this permission notice
shall be included in all copies or substantial portions
of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF
ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED
TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A
PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT
SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY
CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR
IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
DEALINGS IN THE SOFTWARE.
```

### png

- Crate: `png` 0.17.16, MIT OR Apache-2.0 (direct dependency used to write indexed-color PLTE + tRNS PNGs before OxiPNG re-compression)
- Project: https://github.com/image-rs/image-png
- Copyright (c) 2015 nwin, and the png-rs contributors
- KuroCat uses the MIT option; the Apache-2.0 option and full text are included in the crate's `LICENSE-APACHE`.

```
MIT License

Copyright (c) 2015 nwin

Permission is hereby granted, free of charge, to any
person obtaining a copy of this software and associated
documentation files (the "Software"), to deal in the
Software without restriction, including without
limitation the rights to use, copy, modify, merge,
publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software
is furnished to do so, subject to the following
conditions:

The above copyright notice and this permission notice
shall be included in all copies or substantial portions
of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF
ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED
TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A
PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT
SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY
CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR
IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
DEALINGS IN THE SOFTWARE.
```

## GoogleChromeLabs/squoosh (design inspiration)

- Project: https://github.com/GoogleChromeLabs/squoosh
- License: Apache-2.0
- Copyright: Google LLC and the Squoosh contributors
- KuroCat's Image Processor follows Squoosh's single-image real-compression split comparison and "tune once, apply to the batch" workflow. **No Squoosh source code is copied or linked**; the macOS UI is a native AppKit implementation and all encoding is done by the Rust crates listed above.

## ungive/mediaremote-adapter (macOS Now Playing helper)

- Project: https://github.com/ungive/mediaremote-adapter (`9e9dcbe`, vendored under `third_party/mediaremote-adapter`)
- License: BSD-3-Clause
- Copyright (c) 2025, Jonas van den Berg and contributors
- Used on macOS (`Sources/NowPlayingMonitor.swift`) to read system Now Playing playback state without permission prompts.

```
BSD 3-Clause License

Copyright (c) 2025, Jonas van den Berg and contributors

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this
   list of conditions and the following disclaimer.

2. Redistributions in binary form must reproduce the above copyright notice,
   this list of conditions and the following disclaimer in the documentation
   and/or other materials provided with the distribution.

3. Neither the name of the copyright holder nor the names of its
   contributors may be used to endorse or promote products derived from
   this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```
