#!/usr/bin/env bash
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
export HOMEBREW_NO_AUTO_UPDATE=1
export HOMEBREW_NO_ENV_HINTS=1
# Hardware::CPU.cores crashes when brew is spawned from sketchybar's exec
# (subprocess exit-status doesn't propagate in that context). Short-circuit it.
export HOMEBREW_DOWNLOAD_CONCURRENCY=16

TMP=$(mktemp -d "${TMPDIR:-/tmp}/brew_scan.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

# Formula and cask outdated checks are split so a cask-side crash
# (auto_updates_bundle_outdated? also hits the exit-status bug above)
# can't take down formula data with it. They're independent, so run them
# side by side instead of back to back.
brew outdated --formula --json=v2 >"$TMP/formula" 2>/dev/null &
brew outdated --cask --json=v2 >"$TMP/cask" 2>/dev/null &

BREW_VERSION=$(brew --version 2>/dev/null | head -1 | awk '{print $2}')
FI=$(brew list --formula -1 2>/dev/null | wc -l | tr -d ' ')
CI=$(brew list --cask -1 2>/dev/null | wc -l | tr -d ' ')
[[ "$FI" =~ ^[0-9]+$ ]] || FI=0
[[ "$CI" =~ ^[0-9]+$ ]] || CI=0

wait

# one jq pass per file for both the count and the entries
FORMULA_LINES=$(jq -r '.formulae[]? | "formula|\(.name)|\(.installed_versions[0])|\(.current_version)"' "$TMP/formula" 2>/dev/null)
CASK_LINES=$(jq -r '.casks[]? | "cask|\(.name)|\(.installed_versions[0])|\(.current_version)"' "$TMP/cask" 2>/dev/null)
FC=$(grep -c . <<<"$FORMULA_LINES")
CC=$(grep -c . <<<"$CASK_LINES")

echo "SUMMARY|$FC|$CC|$BREW_VERSION|$FI|$CI"
[[ -n "$FORMULA_LINES" ]] && echo "$FORMULA_LINES"
[[ -n "$CASK_LINES" ]] && echo "$CASK_LINES"
exit 0
