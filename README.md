<p align="center"><img src="assets/readme/icon.png" width="112" alt="Doloop 아이콘: 해를 한 바퀴 돌고 나가는 비행운"></p>

<h1 align="center">oh-my-doloop</h1>

<p align="center"><b>오늘 할 일을 싣고 이륙해서, 착륙하면 끝낸 일로 처리합니다.</b><br>
할 일, 습관, 비행 집중 타이머를 합친 Mac·iPhone 앱입니다.</p>

<p align="center">
<img src="assets/readme/seat.jpg" width="24%" alt="좌석 3A에서 할 일로 발표 자료 초안 쓰기와 알고리즘 한 문제를 고른 화면">
<img src="assets/readme/pass.jpg" width="24%" alt="서울에서 제주까지 49분 비행의 탑승권. 고른 할 일이 적혀 있다">
<img src="assets/readme/flying.jpg" width="24%" alt="노을 진 구름 위를 나는 비행 화면. 27분 37초 남았다">
<img src="assets/readme/landing.jpg" width="24%" alt="제주에 도착해 이번 비행에서 한 일을 고르는 화면">
</p>

## 왜 만들었나

집중 시간을 비행 한 편으로 바꿔 주는 FocusFlight가 마음에 들었습니다. 그런데 비행을 마친 뒤에는 할 일 앱을 열어 그 일을 체크하고, 루틴 앱을 열어 습관을 또 체크해야 했습니다.

그래서 비행기에 할 일을 태우면 어떨까 생각했습니다. 오늘 할 일과 습관을 골라 좌석에 앉고, 날아가는 동안 그 일을 하고, 내리면서 끝낸 일을 처리합니다. 매일 쓰던 TickTick(할 일)과 마이루틴(습관)의 자리까지 이 앱 하나로 옮기는 것이 목표입니다.

## 비행 한 편

1. **목적지를 고릅니다.** 50분을 쓰고 싶으면 50분 안팎으로 갈 수 있는 공항이 나옵니다. 서울에서 제주까지는 49분입니다.
2. **좌석에 할 일을 싣습니다.** 오늘 남은 할 일과 습관이 목록에 뜨고, 여러 개를 고를 수 있습니다.
3. **표를 뜯고 이륙합니다.** 창밖 하늘은 출발 공항의 실제 해 높이에서 시작해 비행하는 동안 한 단계 바뀝니다.
4. **착륙하며 처리합니다.** 습관은 한 번 한 것으로 기록되고, 할 일은 끝냈다고 고른 것만 완료됩니다. 한 번 앉아서 끝나지 않는 일도 있어서, 할 일은 직접 고르게 했습니다.

다음 비행은 방금 내린 공항에서 출발합니다. 비행한 거리는 쌓여서 서울–뉴욕, 지구 한 바퀴, 달까지의 카드를 엽니다.

<p align="center">
<img src="assets/readme/today.jpg" width="24%" alt="오늘 화면. 지금 하늘 아래에 습관과 할 일이 시간대별로 놓여 있다">
<img src="assets/readme/stats.jpg" width="24%" alt="이달의 비행 22편을 지도에 그린 통계 화면">
<img src="assets/readme/habits.jpg" width="24%" alt="습관별 달력과 달성률을 보여 주는 통계 화면">
</p>
<p align="center"><img src="assets/readme/mac.png" width="80%" alt="Mac의 오늘 화면"></p>

<sub>화면 속 기록은 모두 예시 데이터입니다.</sub>

## 풀어야 했던 문제

### 서버 없이 두 기기를 맞추기

무료 Apple 계정으로는 CloudKit을 쓸 수 없습니다. 그래서 iCloud Drive 폴더에 파일을 주고받는 방식을 골랐습니다. 두 기기가 같은 파일을 고치면 충돌하므로, 기기마다 자기 폴더에 **새 파일을 추가하기만** 합니다.

- 모든 수정은 필드 하나 단위의 변경 기록으로 남습니다. Mac에서 제목을, iPhone에서 마감일을 고치면 둘 다 살아남습니다.
- 같은 필드를 고쳤으면 나중 것이 이깁니다. 기기 시계가 뒤로 가도 기록의 순서는 늘 앞으로만 갑니다.
- 한쪽에서 지운 항목은 다른 쪽에서 나중에 고쳐도 되살아나지 않습니다.
- 같은 묶음을 두 번 받거나 순서가 바뀌어도 결과가 같습니다.

코드: [`Sync/`](Packages/DoloopCore/Sources/DoloopCore/Sync) · 테스트: [`SyncTests.swift`](Packages/DoloopCore/Tests/DoloopCoreTests/SyncTests.swift)

### 습관을 고쳐도 지난 통계가 그대로이게 하기

"매일 달리기"를 "주 3회 달리기"로 바꾸면 지난달 달성률까지 새 규칙으로 계산되기 쉽습니다. 습관의 내용을 날짜가 있는 버전으로 나누고, 하루 기록에는 기록할 때의 내용을 함께 저장했습니다. 다른 기기의 수정이 늦게 도착해도 지난 기록은 바뀌지 않습니다.

