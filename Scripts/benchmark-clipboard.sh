#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if (( $# == 0 )); then set -- 10000 100000; fi

# Compile the original and modified stores into separate processes to isolate SQLite symbols.
baseline=${BASELINE:-ceb189f3}
out=build/clipboard-benchmark
mkdir -p "$out"
model=Tinycast/Features/Clipboard/Model
common=(
    -O -swift-version 6 -parse-as-library -target "$(uname -m)-apple-macosx26.0"
    "$model"/{ClipboardFilter,ClipboardFileKind,ColorValue,ColorFormat,ColorSpaces}.swift
    Tinycast/Platform/{Files/QuickLookPolicy,Images/ImageDerivative}.swift
    Scripts/ClipboardBenchmark/Benchmark.swift
)
git show "$baseline:$model/ClipboardStore.swift" > "$out/ClipboardStore.swift"
swiftc "${common[@]}" "$out/ClipboardStore.swift" -o "$out/original"
package=Packages/ClipboardPrivacy
swift build -c release --package-path "$package"
lib=$(swift build -c release --package-path "$package" --show-bin-path)
swiftc "${common[@]}" -D ENCRYPTED "$model/ClipboardStore.swift" \
    -I "$lib" -L "$lib" -lClipboardPrivacy -F "$lib" -framework SQLCipher \
    -Xlinker -rpath -Xlinker "$lib" -o "$out/encrypted"
"$out/original" "$@"
"$out/encrypted" "$@"
