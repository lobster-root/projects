#!/bin/bash
# Збирає MacLoad.app з віджетами без Xcode (досить Command Line Tools).
set -euo pipefail
cd "$(dirname "$0")"
ID=local.macload
OUT=build/MacLoad.app
EXT=$OUT/Contents/PlugIns/MacLoadWidget.appex
TARGET=arm64-apple-macosx15.0
rm -rf build
mkdir -p "$OUT/Contents/MacOS" "$EXT/Contents/MacOS"

plist() { # файл, id, виконуваний файл, тип, додаткові ключі
cat > "$1" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$2</string>
<key>CFBundleExecutable</key><string>$3</string>
<key>CFBundleName</key><string>MacLoad</string>
<key>CFBundleDisplayName</key><string>MacLoad</string>
<key>CFBundlePackageType</key><string>$4</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleDevelopmentRegion</key><string>uk</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>$(date +%s)</string>
<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
<key>LSMinimumSystemVersion</key><string>15.0</string>
$5
</dict></plist>
P
plutil -lint -s "$1"; }

plist "$OUT/Contents/Info.plist" $ID MacLoad APPL '<key>LSUIElement</key><true/>' # без іконки в Dock
plist "$EXT/Contents/Info.plist" $ID.widget MacLoadWidget 'XPC!' \
 '<key>NSExtension</key><dict><key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict>'

swiftc -O -parse-as-library -target $TARGET Shared/*.swift App/*.swift -o "$OUT/Contents/MacOS/MacLoad"
swiftc -O -parse-as-library -application-extension -target $TARGET -module-name MacLoadWidget \
  Shared/*.swift Widget/*.swift -Xlinker -e -Xlinker _NSExtensionMain -o "$EXT/Contents/MacOS/MacLoadWidget"

# Віджети macOS запускає лише в пісочниці (sandbox). Підпис локальний, без акаунта розробника.
cat > build/sandbox.entitlements <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.app-sandbox</key><true/></dict></plist>
P
codesign -f -s - --entitlements build/sandbox.entitlements "$EXT"
codesign -f -s - --entitlements build/sandbox.entitlements "$OUT"
codesign --verify --deep --strict "$OUT"
echo "Готово: $OUT"
