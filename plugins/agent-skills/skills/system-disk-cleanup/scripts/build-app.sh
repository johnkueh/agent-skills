#!/bin/bash
set -euo pipefail
umask 077
dir=$(cd "$(dirname "$0")" && pwd -P)
root=$(dirname "$dir")
out="${1:?Pass a destination directory for DiskLens.app}"
mkdir -p "$out"
out=$(cd "$out" && pwd -P)
if [[ -e "$out/DiskLens.app" || -L "$out/DiskLens.app" ]]; then
  printf 'DiskLens.app already exists in %s. Choose an empty destination.\n' "$out" >&2
  exit 1
fi
scratch=$(mktemp -d "${TMPDIR:-/tmp}/DiskLensBuild.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT
app="$scratch/DiskLens.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Helpers" "$contents/Resources"
cp -X "$root/App/Info.plist" "$contents/Info.plist"
plutil -lint "$contents/Info.plist" >/dev/null
sources=("$dir"/{Storage,Scanner,Analysis,Review,Activity}.swift)
target="$(uname -m)-apple-macos14.0"
options=(-swift-version 5 -target "$target" -whole-module-optimization -O -import-objc-header "$dir/bulk.h")
printf 'Building the storage browser…\n'
/usr/bin/xcrun swiftc "${options[@]}" -parse-as-library "${sources[@]}" "$root"/App/*.swift -o "$contents/MacOS/DiskLens"
printf 'Building the scanner…\n'
/usr/bin/xcrun swiftc "${options[@]}" "${sources[@]}" "$dir/main.swift" -o "$contents/Helpers/disklens"
cat "$dir/bulk.h" "${sources[@]}" "$dir/main.swift" | /usr/bin/shasum -a 256 | cut -c1-20 >"$contents/Resources/scanner-version"
printf 'Rendering the app icon…\n'
/usr/bin/xcrun swiftc -swift-version 5 "$root/AssetTools/Icon.swift" -o "$scratch/draw"
"$scratch/draw" "$scratch/DiskLens.iconset"
/usr/bin/iconutil --convert icns --output "$contents/Resources/DiskLens.icns" "$scratch/DiskLens.iconset"
/usr/bin/codesign --force --sign - -i com.johnkueh.DiskLens.cli "$contents/Helpers/disklens"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict --deep "$app"
/usr/bin/ditto --norsrc --noextattr "$app" "$out/DiskLens.app"
/usr/bin/codesign --verify --strict --deep "$out/DiskLens.app"
printf 'Built %s/DiskLens.app\n' "$out"
