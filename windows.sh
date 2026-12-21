#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$HOME/.cargo/bin:$PATH"
export CARGO_TARGET_DIR="$PWD/.build/peripheral/target"
export CARGO_TARGET_X86_64_PC_WINDOWS_GNULLVM_LINKER=x86_64-w64-mingw32-clang
export CARGO_TARGET_AARCH64_PC_WINDOWS_GNULLVM_LINKER=aarch64-w64-mingw32-clang
for target in x86_64-pc-windows-gnullvm aarch64-pc-windows-gnullvm; do
    cargo build --release --locked --manifest-path Cargo.toml --target "$target" --bin panel
    file "$CARGO_TARGET_DIR/$target/release/panel.exe"
done
