#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="KuroCat-Toolbox"
APP_BUNDLE="$ROOT/${APP_NAME}.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"

echo "==> Building ${APP_NAME}.app..."
mkdir -p "$MACOS_DIR" "$RES_DIR"

cp "$ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"
# Localized Info.plist strings (permission prompt text) for zh-Hans / en / ru.
for lproj in "$ROOT"/Resources/*.lproj; do
    [ -d "$lproj" ] && cp -R "$lproj" "$RES_DIR/"
done

if [ -f "$ROOT/Resources/MenuBarIconTemplate.pdf" ]; then
    cp "$ROOT/Resources/MenuBarIconTemplate.pdf" "$RES_DIR/MenuBarIconTemplate.pdf"
fi

if [ -f "$ROOT/Resources/NotyIconTemplate.pdf" ]; then
    cp "$ROOT/Resources/NotyIconTemplate.pdf" "$RES_DIR/NotyIconTemplate.pdf"
fi

if [ -f "$ROOT/Resources/MaccyIconTemplate.pdf" ]; then
    cp "$ROOT/Resources/MaccyIconTemplate.pdf" "$RES_DIR/MaccyIconTemplate.pdf"
fi

if [ -f "$ROOT/Resources/crop_image_icon.pdf" ]; then
    cp "$ROOT/Resources/crop_image_icon.pdf" "$RES_DIR/crop_image_icon.pdf"
fi

if [ -f "$ROOT/Resources/ImageProcessorIconTemplate.pdf" ]; then
    cp "$ROOT/Resources/ImageProcessorIconTemplate.pdf" "$RES_DIR/ImageProcessorIconTemplate.pdf"
fi

if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
    cp "$ROOT/Resources/AppIcon.icns" "$RES_DIR/AppIcon.icns"
else
# Generate cute black cat AppIcon.icns using Python + iconutil
python3 - <<'PYEOF' "$RES_DIR"
import os, subprocess, sys
from PIL import Image, ImageDraw

res_dir = sys.argv[1]
iconset = os.path.join(res_dir, "AppIcon.iconset")
os.makedirs(iconset, exist_ok=True)

def make_icon(size):
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    s = size / 512.0

    # Rounded macOS squircle background (warm soft cream)
    pad = int(28 * s)
    rad = int(112 * s)
    d.rounded_rectangle([pad, pad, size - pad, size - pad], radius=rad, fill=(244, 242, 234, 255))

    # Matte black cat ears
    black = (22, 22, 26, 255)
    d.polygon([
        (118*s, 238*s), (132*s, 96*s), (222*s, 178*s)
    ], fill=black)
    d.polygon([
        (394*s, 238*s), (380*s, 96*s), (290*s, 178*s)
    ], fill=black)

    # Rounded head + upper shoulders
    d.ellipse([104*s, 152*s, 408*s, 398*s], fill=black)
    d.rounded_rectangle([140*s, 310*s, 372*s, 484*s], radius=int(72*s), fill=black)

    # Signature chartreuse eyes
    lime = (202, 242, 64, 255)
    d.ellipse([160*s, 232*s, 238*s, 298*s], fill=lime)
    d.ellipse([274*s, 232*s, 352*s, 298*s], fill=lime)

    # Vertical dark pupils
    d.ellipse([190*s, 244*s, 212*s, 286*s], fill=black)
    d.ellipse([300*s, 244*s, 322*s, 286*s], fill=black)

    # Delicate whiskers
    wcol = (225, 228, 232, 200)
    lw = max(1, int(4*s))
    for dy, tilt in [(0, -8), (18, 0), (36, 10)]:
        d.line([(132*s, (306+dy)*s), (76*s, (300+dy+tilt)*s)], fill=wcol, width=lw)
        d.line([(380*s, (306+dy)*s), (436*s, (300+dy+tilt)*s)], fill=wcol, width=lw)

    # Mini keyboard hint at bottom
    d.rounded_rectangle([118*s, 412*s, 394*s, 466*s], radius=int(14*s), fill=(30, 30, 34, 255))
    d.rounded_rectangle([128*s, 420*s, 174*s, 440*s], radius=int(5*s), fill=(246, 176, 39, 255))
    for i in range(5):
        x0 = (182 + i * 38) * s
        d.rounded_rectangle([x0, 420*s, x0 + 30*s, 440*s], radius=int(5*s), fill=(244, 242, 236, 255))
    d.rounded_rectangle([168*s, 444*s, 336*s, 458*s], radius=int(5*s), fill=(244, 242, 236, 255))
    d.rounded_rectangle([344*s, 444*s, 384*s, 458*s], radius=int(5*s), fill=(246, 176, 39, 255))

    return img

for sz in [16, 32, 128, 256, 512]:
    make_icon(sz).save(os.path.join(iconset, f"icon_{sz}x{sz}.png"))
    make_icon(sz * 2).save(os.path.join(iconset, f"icon_{sz}x{sz}@2x.png"))

subprocess.run(["iconutil", "-c", "icns", iconset, "-o", os.path.join(res_dir, "AppIcon.icns")], check=True)
import shutil
shutil.rmtree(iconset)
PYEOF
fi

SWIFT_SOURCES=(
    "$ROOT/Sources/KeyMap.swift"
    "$ROOT/Sources/InputEngine.swift"
    "$ROOT/Sources/CatPhysics.swift"
    "$ROOT/Sources/BeagleAtlas.swift"
    "$ROOT/Sources/CatRenderer.swift"
    "$ROOT/Sources/KeySound.swift"
    "$ROOT/Sources/CoatPatterns.swift"
    "$ROOT/Sources/Tools/ToolModel.swift"
    "$ROOT/Sources/Tools/FileMenuTool.swift"
    "$ROOT/Sources/Tools/HotKeyManager.swift"
    "$ROOT/Sources/Tools/ToolRailController.swift"
    "$ROOT/Sources/Tools/ShortcutRecorderView.swift"
    "$ROOT/Sources/Tools/StickyNotesCore.swift"
    "$ROOT/Sources/Tools/StickyNotesImages.swift"
    "$ROOT/Sources/Tools/StickyNotesMarkdown.swift"
    "$ROOT/Sources/Tools/StickyNotesEditor.swift"
    "$ROOT/Sources/Tools/StickyNotesUI.swift"
    "$ROOT/Sources/Tools/StickyNotesExtras.swift"
    "$ROOT/Sources/Tools/StickyNotesTool.swift"
    "$ROOT/Sources/Tools/ClipboardCore.swift"
    "$ROOT/Sources/Tools/ClipboardMonitor.swift"
    "$ROOT/Sources/Tools/ClipboardState.swift"
    "$ROOT/Sources/Tools/ClipboardUI.swift"
    "$ROOT/Sources/Tools/ClipboardTool.swift"
    "$ROOT/Sources/Tools/Screenshot/ScreenshotCore.swift"
    "$ROOT/Sources/Tools/Screenshot/CaptureSessionModel.swift"
    "$ROOT/Sources/Tools/Screenshot/AnnotationEngine.swift"
    "$ROOT/Sources/Tools/Screenshot/ScreenCaptureEngine.swift"
    "$ROOT/Sources/Tools/Screenshot/CaptureCanvasView.swift"
    "$ROOT/Sources/Tools/Screenshot/CaptureToolbarView.swift"
    "$ROOT/Sources/Tools/Screenshot/PinWindowManager.swift"
    "$ROOT/Sources/Tools/Screenshot/CaptureOverlayController.swift"
    "$ROOT/Sources/Tools/Screenshot/ScreenshotTool.swift"
    "$ROOT/Sources/Tools/ImageProcessor/ImageCodecBridge.swift"
    "$ROOT/Sources/Tools/ImageProcessor/ImageJobModel.swift"
    "$ROOT/Sources/Tools/ImageProcessor/SplitCompareCanvasView.swift"
    "$ROOT/Sources/Tools/ImageProcessor/BatchQueueStripView.swift"
    "$ROOT/Sources/Tools/ImageProcessor/ImageProcessorWindowController.swift"
    "$ROOT/Sources/Tools/ImageProcessor/ImageProcessorTool.swift"
    "$ROOT/Sources/OverlayWindow.swift"
    "$ROOT/Sources/NowPlayingMonitor.swift"
    "$ROOT/Sources/AppDelegate.swift"
    "$ROOT/Sources/main.swift"
)

COMMON_FLAGS=(
    -swift-version 5
    -Osize
    -framework AppKit
    -framework CoreGraphics
    -framework CoreImage
    -framework QuartzCore
    -framework IOKit
    -framework CoreAudio
    -framework AVFoundation
    -framework GameController
    -framework ApplicationServices
    -framework Carbon
    -framework SwiftUI
    -framework Combine
    -framework Vision
    -framework ImageIO
    -framework UniformTypeIdentifiers
    -Xlinker -weak_framework -Xlinker ScreenCaptureKit
)

IMAGE_CORE_MANIFEST="$ROOT/shared/image-core/Cargo.toml"
IMAGE_CORE_HEADER="$ROOT/shared/image-core/include/kuro_image.h"
IMAGE_CORE_LIB="$ROOT/shared/image-core/target/aarch64-apple-darwin/release/libkuro_image.a"

# Optional fast local build: KUROCAT_ARCH_ONLY=arm64 skips the Intel slice and
# reuses the arm64 binary directly. The default remains a full Universal app.
ARCH_ONLY="${KUROCAT_ARCH_ONLY:-}"
case "$ARCH_ONLY" in
    ""|"arm64") ;;
    *)
        echo "[ERROR] KUROCAT_ARCH_ONLY only supports 'arm64' (got: $ARCH_ONLY)." >&2
        exit 1
        ;;
esac

TMP_BIN_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_BIN_DIR"' EXIT

echo "==> Building shared/image-core arm64 staticlib (macOS 11.0+)..."
MACOSX_DEPLOYMENT_TARGET=11.0 cargo build \
    --manifest-path "$IMAGE_CORE_MANIFEST" \
    --locked --release --target aarch64-apple-darwin

echo "==> Compiling arm64 slice (macOS 11.0+) with image-core..."
swiftc "${COMMON_FLAGS[@]}" \
    -DKURO_HAS_IMAGE_CORE \
    -import-objc-header "$IMAGE_CORE_HEADER" \
    -target arm64-apple-macos11.0 \
    "${SWIFT_SOURCES[@]}" \
    "$IMAGE_CORE_LIB" \
    -o "$TMP_BIN_DIR/${APP_NAME}_arm64"

if [ "$ARCH_ONLY" = "arm64" ]; then
    echo "==> KUROCAT_ARCH_ONLY=arm64: skipping x86_64 slice."
    cp "$TMP_BIN_DIR/${APP_NAME}_arm64" "$MACOS_DIR/$APP_NAME"
else
    echo "==> Compiling x86_64 (Intel) slice (macOS 11.0+) without image-core..."
    swiftc "${COMMON_FLAGS[@]}" \
        -target x86_64-apple-macos11.0 \
        "${SWIFT_SOURCES[@]}" \
        -o "$TMP_BIN_DIR/${APP_NAME}_x86_64"

    echo "==> Creating Universal binary (arm64 + x86_64)..."
    lipo -create "$TMP_BIN_DIR/${APP_NAME}_arm64" "$TMP_BIN_DIR/${APP_NAME}_x86_64" -output "$MACOS_DIR/$APP_NAME"
fi
strip -x "$MACOS_DIR/$APP_NAME"
lipo -info "$MACOS_DIR/$APP_NAME"

# Now Playing reader (third_party/mediaremote-adapter, BSD-3). /usr/bin/perl loads the
# framework, which still reads MediaRemote on macOS 15.4+. Falls back to direct clang
# compilation when cmake is unavailable or KUROCAT_ARCH_ONLY=arm64 is used.
MRA_SRC="$ROOT/third_party/mediaremote-adapter"
MRA_BUILD="$TMP_BIN_DIR/mediaremote-adapter"
FRAMEWORKS_DIR="$CONTENTS/Frameworks"
rm -rf "$FRAMEWORKS_DIR/MediaRemoteAdapter.framework"
mkdir -p "$FRAMEWORKS_DIR"

if [ -z "$ARCH_ONLY" ] && command -v cmake >/dev/null 2>&1; then
    echo "==> Building MediaRemoteAdapter via cmake (universal, macOS 11.0+)..."
    cmake -S "$MRA_SRC" -B "$MRA_BUILD" -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0 >/dev/null
    cmake --build "$MRA_BUILD" -j 4 >/dev/null
    cp -R "$MRA_BUILD/MediaRemoteAdapter.framework" "$FRAMEWORKS_DIR/"
    cp "$MRA_BUILD/MediaRemoteAdapterTestClient" "$MACOS_DIR/"
else
    if [ "$ARCH_ONLY" = "arm64" ]; then
        MRA_ARCH_FLAGS=(-arch arm64)
        echo "==> Building MediaRemoteAdapter via clang (arm64, macOS 11.0+)..."
    else
        MRA_ARCH_FLAGS=(-arch arm64 -arch x86_64)
        echo "==> Building MediaRemoteAdapter via clang (universal, macOS 11.0+)..."
    fi
    MRA_FW="$FRAMEWORKS_DIR/MediaRemoteAdapter.framework"
    mkdir -p "$MRA_FW/Versions/A/Headers" "$MRA_FW/Versions/A/Resources"
    clang -dynamiclib -O2 -fobjc-arc -fvisibility=default \
        -mmacosx-version-min=11.0 "${MRA_ARCH_FLAGS[@]}" \
        -I"$MRA_SRC/include" -I"$MRA_SRC/src" \
        "$MRA_SRC/src/adapter/env.m" \
        "$MRA_SRC/src/adapter/get.m" \
        "$MRA_SRC/src/adapter/globals.m" \
        "$MRA_SRC/src/adapter/keys.m" \
        "$MRA_SRC/src/adapter/now_playing.m" \
        "$MRA_SRC/src/adapter/repeat.m" \
        "$MRA_SRC/src/adapter/seek.m" \
        "$MRA_SRC/src/adapter/send.m" \
        "$MRA_SRC/src/adapter/shuffle.m" \
        "$MRA_SRC/src/adapter/speed.m" \
        "$MRA_SRC/src/adapter/stream.m" \
        "$MRA_SRC/src/adapter/commands.m" \
        "$MRA_SRC/src/adapter/test.m" \
        "$MRA_SRC/src/private/MediaRemote.m" \
        "$MRA_SRC/src/utility/Debounce.m" \
        "$MRA_SRC/src/utility/helpers.m" \
        -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
        -install_name "@rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter" \
        -o "$MRA_FW/Versions/A/MediaRemoteAdapter"
    cp "$MRA_SRC/include/MediaRemoteAdapter.h" "$MRA_FW/Versions/A/Headers/"
    cat > "$MRA_FW/Versions/A/Resources/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>English</string>
    <key>CFBundleExecutable</key>
    <string>MediaRemoteAdapter</string>
    <key>CFBundleIdentifier</key>
    <string>com.vandenbe.MediaRemoteAdapter</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>MediaRemoteAdapter</string>
    <key>CFBundlePackageType</key>
    <string>FMWK</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1</string>
    <key>CFBundleVersion</key>
    <string>0.1.0</string>
</dict>
</plist>
PLIST
    ln -s A "$MRA_FW/Versions/Current"
    ln -s Versions/Current/MediaRemoteAdapter "$MRA_FW/MediaRemoteAdapter"
    ln -s Versions/Current/Headers "$MRA_FW/Headers"
    ln -s Versions/Current/Resources "$MRA_FW/Resources"

    clang -O2 -fobjc-arc -mmacosx-version-min=11.0 "${MRA_ARCH_FLAGS[@]}" \
        -I"$MRA_SRC/src/test" \
        "$MRA_SRC/src/test/main.m" \
        "$MRA_SRC/src/test/NowPlayingTest.m" \
        -framework Foundation -framework MediaPlayer \
        -o "$MACOS_DIR/MediaRemoteAdapterTestClient"
fi
cp "$MRA_SRC/bin/mediaremote-adapter.pl" "$RES_DIR/"
cp "$MRA_SRC/LICENSE" "$RES_DIR/mediaremote-adapter-LICENSE.txt"

# Keep a consistent signing identity across builds so macOS can match privacy grants.
# Switching identities can require granting Input Monitoring again. Order of preference:
#   1. $KUROCAT_SIGN_IDENTITY (CI imports the shared certificate and sets this)
#   2. Developer ID Application / Apple Development certificate in the keychain
#   3. Self-signed "KuroCat Code Signing" certificate (create once: scripts/create-macos-signing-cert.sh)
#   4. Ad-hoc (last resort — permission will be lost on every update)
SIGN_IDENTITY="${KUROCAT_SIGN_IDENTITY:-}"
if [ -z "$SIGN_IDENTITY" ]; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application:/{print $2; exit}')"
fi
if [ -z "$SIGN_IDENTITY" ]; then
    # Prefer the long-lived shared signing cert (matches CI so permissions survive updates)
    if security find-identity -p codesigning 2>/dev/null | grep -q '"KuroCat-Toolbox Code Signing"'; then
        SIGN_IDENTITY="KuroCat-Toolbox Code Signing"
    elif security find-identity -p codesigning 2>/dev/null | grep -q '"KuroCat Code Signing"'; then
        SIGN_IDENTITY="KuroCat Code Signing"
    fi
fi
if [ -z "$SIGN_IDENTITY" ]; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development:/{print $2; exit}')"
fi

# Sign nested code first with its own identifier, then the app itself. (`--deep` with
# `--identifier` would stamp com.wu-starlight.kurocat-toolbox onto the nested framework too.)
sign_bundle() {
    local identity="$1"
    codesign --force --sign "$identity" "$FRAMEWORKS_DIR/MediaRemoteAdapter.framework"
    codesign --force --sign "$identity" --identifier "com.wu-starlight.kurocat-toolbox.mediaremote-testclient" \
        "$MACOS_DIR/MediaRemoteAdapterTestClient"
    codesign --force --sign "$identity" --identifier "com.wu-starlight.kurocat-toolbox" "$APP_BUNDLE"
}

if [ -n "$SIGN_IDENTITY" ]; then
    echo "==> Signing with stable certificate: $SIGN_IDENTITY"
    sign_bundle "$SIGN_IDENTITY"
else
    echo "==> WARNING: no stable signing certificate found — signing ad-hoc." >&2
    echo "    Users will have to re-enable Input Monitoring after EVERY update." >&2
    echo "    Run scripts/create-macos-signing-cert.sh once to fix this." >&2
    if [ -n "${KUROCAT_REQUIRE_STABLE_SIGNATURE:-}" ]; then
        echo "[ERROR] KUROCAT_REQUIRE_STABLE_SIGNATURE is set: refusing to ship an ad-hoc build." >&2
        exit 1
    fi
    sign_bundle -
fi
echo "==> Designated requirement (what macOS uses to recognise KuroCat-Toolbox across updates):"
codesign -d -r- "$APP_BUNDLE" 2>&1 | grep -i designated || true

echo "==> Built successfully: $APP_BUNDLE"
