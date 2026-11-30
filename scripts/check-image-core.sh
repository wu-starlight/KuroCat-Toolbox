#!/usr/bin/env bash
# Rust image-core unit tests: dimension math, premultiplied-alpha resizing,
# output naming and the panic-safe C ABI.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

cargo test --locked --manifest-path "$ROOT/shared/image-core/Cargo.toml" "$@"
