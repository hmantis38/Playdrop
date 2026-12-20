#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export COPYFILE_DISABLE=1
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
mkdir -p .build/cache dist
python3 Scripts/prepare.py
app=".build/Payload/Playdrop.app"
slice=".build/python/Python.xcframework/ios-arm64"
target="arm64-apple-ios17.0"
echo "Compiling the app for iOS 17 and newer…"
xcrun --sdk iphoneos clang -fobjc-arc -O2 -target "$target" -isysroot "$SDK" \
    -F "$slice" -I "$slice/Python.framework/Headers" -c App/Bridge.m -o .build/Bridge.o
echo '["AppIntent"]' > .build/intent-protocols.json
printf '%s\n' "$PWD"/App/{Care,Setup}.swift > .build/intent-sources
echo "$PWD/.build/Playdrop.swiftconstvalues" > .build/intent-values
# Extract the action's constants in a dedicated pass, independent of whole-module optimization.
xcrun --sdk iphoneos swiftc -frontend -typecheck -swift-version 5 -parse-as-library -target "$target" -sdk "$SDK" \
    -const-gather-protocols-file "$PWD/.build/intent-protocols.json" \
    -emit-const-values-path "$PWD/.build/Playdrop.swiftconstvalues" \
    -module-name Playdrop -module-cache-path "$PWD/.build/iphone-cache" -import-objc-header App/Bridge.h \
    -primary-file "$PWD"/App/Care.swift "$PWD"/App/Setup.swift
xcrun --sdk iphoneos swiftc -swift-version 5 -parse-as-library -target "$target" -sdk "$SDK" \
    -O -whole-module-optimization -module-name Playdrop -module-cache-path "$PWD/.build/iphone-cache" \
    -F "$slice" -framework Python -framework JavaScriptCore -import-objc-header App/Bridge.h \
    -Xlinker -rpath -Xlinker @executable_path/Frameworks \
    App/*.swift .build/Bridge.o -o "$app/Playdrop"
tools="$DEVELOPER_DIR/Toolchains/XcodeDefault.xctoolchain"
processor=(--output "$PWD/$app" --toolchain-dir "$tools" --module-name Playdrop --sdk-root "$SDK"
    --xcode-version "$(xcodebuild -version | awk '/Build version/{print $3}')"
    --platform-family iOS --deployment-target 17.0 --target-triple "$target"
    --source-file-list "$PWD/.build/intent-sources" --swift-const-vals-list "$PWD/.build/intent-values"
    --deployment-aware-processing --no-app-shortcuts-localization)
# Older Xcode versions require the binary and bundle ID even for compile-time extraction.
help="$(xcrun appintentsmetadataprocessor --help 2>&1 || true)"
if [[ "$help" == *--binary-file* ]]; then processor+=(--binary-file "$PWD/$app/Playdrop"); fi
if [[ "$help" == *--bundle-identifier* ]]; then processor+=(--bundle-identifier app.playdrop.offline); fi
if [[ "$help" == *--compile-time-extraction* ]]; then processor+=(--compile-time-extraction); fi
xcrun appintentsmetadataprocessor "${processor[@]}"
grep -q PreparePlaydropUpdate "$app/Metadata.appintents/extract.actionsdata"
for framework in "$app"/Frameworks/*.framework; do
    codesign --force --sign - --timestamp=none "$framework"
done
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict "$app"
xcrun lipo "$app/Playdrop" -verify_arch arm64
xcrun otool -L "$app/Playdrop" | grep '@rpath/Python.framework/Python'
plutil -lint "$app/Info.plist"
(
    cd .build
    ditto -c -k --norsrc --keepParent Payload "Playdrop.zip"
    unzip -tq Playdrop.zip
    mv Playdrop.zip ../dist/Playdrop.ipa
)
echo "Ready for SideStore at $PWD/dist/Playdrop.ipa"
