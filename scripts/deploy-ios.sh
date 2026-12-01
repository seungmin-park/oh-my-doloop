#!/bin/bash
# install-ios.sh가 복사해 둔 작업 폴더에서 Release로 빌드하고 연결된 iPhone에 설치한다. 직접 부르지 않는다.
set -euo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
src="$(cd "$(dirname "$0")/.." && pwd)"
derived="$src/../derived"
installed="$src/../installed.mobileprovision"
cd "$src"
# 빌드는 iPhone 없이도 되므로 기기부터 확인한다. 설치하지 못할 때 새 프로파일만 받아 두는 일이 없게 한다.
list=$(mktemp)
xcrun devicectl list devices --json-output "$list" >/dev/null
device=$(python3 -c 'import json,sys; d=[x for x in json.load(open(sys.argv[1]))["result"]["devices"] if x.get("hardwareProperties",{}).get("platform")=="iOS"]; print(d[0]["identifier"] if d else "")' "$list")
rm -f "$list"
[[ -n "$device" ]] || { echo "연결된 iPhone이 없습니다(케이블 또는 같은 Wi-Fi)." >&2; exit 1; }
xcodegen generate --quiet
xcodebuild -project Doloop.xcodeproj -scheme DoloopiOS -configuration Release \
  -destination "generic/platform=iOS" -derivedDataPath "$derived" -allowProvisioningUpdates build | tail -3
app="$derived/Build/Products/Release-iphoneos/Doloop.app"
xcrun devicectl device install app --device "$device" "$app"
# 실제로 설치된 서명의 만료일을 refresh-ios.sh가 보도록 설치에 성공한 뒤에만 남긴다.
cp "$app/embedded.mobileprovision" "$installed"
echo "설치했습니다."
