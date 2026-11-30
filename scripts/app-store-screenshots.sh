#!/usr/bin/env bash
# Replaced by scripts/capture-store-screenshots.sh (Release build, dedicated simulators, Apple's
# current sizes incl. the required iPhone 6.3", alpha check, manifest). Kept so old notes still work.
# The optional caption framer stays at scripts/frame-screenshots.py.
exec "$(dirname "$0")/capture-store-screenshots.sh" "$@"
