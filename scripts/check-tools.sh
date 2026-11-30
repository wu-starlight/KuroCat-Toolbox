#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

swiftc -swift-version 5 -O -module-cache-path "$TMP/cache" \
  -framework AppKit -framework Carbon -framework CoreImage -framework CoreGraphics \
  "$ROOT/Sources/Tools/ToolModel.swift" "$ROOT/Sources/Tools/FileMenuTool.swift" \
  "$ROOT/Sources/Tools/HotKeyManager.swift" \
  "$ROOT/Sources/Tools/Screenshot/ScreenshotCore.swift" \
  "$ROOT/Sources/Tools/Screenshot/CaptureSessionModel.swift" \
  "$ROOT/Sources/Tools/Screenshot/AnnotationEngine.swift" "$ROOT/tests/tools/main.swift" \
  -o "$TMP/tools_test"
"$TMP/tools_test"
