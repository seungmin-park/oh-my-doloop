#!/bin/bash
# 앱의 오늘 화면 규칙(TodayModel) 테스트. Xcode가 필요하다. 테스트가 실패하면 0이 아닌 값으로 끝난다.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate --quiet
set +e
xcodebuild test -project Doloop.xcodeproj -scheme DoloopAppTests -destination "platform=macOS" -derivedDataPath build CODE_SIGNING_ALLOWED=NO 2>&1 \
  | grep -E "✔|✘|error:|Test run|TEST (SUCCEEDED|FAILED)|\*\* "
status=${PIPESTATUS[0]}
set -e
exit "$status"
