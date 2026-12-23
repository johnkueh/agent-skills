#!/bin/bash
set -euo pipefail
umask 077
dir=$(cd "$(dirname "$0")" && pwd -P)
destination="$HOME/Applications/DiskLens.app"
mkdir -p "$HOME/Applications"
if [[ -L "$destination" ]] || [[ -e "$destination" && "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$destination/Contents/Info.plist" 2>/dev/null || true)" != com.johnkueh.DiskLens ]]; then
  printf 'The destination is occupied by a different app.\n' >&2
  exit 1
fi
stage=$(mktemp -d "$HOME/Applications/.DiskLensInstall.XXXXXXXX")
cleanup(){
  if [[ -d "$stage/previous.app" ]]; then
    if [[ ! -e "$destination" ]]; then
      mv "$stage/previous.app" "$destination"
    else
      printf 'Previous version kept at %s/previous.app\n' "$stage" >&2
      return
    fi
  fi
  rm -rf "$stage"
}
trap cleanup EXIT
"$dir/build-app.sh" "$stage"
if [[ -d "$destination" ]]; then mv "$destination" "$stage/previous.app"; fi
mv "$stage/DiskLens.app" "$destination"
if ! /usr/bin/codesign --verify --strict --deep "$destination"; then
  mv "$destination" "$stage/DiskLens.app"
  exit 1
fi
if [[ -d "$stage/previous.app" ]]; then
  backup=$(mktemp -d "${TMPDIR:-/tmp}/DiskLensPrevious.XXXXXXXX")
  mv "$stage/previous.app" "$backup/DiskLens.app"
  printf 'Previous version saved in %s\n' "$backup"
fi
printf 'Installed %s\n' "$destination"
printf 'Open DiskLens in Spotlight or run disklens app.\n'
