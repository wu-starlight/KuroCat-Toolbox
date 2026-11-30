#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

SOURCES=(
  "$ROOT/Sources/Tools/ToolModel.swift" "$ROOT/Sources/Tools/FileMenuTool.swift"
  "$ROOT/Sources/Tools/HotKeyManager.swift" "$ROOT/Sources/Tools/StickyNotesCore.swift"
  "$ROOT/Sources/Tools/StickyNotesImages.swift"
  "$ROOT/Sources/Tools/StickyNotesMarkdown.swift" "$ROOT/Sources/Tools/StickyNotesEditor.swift"
  "$ROOT/Sources/Tools/StickyNotesUI.swift" "$ROOT/Sources/Tools/StickyNotesExtras.swift"
  "$ROOT/Sources/Tools/StickyNotesTool.swift" \
  "$ROOT/Sources/Tools/ClipboardCore.swift" "$ROOT/Sources/Tools/ClipboardMonitor.swift" \
  "$ROOT/Sources/Tools/ClipboardState.swift" \
  "$ROOT/Sources/Tools/ClipboardUI.swift" "$ROOT/Sources/Tools/ClipboardTool.swift" \
  "$ROOT/Sources/Tools/Screenshot/ScreenshotCore.swift" \
  "$ROOT/Sources/Tools/Screenshot/CaptureSessionModel.swift" \
  "$ROOT/Sources/Tools/Screenshot/AnnotationEngine.swift" \
  "$ROOT/Sources/Tools/ImageProcessor/ImageCodecBridge.swift" \
  "$ROOT/Sources/Tools/ImageProcessor/ImageJobModel.swift" \
  "$ROOT/Sources/Tools/ImageProcessor/SplitCompareCanvasView.swift" \
  "$ROOT/Sources/Tools/ImageProcessor/BatchQueueStripView.swift" \
  "$ROOT/Sources/Tools/ImageProcessor/ImageProcessorWindowController.swift" \
  "$ROOT/Sources/Tools/ImageProcessor/ImageProcessorTool.swift" \
  "$ROOT/tests/tools/main.swift"
)

FRAMEWORKS=(
  -framework AppKit -framework Carbon -framework SwiftUI -framework Combine -framework Vision
  -framework CoreImage -framework CoreGraphics -framework ImageIO
  -framework UniformTypeIdentifiers
)

COMMON_FLAGS=(
  -swift-version 5 -O -module-cache-path "$TMP/cache"
)

# The Rust image-core static library is only linked into arm64 hosts. On other
# architectures the Swift sources compile with the FFI sections #if'd out.
if [ "$(uname -m)" = "arm64" ]; then
  IMAGE_CORE_LIB="$ROOT/shared/image-core/target/aarch64-apple-darwin/release/libkuro_image.a"
  STALE_SOURCES="$(find \
    "$ROOT/shared/image-core/src" \
    "$ROOT/shared/image-core/Cargo.toml" \
    "$ROOT/shared/image-core/Cargo.lock" \
    -newer "$IMAGE_CORE_LIB" -print -quit 2>/dev/null || true)"
  if [ ! -f "$IMAGE_CORE_LIB" ] || [ -n "$STALE_SOURCES" ]; then
    echo "==> Building shared/image-core arm64 staticlib..."
    MACOSX_DEPLOYMENT_TARGET=11.0 cargo build \
      --locked \
      --manifest-path "$ROOT/shared/image-core/Cargo.toml" \
      --release --target aarch64-apple-darwin
  fi

  swiftc "${COMMON_FLAGS[@]}" "${FRAMEWORKS[@]}" \
    -DKURO_HAS_IMAGE_CORE \
    -import-objc-header "$ROOT/shared/image-core/include/kuro_image.h" \
    "$IMAGE_CORE_LIB" \
    "${SOURCES[@]}" \
    -o "$TMP/tools_test"
else
  swiftc "${COMMON_FLAGS[@]}" "${FRAMEWORKS[@]}" \
    "${SOURCES[@]}" \
    -o "$TMP/tools_test"
fi

"$TMP/tools_test"
