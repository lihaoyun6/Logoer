#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
test_dir=$(mktemp -d)
trap 'rm -rf "$test_dir"' EXIT
swiftc -parse-as-library Logoer/LogoWindow.swift Tests/LogoPlacementTests.swift -o "$test_dir/test-placement"
"$test_dir/test-placement" "$@"
