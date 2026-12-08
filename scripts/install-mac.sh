#!/bin/bash
# Mac에 Doloop을 Release로 빌드해 /Applications에 넣는다. 쓰던 데이터는 그대로다.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate --quiet
derived="$HOME/Library/Application Support/oh-my-doloop-build/mac"
xcodebuild -project Doloop.xcodeproj -scheme DoloopMac -configuration Release \
  -destination "platform=macOS" -derivedDataPath "$derived" -allowProvisioningUpdates build | tail -3
osascript -e 'quit app "Doloop"' 2>/dev/null || true
rm -rf /Applications/Doloop.app
cp -R "$derived/Build/Products/Release/Doloop.app" /Applications/
echo "/Applications/Doloop.app에 설치했습니다."
