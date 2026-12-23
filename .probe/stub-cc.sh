#!/usr/bin/env bash
# Stands in for a C compiler of another system, for type checks that never
# link: every output is an empty file.
out=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift ;;
    -Fo*|/Fo*) out="${1#?Fo}" ;;
    --version|-v) echo "clang version 17.0.0"; exit 0 ;;
  esac
  shift
done
if [ -n "$out" ]; then : > "$out"; fi
exit 0
