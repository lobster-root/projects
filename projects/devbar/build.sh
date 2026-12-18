#!/bin/bash
# Збирає DevBar.app без Xcode (досить Command Line Tools) і проганяє тести логіки.
set -euo pipefail
cd "$(dirname "$0")"
OUT=build/DevBar.app
FLAGS=(-target arm64-apple-macosx15.0 -module-cache-path build/cache -enable-bare-slash-regex)
rm -rf "$OUT"; mkdir -p "$OUT/Contents/MacOS"
# Тести й застосунок незалежні, тож компілюємо їх одночасно.
swiftc "${FLAGS[@]}" Core.swift Tests/main.swift -o build/test & TESTS=$!
swiftc -O -parse-as-library "${FLAGS[@]}" Core.swift App.swift -o "$OUT/Contents/MacOS/DevBar" & APP=$!
wait $TESTS; wait $APP
build/test Tests/fake-docker "$@"
cat > "$OUT/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.devbar</string>
<key>CFBundleExecutable</key><string>DevBar</string>
<key>CFBundleName</key><string>DevBar</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleDevelopmentRegion</key><string>uk</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoads</key><true/></dict>
<key>NSLocalNetworkUsageDescription</key><string>Щоб перевіряти сервери у твоїй локальній мережі.</string>
</dict></plist>
P
plutil -lint -s "$OUT/Contents/Info.plist"
codesign -f -s - "$OUT"
codesign --verify --strict "$OUT"
echo "Готово: $OUT"
