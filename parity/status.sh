#!/usr/bin/env bash
# Lists what changed on iOS since Android was last brought in step (the commit in parity/ANDROID_SYNCED_TO).
#   parity/status.sh           the commits and files
#   parity/status.sh --done    record that Android now matches the iOS sources at HEAD
set -euo pipefail
cd "$(dirname "$0")/.."
mark=parity/ANDROID_SYNCED_TO
since="$(cat "$mark")"
if ! git cat-file -e "$since^{commit}" 2>/dev/null; then
    echo "Commit $since isn't in this clone: fetch the full history first (git fetch --unshallow)." >&2
    exit 1
fi
if [[ "${1:-}" == "--done" ]]; then
    if [[ -n "$(git status --porcelain -- LoopingGame LoopingGameTests)" ]]; then
        echo "There are uncommitted iOS changes: commit them first, so the mark covers them." >&2
        exit 1
    fi
    git log -1 --format=%H -- LoopingGame LoopingGameTests > "$mark"
    echo "Marked Android as in step with $(cat "$mark")."
    exit 0
fi
# Multiplayer isn't on Android (docs/PARITY.md), so its files don't count.
paths=(LoopingGame LoopingGameTests ':!LoopingGame/Core/Duel' ':!LoopingGame/Core/Party'
    ':!LoopingGame/UI/Screens/Duel*' ':!LoopingGame/UI/Screens/Party*' ':!LoopingGame/UI/Screens/Multiplayer*'
    ':!LoopingGameTests/Duel*' ':!LoopingGameTests/Party*')
if git diff --quiet "$since" HEAD -- "${paths[@]}"; then
    echo "Android is in step with iOS: nothing to port since ${since:0:7}."
    exit 0
fi
echo "Changed on iOS since Android was last in step (${since:0:7}):"
echo
git log --no-merges --format='  %h %s' "$since..HEAD" -- "${paths[@]}"
echo
git diff --stat "$since" HEAD -- "${paths[@]}"
