#!/bin/sh
set -eu

fixture=${0%/*}
staged="$fixture/staged-copy"
cat > "$staged"
if [ -p "$fixture/release" ]; then
    : > "$fixture/started"
    read -r line < "$fixture/release"
fi
cat "$staged"
