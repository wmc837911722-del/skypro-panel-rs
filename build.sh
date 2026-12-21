#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out="$PWD/.build/peripheral"
mkdir -p "$out"
export CARGO_TARGET_DIR="$out/target"
export PATH="$HOME/.cargo/bin:$PATH"
cargo build --locked --release --lib --manifest-path Cargo.toml
python3 bench/prepare.py
common=(-O -whole-module-optimization -Xlinker -dead_strip -swift-version 5 -warnings-as-errors -parse-as-library)
bridge=(-D RUST_PANEL -import-objc-header panel.h -L "$CARGO_TARGET_DIR/release" -lpanel_core)
swiftc "${common[@]}" "$out/baseline.swift" bench/work.swift -o "$out/baseline"
swiftc "${common[@]}" "${bridge[@]}" "$out/candidate.swift" bench/work.swift -o "$out/candidate"
for bin in baseline candidate; do
    "$out/$bin" contracts 1 > "$out/$bin.contracts"
done
cmp "$out/baseline.contracts" "$out/candidate.contracts"
echo 'PASS reference / Rust contract comparison'
