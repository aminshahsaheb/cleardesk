#!/bin/bash
# Compiles the pure logic in Sources/Core together with Tests/main.swift and runs it.
# Usage: bash scripts/test.sh
set -euo pipefail

cd "$(dirname "$0")/.."

mkdir -p build
swiftc -swift-version 5 \
  -module-name ClearDeskTests \
  Sources/Core/*.swift Tests/main.swift \
  -o build/cleardesk-tests
build/cleardesk-tests
