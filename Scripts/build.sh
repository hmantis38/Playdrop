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
xcrun --sdk iphoneos swiftc -swift-version 5 -parse-as-library -target "$target" -sdk "$SDK" \
    -O -whole-module-optimization -module-name Playdrop -module-cache-path .build/cache \
    -F "$slice" -framework Python -framework JavaScriptCore -import-objc-header App/Bridge.h \
    -Xlinker -rpath -Xlinker @executable_path/Frameworks \
    App/*.swift .build/Bridge.o -o "$app/Playdrop"
for framework in "$app"/Frameworks/*.framework; do
    codesign --force --sign - --timestamp=none "$framework"
done
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict "$app"
xcrun lipo -verify_arch arm64 "$app/Playdrop"
xcrun otool -L "$app/Playdrop" | grep '@rpath/Python.framework/Python'
plutil -lint "$app/Info.plist"
(
    cd .build
    ditto -c -k --norsrc --keepParent Payload "Playdrop.zip"
    unzip -tq Playdrop.zip
    mv Playdrop.zip ../dist/Playdrop.ipa
)
echo "Ready for SideStore at $PWD/dist/Playdrop.ipa"
