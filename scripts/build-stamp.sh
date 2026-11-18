#!/bin/sh
# Writes BuildStamp.plist into the app bundle: configuration, commit, branch and date of the build for the debug menu
# (`BuildInfo` in SpacelyCore). Run on every build by the "Build stamp" phase of the app target (Project.swift).
set -eu

stamp="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/BuildStamp.plist"
# --no-optional-locks: `git status` must not take index.lock while the developer runs git commands during a build.
repo() { /usr/bin/git -C "$SRCROOT" --no-optional-locks "$@" 2>/dev/null; }

rm -f "$stamp"
plutil -create xml1 "$stamp"
plutil -insert Configuration -string "$CONFIGURATION" "$stamp"
plutil -insert Date -date "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$stamp"

# Not a git checkout (e.g. a source archive): the debug menu shows no commit.
commit=$(repo rev-parse --short HEAD) || exit 0
plutil -insert Commit -string "$commit" "$stamp"
branch=$(repo rev-parse --abbrev-ref HEAD) || branch=HEAD
[ "$branch" = HEAD ] || plutil -insert Branch -string "$branch" "$stamp"
if [ -n "$(repo status --porcelain)" ]; then dirty=YES; else dirty=NO; fi
plutil -insert HasLocalChanges -bool "$dirty" "$stamp"
