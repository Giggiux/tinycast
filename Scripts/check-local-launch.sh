#!/bin/bash
# Signature verification alone misses dyld failures. Use TinycastLaunch's inert test-host path.
set -euo pipefail
app=${1:-build/DerivedData/Build/Products/Release/Tinycast.app}
codesign --verify --deep --strict "$app"
XCTestConfigurationFilePath=/dev/null "$app/Contents/MacOS/Tinycast" &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
sleep 3
if ! kill -0 "$pid" 2>/dev/null; then
    wait "$pid" || true
    echo "error: Tinycast exited during launch" >&2
    exit 1
fi
kill "$pid"
trap - EXIT
wait "$pid" 2>/dev/null || [[ $? == 143 ]]
echo "Tinycast stayed running in test-host mode."