코드: [`DoloopStore+Routines.swift`](Packages/DoloopCore/Sources/DoloopCore/Store/DoloopStore+Routines.swift) · 테스트: [`RoutineVersionTests.swift`](Packages/DoloopCore/Tests/DoloopCoreTests/RoutineVersionTests.swift)

### 비행 중에 기기를 바꿔도 시간이 맞게 하기

남은 시간을 저장하지 않습니다. 이륙, 일시 정지, 재개, 연장, 착륙을 사건으로 쌓고 시간과 거리는 볼 때마다 사건에서 계산합니다. iPhone에서 멈춘 비행을 Mac에서 이어도 멈춘 시간이 사라지지 않습니다.

코드: [`Flights.swift`](Packages/DoloopCore/Sources/DoloopCore/Model/Flights.swift) · 테스트: [`FlightTests.swift`](Packages/DoloopCore/Tests/DoloopCoreTests/FlightTests.swift)

### 하루가 끝나는 시각 정하기

새벽 1시에 읽은 책은 어제의 독서로 칩니다. 하루는 새벽 4시에 바뀝니다. 절대 시각에서 4시간을 빼면 서머타임이 바뀌는 날 어긋나서, 그 지역의 벽시계 시각으로 날짜를 정합니다.

## 구조

```mermaid
flowchart LR
  subgraph Mac
    MA[Mac 화면] --> MC[DoloopCore] --> MD[(SQLite)]
  end
  subgraph iPhone
    IA[iPhone 화면] --> IC[DoloopCore] --> ID[(SQLite)]
  end
  MC <-->|변경 기록 파일| F[(iCloud Drive 폴더)]
  IC <-->|변경 기록 파일| F
```

| 폴더 | 하는 일 |
|---|---|
| `Packages/DoloopCore` | 모델, 저장, 동기화, 반복·연속 기록·비행 규칙. 화면 코드가 없어 명령줄에서 테스트합니다 |
| `App/Shared` | 두 기기가 함께 쓰는 SwiftUI 화면, Metal 하늘, 합성한 기내 소리 |
| `App/Mac`, `App/iOS` | 창과 탭처럼 기기마다 다른 부분 |
| `plan.md`, `tasks.md` | 제품 규칙과 남은 작업 |

Swift 6, SwiftUI, Swift Charts, MapKit, SceneKit, Metal을 쓰고 외부 라이브러리는 [GRDB](https://github.com/groue/GRDB.swift) 하나입니다. 테스트는 334개입니다(코어 256, 앱 78).

## 실행하기

Xcode와 [XcodeGen](https://github.com/yonaskolb/XcodeGen)이 필요합니다.

```bash
scripts/test-core.sh    # 코어 테스트
xcodegen generate       # Doloop.xcodeproj 만들기
open Doloop.xcodeproj   # DoloopMac 또는 DoloopiOS 실행
```

예시 데이터로 보려면 스킴의 실행 인자에 `--sample`을, 환경 변수에 `DOLOOP_DATA_DIR=/tmp/doloop`을 넣습니다.

## 지금 상태

2026년 11월 23일에 시작했습니다. 할 일, 습관, 캘린더, 동기화, 비행, 통계를 만들었고 위젯, 잠금 화면 타이머, 백업이 남아 있습니다. 완성 기준은 2주 동안 TickTick과 마이루틴을 열지 않고 지내는 것이고, 아직 시작하지 않았습니다.

## 참고한 것과 만든 것

- **참고한 것:** 비행으로 집중한다는 발상과 탑승 흐름은 FocusFlight에서 왔습니다. 할 일과 습관 기능은 TickTick과 마이루틴을 분석해 참고했습니다. 비행 시간 계산, 연속 기록의 방패, 기억 곡선 간격, 습관 기록의 구조가 여기에 해당합니다.
- **만든 것:** 다른 앱의 코드, 그림, 소리, 문구는 쓰지 않았습니다. 하늘, 탑승권, 아이콘은 코드로 그리고 기내 소리는 앱에서 합성합니다.
- **AI 사용:** 무엇을 만들지와 제품 규칙은 제가 정했고, 코드는 Claude Code와 함께 썼습니다. 모든 PR은 리뷰 봇의 검사를 거칩니다.

개인용으로 만들었고 판매하거나 배포하지 않습니다. FocusFlight, TickTick, 마이루틴과 관계없는 프로젝트입니다.

## 공개 자원

[Pretendard](https://github.com/orioncactus/pretendard)(OFL) · [GRDB](https://github.com/groue/GRDB.swift)(MIT) · [OurAirports](https://ourairports.com/data/) 공항 목록(퍼블릭 도메인) · [Natural Earth](https://www.naturalearthdata.com/about/) 지구 그림(퍼블릭 도메인) · `design/`의 스케치에 쓴 Doto(OFL)

이 저장소의 코드에는 아직 라이선스를 정하지 않았습니다.
