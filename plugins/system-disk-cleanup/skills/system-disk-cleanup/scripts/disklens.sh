#!/bin/bash
set -euo pipefail
umask 077
source_path="$0"
while [[ -L "$source_path" ]]; do
  base=$(dirname "$source_path")
  source_path=$(readlink "$source_path")
  [[ "$source_path" = /* ]] || source_path="$base/$source_path"
done
dir=$(cd "$(dirname "$source_path")" && pwd -P)
cache="${DISKLENS_HOME:-$HOME/Library/Caches/DiskLens}"
sources=("$dir"/{Storage,Scanner,Analysis,Review,Activity,main}.swift)
key=$(cat "$dir/bulk.h" "${sources[@]}" | /usr/bin/shasum -a 256 | cut -c1-20)
for app in "$HOME/Applications/DiskLens.app" /Applications/DiskLens.app; do
  helper="$app/Contents/Helpers/disklens"
  if [[ -x "$helper" && -f "$app/Contents/Resources/scanner-version" && "$(cat "$app/Contents/Resources/scanner-version")" == "$key" ]]; then
    exec "$helper" "$@"
  fi
done
mkdir -p "$cache"
binary="$cache/disklens-$key"
if [[ ! -x "$binary" ]]; then
  /usr/bin/xcrun swiftc -O -whole-module-optimization -import-objc-header "$dir/bulk.h" "${sources[@]}" -o "$binary.$$"
  mv "$binary.$$" "$binary"
fi
exec "$binary" "$@"
