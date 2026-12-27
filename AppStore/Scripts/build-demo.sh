#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p .build/appstore
run=$(mktemp -d "$PWD/.build/appstore/run.XXXXXXXX")
python3 AppStore/Demo/prepare.py "$run/project"
xcodebuild -project "$run/project/ImagoBook.xcodeproj" -scheme ImagoBook \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$run/derived" DEVELOPMENT_TEAM= build >"$run/build.log" || {
    tail -40 "$run/build.log" >&2
    exit 1
  }
echo "$run"
