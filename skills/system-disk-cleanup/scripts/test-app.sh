#!/bin/bash
set -euo pipefail
umask 077
dir=$(cd "$(dirname "$0")" && pwd -P)
cd "$(dirname "$dir")"
scratch=$(mktemp -d "${TMPDIR:-/tmp}/DiskLensTest.XXXXXXXX")
scratch=$(cd "$scratch" && pwd -P)
trap 'rm -rf "$scratch"' EXIT
sources=(scripts/{Storage,Scanner,Analysis,Review,Activity}.swift)
ui=()
for file in App/*.swift; do
  if [[ "$file" != App/Application.swift ]]; then ui+=("$file"); fi
done
flags=(-swift-version 5 -target "$(uname -m)-apple-macos14.0" -whole-module-optimization -import-objc-header scripts/bulk.h)
/usr/bin/xcrun swiftc "${flags[@]}" -parse-as-library "${sources[@]}" "${ui[@]}" Tests/Flow.swift -o "$scratch/flow"
DISKLENS_HOME="$scratch/cache" DISKLENS_FLOW_CHECK=1 "$scratch/flow"
/usr/bin/xcrun swiftc "${flags[@]}" "${sources[@]}" scripts/main.swift -o "$scratch/cli"
DISKLENS_TEST_CLI="$scratch/cli" python3 scripts/test.py -v
