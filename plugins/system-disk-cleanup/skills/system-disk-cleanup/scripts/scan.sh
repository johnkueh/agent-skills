#!/bin/bash
set -euo pipefail
lens="$(cd "$(dirname "$0")" && pwd -P)/disklens.sh"
case "${1:-}" in
  --report) exec "$lens" findings ;;
  --top) exec "$lens" findings --under "${2:?directory required}" --limit "${3:-15}" ;;
  --refresh) shift ;;
esac
exec "$lens" scan "$@"
