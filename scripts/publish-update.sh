#!/bin/bash
# Points installed apps at the release that was just published.
set -euo pipefail
BUILD="$GITHUB_RUN_NUMBER" scripts/make-appcast.sh "$1" "https://github.com/$GITHUB_REPOSITORY/releases/download/$VERSION/$1"
gh release view updates >/dev/null 2>&1 || gh release create updates --prerelease --title "Update feed" --notes "Read by the app to find new versions. Download the app from the newest release instead."
gh release upload updates appcast.xml --clobber
