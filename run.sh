#!/bin/bash
set -e

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

if [ ! -d "ComicReader.app" ]; then
  ./build.sh
fi

if [ "$#" -gt 0 ]; then
  # Pass each path as its own --args value so spaces in filenames stay intact.
  OPEN_ARGS=()
  for path in "$@"; do
    OPEN_ARGS+=(--args "$path")
  done
  open -a "$ROOT/ComicReader.app" "${OPEN_ARGS[@]}"
else
  open "$ROOT/ComicReader.app"
fi