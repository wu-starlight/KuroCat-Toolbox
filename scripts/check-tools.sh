#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

swiftc -swift-version 5 -O -module-cache-path "$TMP/cache" \
  "$ROOT/Sources/Tools/ToolModel.swift" "$ROOT/tests/tools/main.swift" \
  -o "$TMP/tools_test"
"$TMP/tools_test"
