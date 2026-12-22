#!/usr/bin/env bash
for argument in "$@"; do
  case "$argument" in
    -out:*|/out:*|-OUT:*|/OUT:*) : > "${argument#?????}" ;;
    *.a|*.lib) : > "$argument" ;;
  esac
done
exit 0
