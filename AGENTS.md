# oh-my-doloop

제품 계획은 `plan.md`, 작업 목록은 `tasks.md`에 있다. `DoloopCore` 테스트는 `scripts/test-core.sh`로 돌린다. Xcode 없이 `swift test`만 실행하면 Swift Testing 매크로를 찾지 못한다.

앱 프로젝트는 `project.yml`에서 `xcodegen generate`로 만든다(`Doloop.xcodeproj`는 저장소에 넣지 않는다). 서명 팀은 `Config/Local.xcconfig`에 둔다(`Config/Local.example.xcconfig` 참고). 오늘 화면 규칙은 `scripts/test-app.sh`로 테스트한다. 설치는 `scripts/install-mac.sh`(Mac), `scripts/install-ios.sh [--schedule]`(iPhone, 자동 재설치 등록)로 한다. 디버그 빌드는 `DOLOOP_DATA_DIR=<폴더>`로 시험용 데이터 폴더(기기 id도 그 안에 두고, 화면·소리 설정은 `app.ohmydoloop.debug`에 따로 둔다)를, `DOLOOP_SYNC_DIR=<폴더>`로 시험용 동기화 폴더를 쓰고, `--sample`로 빈 저장소에 예시를 채운다.

## Code Review Rules

- 리뷰는 한국어로 작성한다. 이번 diff가 새로 만든 문제에 집중하고 발생 입력·실행 경로·영향과 변경 줄의 근거를 제시한다. 취향·서식·추측성 리팩터링은 지적하지 않는다.
- **동기화와 데이터 보존:** 변경 기록은 추가만 한다. 동시 수정, 삭제 후 수정, 오프라인 뒤 합치기에서 데이터가 사라지거나 기기별 결과가 달라지는 경로를 찾는다. 같은 항목은 필드별로 나중 것이 이겨야 한다. 전송 수단의 차이가 `SyncTransport` 밖으로 새지 않는지 본다.
- **루틴과 날짜 규칙:** 반복 규칙, 예외 요일, 신호등, 연속 기록, 과부하 계산의 날짜 경계와 시간대를 확인한다. 루틴 버전(`validAfter`)을 바꿔도 과거 기록과 통계가 달라지면 안 된다.
- **디자인 일관성:** 화면 파일에 색·크기 값을 직접 쓰지 않고 `design/tokens.css`와 `App/Shared/Theme.swift`의 값을 쓴다. 글꼴은 프리텐다드(비행 화면 LCD 스타일만 Doto 예외), 굵기는 Regular와 SemiBold만 쓴다. 글자·조작부 크기는 Mac과 iPhone이 다를 수 있고 `Theme.swift`에 함께 둔다. 제목·툴바·탭 막대·버튼은 시스템 것을 쓰고 직접 그리지 않는다. 참고한 앱의 코드, 이미지, 문구, 색 값을 가져오지 않는다.
- **계획 문서:** `plan.md`·`tasks.md`에는 결정과 작업만 적는다. 조사 근거, 출처, 결정 경위나 예외 기록을 적는 변경을 지적한다.
- **무료 계정 제약:** CloudKit, 원격 푸시처럼 무료 Apple 계정에서 못 쓰는 기능에 의존하는 변경을 지적한다. 조사 자료를 저장소에 넣는 변경도 지적한다.

## 리뷰 봇

- 구현과 로컬 검증 뒤 PR 전에 `/common-review`를 실행한다. 0단계는 모두 고치고 1단계는 고치거나 보류 이유를 남긴다.
- PR을 올리면 `pr-bot` 체크가 자동으로 돈다. `main`은 `pr-bot`이 통과하고 열린 스레드가 없어야 머지된다. `pr-bot`은 0단계 지적이 남았거나 draft·포크·봇 PR이면 실패한다. 0단계는 고쳐서 push하거나 오탐이면 근거를 답글로 달고, 스레드를 닫은 뒤 `pr-bot`을 다시 실행한다.
- 스레드마다 지적을 코드로 먼저 확인한다. 맞으면 고쳐서 push하고, 틀리면 근거를 답글로 달고 닫는다.
- `[사람 확인 필요]` 스레드는 에이전트가 닫지 않는다. 멈추고 사용자에게 보고한다.
- 수정 라운드는 최대 3번이다. 넘으면 멈추고 보고한다.
- 명령과 세부 절차는 `~/.claude/skills/common-review/references/responding.md`에 있다.
