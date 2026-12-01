#!/bin/bash
# iPhone에 Doloop을 설치한다. 케이블이나 같은 Wi-Fi로 연결된 iPhone이면 된다.
#   scripts/install-ios.sh              지금 빌드해 설치
#   scripts/install-ios.sh --schedule   설치하고, 서명이 끝나기 전에 자동으로 다시 설치하도록 등록(launchd)
#   scripts/install-ios.sh --unschedule 자동 재설치를 끈다
# launchd 작업은 Desktop 폴더를 읽을 수 없어서, 소스를 아래 작업 폴더로 복사해 그곳에서 빌드한다.
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$HOME/Library/Application Support/oh-my-doloop-build/ios"
label="app.ohmydoloop.refresh-ios"
plist="$HOME/Library/LaunchAgents/$label.plist"

if [[ "${1:-}" == "--unschedule" ]]; then
  launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
  rm -f "$plist"
  echo "자동 재설치를 껐습니다."
  exit 0
fi

[[ -f "$repo/Config/Local.xcconfig" ]] || { echo "Config/Local.xcconfig가 없습니다. Config/Local.example.xcconfig를 복사해 팀 id를 넣으세요." >&2; exit 1; }
mkdir -p "$work/src"
rsync -a --delete --exclude .git --exclude build --exclude '*.xcodeproj' --exclude .build --exclude .swiftpm "$repo/" "$work/src/"
"$work/src/scripts/deploy-ios.sh"

if [[ "${1:-}" == "--schedule" ]]; then
  launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
  cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key><string>$label</string>
	<key>ProgramArguments</key><array><string>$work/src/scripts/refresh-ios.sh</string></array>
	<key>StartCalendarInterval</key>
	<array>
		<dict><key>Hour</key><integer>9</integer><key>Minute</key><integer>0</integer></dict>
		<dict><key>Hour</key><integer>21</integer><key>Minute</key><integer>0</integer></dict>
	</array>
	<key>RunAtLoad</key><true/>
	<key>StandardOutPath</key><string>$HOME/Library/Logs/doloop-refresh.out</string>
	<key>StandardErrorPath</key><string>$HOME/Library/Logs/doloop-refresh.out</string>
</dict>
</plist>
PLIST
  launchctl bootstrap "gui/$(id -u)" "$plist"
  echo "자동 재설치를 켰습니다. 기록: ~/Library/Logs/doloop-refresh.log(결과), doloop-refresh.out(실행 출력)"
  echo "저장소를 고친 뒤에는 install-ios.sh를 다시 돌려야 자동 재설치도 새 소스를 씁니다."
fi
