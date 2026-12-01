#!/bin/bash
# install-ios.sh가 복사해 둔 작업 폴더에서 Release로 빌드하고 연결된 iPhone에 설치한다. 직접 부르지 않는다.
set -euo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
src="$(cd "$(dirname "$0")/.." && pwd)"
derived="$src/../derived"
cd "$src"
xcodegen generate --quiet
xcodebuild -project Doloop.xcodeproj -scheme DoloopiOS -configuration Release \
  -destination "generic/platform=iOS" -derivedDataPath "$derived" -allowProvisioningUpdates build | tail -3
list=$(mktemp)
xcrun devicectl list devices --json-output "$list" >/dev/null
device=$(python3 -c 'import json,sys; d=[x for x in json.load(open(sys.argv[1]))["result"]["devices"] if x.get("hardwareProperties",{}).get("platform")=="iOS"]; print(d[0]["identifier"] if d else "")' "$list")
rm -f "$list"
[[ -n "$device" ]] || { echo "연결된 iPhone이 없습니다(케이블 또는 같은 Wi-Fi)." >&2; exit 1; }
xcrun devicectl device install app --device "$device" "$derived/Build/Products/Release-iphoneos/Doloop.app"
echo "설치했습니다."
