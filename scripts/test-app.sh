#!/bin/bash
# 앱의 오늘 화면 규칙(TodayModel) 테스트. Xcode가 필요하다.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate --quiet
xcodebuild test -project Doloop.xcodeproj -scheme DoloopAppTests -destination "platform=macOS" -derivedDataPath build CODE_SIGNING_ALLOWED=NO 2>&1 \
  | grep -E "✔|✘|error:|Test run|TEST (SUCCEEDED|FAILED)|\*\* " || true
test "${PIPESTATUS[0]}" -eq 0
