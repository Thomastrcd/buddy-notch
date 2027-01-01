#!/bin/bash
# Compiles the pure-logic sources with the test runner and runs it.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
xcrun swiftc -o build/tests tests/main.swift src/BuddyNotch/Core/HookInstaller.swift src/BuddyNotch/Core/Risk.swift src/BuddyNotch/Core/XPCurve.swift
build/tests
