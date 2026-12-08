#!/bin/bash
# 무료 계정의 7일 서명이 끝나기 전에 다시 설치한다. launchd가 하루 두 번 부른다.
# 남은 기간이 2일보다 많으면 아무것도 하지 않는다. 실패하면 Mac 알림을 띄우고 다음 차례에 다시 한다.
#   refresh-ios.sh --force   남은 기간과 상관없이 다시 설치
set -uo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
src="$(cd "$(dirname "$0")/.." && pwd)"
log="$HOME/Library/Logs/doloop-refresh.log"
# 빌드 산출물이 아니라 마지막으로 설치에 성공한 서명을 본다. 설치가 실패하면 이 파일은 그대로라 다음 차례에 다시 시도한다.
installed="$src/../installed.mobileprovision"
team=$(sed -n 's/^DEVELOPMENT_TEAM *= *//p' "$src/Config/Local.xcconfig" | tr -d '[:space:]')
note() {
  osascript -e "display notification \"$1\" with title \"Doloop 재설치\""
  echo "$(date '+%F %T') $1" >> "$log"
}

if [[ -f "$installed" && "${1:-}" != "--force" ]]; then
  expiry=$(security cms -D -i "$installed" 2>/dev/null | plutil -extract ExpirationDate raw -o - - 2>/dev/null)
  left=$(( $(date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$expiry" +%s) - $(date +%s) ))
  if (( left > 2 * 86400 )); then
    echo "$(date '+%F %T') 남은 기간 $(( left / 3600 ))시간, 건너뜀" >> "$log"
    exit 0
  fi
fi

# 낡은 프로파일을 지워 Xcode가 새 7일짜리를 받게 한다.
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
for file in "$profiles"/*; do
  [[ -f "$file" && -n "$team" ]] || continue
  if security cms -D -i "$file" 2>/dev/null | grep -q "$team.app.ohmydoloop"; then rm -f "$file"; fi
done

if out=$("$src/scripts/deploy-ios.sh" 2>&1); then
  note "다시 설치했습니다"
else
  echo "$out" | tail -20 >> "$log"
  note "재설치 실패: iPhone이 Mac과 같은 Wi-Fi에 있고 잠금이 풀려 있는지 확인하세요"
  exit 1
fi
