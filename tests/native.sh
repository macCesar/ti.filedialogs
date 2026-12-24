#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
sdk="${1:-13.2.0.GA}"
iphone="$HOME/Library/Application Support/Titanium/mobilesdk/osx/$sdk/iphone"
slice=ios-arm64_x86_64-maccatalyst
frameworks="$iphone/Frameworks/TitaniumKit.xcframework/$slice"
kit="$frameworks/TitaniumKit.framework/Versions/A"
mac="$(xcrun --sdk macosx --show-sdk-path)"
minimum="$(xcrun vtool -arch "$(uname -m)" -show-build "$kit/TitaniumKit" | awk '/minos/ {print $2; exit}')"
work="$(mktemp -d)"
trap 'test ! -f "$work/check" || unlink "$work/check"; unlink "$work/TitaniumKit"; rmdir "$work"' EXIT
ln -s "$kit/Headers" "$work/TitaniumKit"
compile() {
  xcrun clang -fobjc-arc -fmodules -target "$(uname -m)-apple-ios${minimum}-macabi" \
  -isysroot "$mac" -iframework "$mac/System/iOSSupport/System/Library/Frameworks" \
  -isystem "$mac/System/iOSSupport/usr/include" -I "$iphone/include" -I "$work" -I ios/Classes \
  -include ios/TiFiledialogs_Prefix.pch "$@" \
  "$kit/TitaniumKit" -rpath "$frameworks" -framework UniformTypeIdentifiers -o "$work/check"
  "$work/check"
}
compile tests/files.m
compile tests/panels.m "ios/build/ti.filedialogs.xcframework/$slice/libti.filedialogs.a"
