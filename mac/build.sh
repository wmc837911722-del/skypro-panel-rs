#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.cargo/bin:$PATH"
out="$PWD/.build/peripheral"
export CARGO_TARGET_DIR="$out/target"
cargo build --locked --release --lib --manifest-path Cargo.toml
app="$out/Skypro Panel.app"
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Panel</string>
<key>CFBundleIdentifier</key><string>local.skypro.offline.preferences</string>
<key>CFBundleName</key><string>Skypro Panel</string>
<key>CFBundleShortVersionString</key><string>0.0.4</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
swiftc -O -whole-module-optimization -Xlinker -dead_strip -swift-version 5 -warnings-as-errors \
    -parse-as-library -D RUST_PANEL -import-objc-header panel.h -L "$CARGO_TARGET_DIR/release" \
    -lpanel_core mac/Localization.swift mac/Anchor.swift mac/Preferences.swift \
    -o "$app/Contents/MacOS/Panel"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
"$app/Contents/MacOS/Panel" --check-panel
