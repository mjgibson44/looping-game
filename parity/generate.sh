#!/usr/bin/env bash
# Rebuilds parity/golden.txt from the iOS sources. Needs only a Swift 6 compiler (Linux or Mac), no Xcode.
#   parity/generate.sh                             rewrite golden.txt
#   parity/generate.sh --check                     fail if golden.txt is out of date (CI)
#   parity/generate.sh puzzle stacker 3 42         print one puzzle in full (game, tier, seed)
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
build="$root/build/parity"
app="$root/LoopingGame"
rm -rf "$build" && mkdir -p "$build/src"

# The rules and every game's logic, exactly as the app has them. Not the views, sound or Game Center.
sources=(
    "$app"/Core/Engine/{SeededRNG,Geometry}.swift
    "$app"/Core/MiniGame/*.swift
    "$app"/Core/Run/*.swift
    "$app"/Core/Daily/*.swift
    "$app"/Core/Persistence/{GameStatsStore,HighScoreStore,PracticeBestStore,RunLogStore}.swift
)
while IFS= read -r file; do sources+=("$file"); done < <(
    find "$app/Games" -name '*.swift' ! -name '*View.swift' ! -name '*Shapes.swift' ! -name '*Art.swift' | sort)

# Linux has no SwiftUI or CoreGraphics; Foundation has the few types the rules use.
for file in "${sources[@]}"; do
    sed -E 's/^import (SwiftUI|CoreGraphics|UIKit)$/import Foundation/' "$file" > "$build/src/$(basename "$file")"
done
# An empty stand-in for each game's view, which its descriptor mentions.
grep -hoE '[A-Za-z]+View\(ctx: ctx' "$app"/Games/*/*Game.swift | sed -E 's/\(.*//' | sort -u \
    | sed -E 's/(.*)/struct \1 { init(ctx: MiniGameContext) {} }/' > "$build/src/ViewStubs.swift"
# The number pad's tokens are logic that lives in a view file: take the two enums, up to the first view.
{ echo "import Foundation"; sed -n '/^enum PadSymbol/,/^\/\/\/ Renders/p' "$app/UI/Components/NumberPad.swift"; } > "$build/src/PadTokens.swift"
# So is how many piano keys there are.
echo "extension Sound { static let noteCount = $(grep -oE 'noteFrequencies: \[Double\] = \[[^]]+' "$app/Core/Audio/Sound.swift" | tr -cd ',' | wc -c) + 1 }" > "$build/src/NoteCount.swift"
cp "$root/parity/swift/shims/Stubs.swift" "$root/parity/swift/main.swift" "$build/src/"

"${SWIFTC:-swiftc}" -swift-version 5 -Onone -suppress-warnings -wmo -num-threads "$(getconf _NPROCESSORS_ONLN)" -o "$build/parity-dump" "$build"/src/*.swift

case "${1:-}" in
    puzzle) "$build/parity-dump" "$@" ;;
    --check)
        "$build/parity-dump" > "$build/golden.txt"
        if ! diff -u "$root/parity/golden.txt" "$build/golden.txt" | head -40 || ! cmp -s "$root/parity/golden.txt" "$build/golden.txt"; then
            echo "The iOS rules changed. Run parity/generate.sh, then bring Android in line (docs/PARITY.md)." >&2
            exit 1
        fi
        echo "golden.txt matches the iOS sources." ;;
    *) "$build/parity-dump" > "$build/golden.txt" && cp "$build/golden.txt" "$root/parity/golden.txt"
       echo "Wrote parity/golden.txt ($(wc -l < "$root/parity/golden.txt") lines)." ;;
esac
