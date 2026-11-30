#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

swiftc -swift-version 5 -O -module-cache-path "$TMP/cache" \
  -framework AppKit -framework Carbon -framework SwiftUI -framework Combine -framework Vision \
  -framework CoreImage -framework CoreGraphics -framework ImageIO \
  "$ROOT/Sources/Tools/ToolModel.swift" "$ROOT/Sources/Tools/FileMenuTool.swift" \
  "$ROOT/Sources/Tools/HotKeyManager.swift" "$ROOT/Sources/Tools/StickyNotesCore.swift" \
  "$ROOT/Sources/Tools/StickyNotesImages.swift" \
  "$ROOT/Sources/Tools/StickyNotesMarkdown.swift" "$ROOT/Sources/Tools/StickyNotesEditor.swift" \
  "$ROOT/Sources/Tools/StickyNotesUI.swift" "$ROOT/Sources/Tools/StickyNotesExtras.swift" \
  "$ROOT/Sources/Tools/StickyNotesTool.swift" \
  "$ROOT/Sources/Tools/ClipboardCore.swift" "$ROOT/Sources/Tools/ClipboardMonitor.swift" \
  "$ROOT/Sources/Tools/ClipboardState.swift" \
  "$ROOT/Sources/Tools/ClipboardUI.swift" "$ROOT/Sources/Tools/ClipboardTool.swift" \
  "$ROOT/Sources/Tools/Screenshot/ScreenshotCore.swift" \
  "$ROOT/Sources/Tools/Screenshot/CaptureSessionModel.swift" \
  "$ROOT/Sources/Tools/Screenshot/AnnotationEngine.swift" "$ROOT/tests/tools/main.swift" \
  -o "$TMP/tools_test"
"$TMP/tools_test"
