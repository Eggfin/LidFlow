#!/bin/bash
set -eu
cd "$(dirname "$0")"
out="${1:-../LidFlow.app}"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/LidFlow.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
app="$tmp/LidFlow.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp Info.plist "$app/Contents/"
mkdir "$tmp/AppIcon.iconset"
swift Sources/Icon.swift "$tmp/AppIcon.iconset"
iconutil -c icns "$tmp/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
flags=(-target arm64-apple-macos13.0 -swift-version 5 -O)
guard="$app/Contents/Resources/LidFlowGuard"
swiftc "${flags[@]}" Sources/{Core,Guard}.swift -o "$guard"
codesign -fs - --options runtime --identifier local.lidflow.guard "$guard"
printf 'let guardDigest="%s"\n' "$(shasum -a 256 "$guard" | cut -d' ' -f1)" > "$tmp/Digest.swift"
swiftc "${flags[@]}" Sources/{Core,Authorization,Model,LidFlow}.swift "$tmp/Digest.swift" -o "$app/Contents/MacOS/LidFlow"
codesign -fs - --options runtime --identifier local.lidflow.app "$app"
codesign --verify --deep --strict "$app"
ditto "$app" "$out"
codesign --verify --deep --strict "$out"
