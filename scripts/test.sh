#!/bin/bash
# Runs all tests:
#   1. the pure logic in Sources/Core, compiled together with Tests/main.swift
#   2. the update helper script, with stand-ins for the system tools (needs python3)
# Usage: bash scripts/test.sh
set -euo pipefail

cd "$(dirname "$0")/.." || exit 1

mkdir -p build
swiftc -swift-version 5 \
  -module-name ClearDeskTests \
  Sources/Core/*.swift Tests/main.swift \
  -o build/cleardesk-tests
build/cleardesk-tests

if command -v python3 >/dev/null 2>&1; then
  python3 Tests/update_helper_test.py
else
  echo "python3 not found: skipping the update helper tests"
fi
