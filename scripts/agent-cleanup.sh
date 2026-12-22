#!/usr/bin/env bash
# agent-cleanup.sh - delete THIS repo's rebuildable Xcode/SwiftPM/Gradle build output.
#
# Usage: scripts/agent-cleanup.sh [build|merged] [--dry-run]
#        scripts/agent-cleanup.sh install     # add a local git post-merge hook on this machine
#
#   build   run after any build, test or archive (default)
#   merged  run once a PR for this repo is merged (same cleanup, plus `git worktree prune`)
#
# Safe to run any time:
#   - skips while xcodebuild / swift-build / xctest is running
#   - only removes build output that git ignores and does not track
#   - only removes Xcode derived data whose WorkspacePath is inside this repo
#   - always exits 0 so it can never break an agent hook
# Set AGENT_CLEANUP_DISABLE=1 to skip a run.
set -u

MODE="build"; DRY=0
for a in "$@"; do
  case "$a" in
    build|merged|install) MODE="$a" ;;
    --dry-run) DRY=1 ;;
  esac
done

[ "${AGENT_CLEANUP_DISABLE:-0}" = "1" ] && exit 0
ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
ROOT="$(cd "$ROOT" && pwd -P)"
LOG="$HOME/.cache/agent-cleanup.log"
mkdir -p "$(dirname "$LOG")" 2>/dev/null

if [ "$MODE" = "install" ]; then
  HOOK="$(cd "$ROOT" && git rev-parse --path-format=absolute --git-path hooks 2>/dev/null)/post-merge"
  mkdir -p "$(dirname "$HOOK")"
  if [ -f "$HOOK" ] && grep -q "agent-cleanup" "$HOOK"; then
    echo "post-merge hook already installed: $HOOK"
  else
    [ -f "$HOOK" ] || printf '#!/bin/sh\n' > "$HOOK"
    printf '\n# agent-cleanup\n[ -x "%s/scripts/agent-cleanup.sh" ] && "%s/scripts/agent-cleanup.sh" merged >/dev/null 2>&1 &\n' "$ROOT" "$ROOT" >> "$HOOK"
    chmod +x "$HOOK"
    echo "installed post-merge hook: $HOOK"
  fi
  exit 0
fi

# Never clean while a build or test run is in progress.
if pgrep -x xcodebuild >/dev/null 2>&1 || pgrep -x swift-build >/dev/null 2>&1 || pgrep -x xctest >/dev/null 2>&1; then
  echo "agent-cleanup: skipped, a build is running" >&2
  exit 0
fi

FREED=0
rm_dir() {
  local d="$1" k
  [ -e "$d" ] || return 0
  k="$(du -sk "$d" 2>/dev/null | cut -f1)"; k="${k:-0}"
  if [ "$DRY" = "1" ]; then
    echo "would remove $d ($((k/1024)) MB)" >&2
  else
    rm -rf "$d" 2>/dev/null
  fi
  FREED=$((FREED + k))
}

has_marker() {
  local f
  for f in "$1"/*.xcodeproj "$1"/*.xcworkspace "$1/Package.swift" "$1/build.gradle" "$1/build.gradle.kts"; do
    [ -e "$f" ] && return 0
  done
  return 1
}

# 1. In-repo build folders (ignored, untracked, next to an Xcode/SwiftPM/Gradle project).
while IFS= read -r d; do
  [ -n "$d" ] || continue
  has_marker "$(dirname "$d")" || continue
  [ -z "$(git -C "$ROOT" ls-files -- "$d" 2>/dev/null | head -1)" ] || continue
  git -C "$ROOT" check-ignore -q -- "$d" 2>/dev/null || continue
  rm_dir "$d"
done < <(find "$ROOT" -maxdepth 4 \( -name node_modules -o -name .git -o -name Pods \) -prune -o \
           -type d \( -name build -o -name DerivedData -o -name .build \) -print -prune 2>/dev/null)

# 2. Xcode derived data (default location and -derivedDataPath folders in temp dirs)
#    that belong to this repo, identified by the WorkspacePath in its info.plist.
owned_by_repo() {
  local plist="$1/info.plist" wp wd
  [ -f "$plist" ] || return 1
  wp="$(/usr/libexec/PlistBuddy -c 'Print :WorkspacePath' "$plist" 2>/dev/null)" || return 1
  wd="$(cd "$(dirname "$wp")" 2>/dev/null && pwd -P)" || wd="$(dirname "$wp")"
  case "$wd/$(basename "$wp")" in "$ROOT"|"$ROOT"/*) return 0 ;; esac
  return 1
}
is_derived_data() { [ -d "$1/Build" ] || [ -d "$1/Index.noindex" ] || [ -d "$1/SourcePackages" ]; }

for d in "$HOME"/Library/Developer/Xcode/DerivedData/*; do
  [ -d "$d" ] && owned_by_repo "$d" && rm_dir "$d"
done
for base in /private/tmp "${TMPDIR:-/private/tmp}"; do
  [ -d "$base" ] || continue
  while IFS= read -r p; do
    d="$(dirname "$p")"
    is_derived_data "$d" && owned_by_repo "$d" && rm_dir "$d"
  done < <(find "$base" -maxdepth 7 \( -name node_modules -o -name .git \) -prune -o -type f -name info.plist -print 2>/dev/null)
done

[ "$MODE" = "merged" ] && [ "$DRY" = "0" ] && git -C "$ROOT" worktree prune 2>/dev/null

MB=$((FREED / 1024))
LABEL="freed"; [ "$DRY" = "1" ] && LABEL="would free"
echo "agent-cleanup ($MODE): $LABEL ${MB} MB in $(basename "$ROOT")" >&2
[ "$DRY" = "0" ] && printf '%s %s %s freed=%sMB\n' "$(date '+%Y-%m-%dT%H:%M:%S')" "$MODE" "$ROOT" "$MB" >> "$LOG" 2>/dev/null
exit 0
