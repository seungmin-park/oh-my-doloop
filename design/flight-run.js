// 비행 한 편의 흐름: 탑승 준비 → 좌석 → 탑승권 → 이륙 → 비행 → 착륙. Mac과 iPhone이 같이 쓴다.
const FLIGHT_KEY = "doloop-flight";
const SOUNDS = ["엔진 소리", "빗소리", "파도", "숲", "모닥불", "백색소음", "갈색소음", "잔잔한 피아노", "느린 신스"];
const PLACES = [["서해", 35.8, 125], ["남해", 34.2, 128], ["제주 해협", 33.9, 126.6], ["대한해협", 34.3, 129.6], ["동해", 38, 132], ["동중국해", 29.5, 125], ["규슈", 32.8, 131], ["혼슈", 35.4, 137.5], ["발해만", 38.7, 119.5], ["한반도", 36.5, 127.6], ["만주", 42, 126], ["타이완 해협", 24.5, 119.5], ["홋카이도", 43, 142.5]]
  .map(([name, lat, lon]) => ({ name, lat, lon }));
const freshFlight = (origin) => ({
  stage: "booking", origin, mode: "time", minutes: 50, dest: "CJU", query: "", seat: null, items: [], torn: false,
  events: [], speed: 60, view: "route", scenery: "cloud", awake: "auto", effects: true, sound: SOUNDS[0], volume: 60, panel: null, result: null,
});
let trip = freshFlight("GMP");
const demoStage = mockParams.get("stage");
const root = () => document.querySelector("[data-flight]");
const live = (text) => { document.querySelector("[data-live]").textContent = text; };

/* 상태는 사건에서 계산한다. 시계는 이륙·재개·연장에서 돌고 정지·도착에서 멈춘다. */
const from = () => airport(trip.origin);
const to = () => airport(trip.dest);
const tripKm = () => flightKm(from(), to());
const plannedMinutes = () => flightMinutes(tripKm());
const totalMinutes = () => plannedMinutes() + trip.events.reduce((sum, e) => sum + (e.type === "extend" ? e.minutes : 0), 0);
const lastType = () => trip.events.at(-1)?.type;
function clockMinutes(now) {
  let since = null;
  let ms = 0;
  let jumped = 0;
  trip.events.forEach((e) => {
    if (e.type === "jump") jumped += e.minutes;
    else if (["pause", "arrive"].includes(e.type)) {
      if (since !== null) ms += e.at - since;
      since = null;
    } else since = e.at;
  });
  if (since !== null) ms += now - since;
  return jumped + (ms / 60000) * trip.speed;
}
const elapsedMinutes = (now = Date.now()) => Math.min(totalMinutes(), clockMinutes(now));
const isPaused = () => lastType() === "pause";
const extending = () => elapsedMinutes() >= plannedMinutes();
const progress = () => Math.min(1, elapsedMinutes() / plannedMinutes());
const kmLeft = () => kmText(tripKm() * (1 - progress())).replace(" km", "");
const addEvent = (type, more = {}) => trip.events.push({ type, at: Date.now(), ...more });

function saveTrip() {
  if (MOCK_EMBED || demoStage) return;
  try {
    const stop = to();
    sessionStorage.setItem(FLIGHT_KEY, JSON.stringify({ ...trip, summary: `${from().city} → ${stop.city}` }));
  } catch {
    // 저장소를 못 쓰면 이 화면에서만 유지한다.
  }
}

const destRow = (a) => `<li><button class="dest" data-dest="${a.code}" aria-pressed="${a.code === trip.dest}"><span class="lcd">${a.code}</span><span class="row__main"><span class="row__title">${a.city}</span><span class="row__context">${a.name} 공항, ${kmText(a.km)}</span></span><span class="row__meta">${durationText(a.minutes)}</span></button></li>`;
const segmented = (name, label, value, options) => `<div class="segmented" role="group" aria-label="${label}">${options.map(([id, text]) => `<button data-set="${name}" data-value="${id}" aria-pressed="${id === value}">${text}</button>`).join("")}</div>`;
const head = (title, sub, back) => `<header class="flight-head">${back ? `<button class="flight-back" data-go="${back}" aria-label="뒤로">${mockIcon("left", "icon--sidebar")}</button>` : ""}<div class="flight-head__text"><p class="screen-sub">${sub}</p><h1 class="screen-title">${title}</h1></div>${back ? "" : `<a class="btn btn--anchor" href="${LOG_PAGE}">비행 기록</a>`}</header>`;
const LOG_PAGE = document.querySelector(".device--mac") ? "mac-flight-log.html" : "ios-flight-log.html";
const HOME_PAGE = document.querySelector(".device--mac") ? MAC_TODAY : "today.html?device=phone";

/* 탑승 준비 */
const minMinutes = () => Math.max(FLIGHT_RULE.min, Math.ceil((destinationsFrom(trip.origin)[0]?.minutes ?? 20) / 5) * 5);
const nearTime = () => destinationsFrom(trip.origin).filter((a) => Math.abs(a.minutes - trip.minutes) <= 10);
const listed = () => {
  if (trip.mode !== "search") return nearTime();
  const q = trip.query.trim().toLowerCase();
  return destinationsFrom(trip.origin).filter((a) => !q || `${a.city} ${a.name} ${a.code}`.toLowerCase().includes(q));
};
function setMinutes(value) {
  trip.minutes = Math.min(FLIGHT_RULE.max, Math.max(minMinutes(), value));
  const near = nearTime();
  if (!near.some((a) => a.code === trip.dest)) {
    trip.dest = [...near].sort((a, b) => Math.abs(a.minutes - trip.minutes) - Math.abs(b.minutes - trip.minutes))[0]?.code ?? null;
  }
}
const bookingMap = () => {
  const radius = ((trip.mode === "search" && trip.dest ? plannedMinutes() : trip.minutes) - FLIGHT_RULE.fixedMinutes) / 60 * FLIGHT_RULE.speed;
  const size = document.querySelector(".device--mac") ? { width: 580, height: 680 } : {};
  return flightMap({
    ...size, center: from(), span: Math.max(640, radius * 2.7), radius,
    pins: [{ ...from(), named: true }, ...destinationsFrom(trip.origin).map((a) => ({ ...a, pick: true }))],
    picked: trip.dest, routes: trip.dest ? [{ from: from(), to: to() }] : [], label: `${from().city}에서 갈 수 있는 공항`,
  });
};
const ruler = () => `<div class="ruler" role="slider" tabindex="0" aria-label="집중 시간" aria-orientation="vertical" aria-valuemin="${minMinutes()}" aria-valuemax="${FLIGHT_RULE.max}" aria-valuenow="${trip.minutes}" aria-valuetext="${durationText(trip.minutes)}">${[-15, -10, -5, 0, 5, 10, 15].map((d) => {
  const m = trip.minutes + d;
  const ok = m >= minMinutes() && m <= FLIGHT_RULE.max;
  return `<span class="ruler__tick ${d ? "" : "is-now"}" ${ok ? `data-minutes="${m}"` : ""}>${ok ? `${m}분` : ""}</span>`;
}).join("")}</div>`;
function bookingPanel() {
  if (trip.mode === "random") {
    return `<div class="draw"><div class="stepper-line"><button class="btn" data-shift="-5" aria-label="5분 줄이기">${mockIcon("rest")}</button><strong class="lcd lcd--large">${trip.minutes}</strong><span>분쯤</span><button class="btn" data-shift="5" aria-label="5분 늘리기">${mockIcon("plus")}</button></div>
      ${trip.dest ? `<ul class="dest-list">${destRow(destinationsFrom(trip.origin).find((a) => a.code === trip.dest))}</ul>` : ""}<button class="btn" data-draw>다른 곳 뽑기</button></div>`;
  }
  const list = listed();
  const rows = list.length ? `<ul class="dest-list" aria-label="목적지">${list.map(destRow).join("")}</ul>` : `<p class="empty__text">${trip.mode === "search" ? "찾는 공항이 비행 범위 안에 없습니다." : "이 시간에 닿는 공항이 없습니다. 시간을 바꿔 보세요."}</p>`;
  return trip.mode === "search"
    ? `<div class="booking__search"><input class="text-input" type="search" placeholder="도시나 공항 이름" aria-label="공항 찾기" value="${escapeHtml(trip.query)}" data-query><div data-results>${rows}</div></div>`
    : `<div class="booking__pick">${ruler()}${rows}</div>`;
}
const bookingView = () => `<div class="booking">${head(`${from().city} ${from().name}`, "지금 있는 공항")}
  <div class="booking__map">${bookingMap()}</div>
  <div class="booking__panel">${segmented("mode", "목적지 고르는 방법", trip.mode, [["time", "시간으로"], ["random", "무작위"], ["search", "검색"]])}${bookingPanel()}</div>
  <footer class="flight-foot"><button class="btn btn--primary btn--bar" data-go="seat" ${trip.dest ? "" : "disabled"}>${trip.dest ? `${to().city}까지 ${durationText(plannedMinutes())}, 좌석 고르기` : "목적지를 골라 주세요"}</button></footer></div>`;

/* 좌석 */
function seatView() {
  const seatButton = (id) => `<button class="seat ${trip.seat === id ? "is-picked" : ""}" data-seat="${id}" aria-pressed="${trip.seat === id}" aria-label="좌석 ${id}" ${trip.seat === id ? `style="--label: ${colorOf(trip.items)}"` : ""}>${trip.seat === id ? id : ""}</button>`;
  const rows = Array.from({ length: 9 }, (_, i) => i + 1).map((n) => `<div class="seat-row">${["A", "C"].map((c) => seatButton(n + c)).join("")}<span class="seat-row__n">${n}</span>${["D", "F"].map((c) => seatButton(n + c)).join("")}</div>`).join("");
  const choices = MOCK_ITEMS.filter((i) => isOnToday(i) && i.state === "empty")
    .map((i) => `<button class="chip chip--label" data-item="${i.id}" aria-pressed="${trip.items.includes(i.id)}" style="--label: ${colorOf([i.id])}">${escapeHtml(i.title)}</button>`).join("");
  return `<div class="seating">${head("좌석 고르기", `${from().city} → ${to().city}, ${durationText(plannedMinutes())}`, "booking")}
    <div class="seating__plane"><div class="plane-body"><div class="seat-row seat-row--head"><span>A</span><span>C</span><span></span><span>D</span><span>F</span></div>${rows}</div></div>
    <div class="seating__items">${trip.seat ? `<h2 class="popover__title">${trip.seat}에서 할 일</h2><div class="chips">${choices}</div>` : '<p class="screen-sub">좌석을 누르면 이번 비행에 할 일과 습관을 고릅니다.</p>'}</div>
    <footer class="flight-foot"><button class="btn btn--primary btn--bar" data-go="pass" ${trip.seat ? "" : "disabled"}>탑승권 받기</button></footer></div>`;
}

/* 탑승권과 이륙 */
const passView = () => `<div class="boarding">${head("탑승권", "체크인하고 표를 뜯으면 탑승합니다", trip.torn ? null : "seat").replace(/<a class="btn btn--anchor".*?<\/a>/, "")}
  <div class="boarding__body">${boardingPass({ from: from(), to: to(), minutes: plannedMinutes(), seat: trip.seat, items: trip.items, date: "12월 23일", torn: trip.torn })}</div>
  <footer class="flight-foot">${trip.checked ? '<button class="btn btn--primary btn--bar" data-tear>표 뜯기</button><button class="btn btn--bar" data-go="takeoff">바로 탑승</button>' : '<button class="btn btn--primary btn--bar" data-checkin>체크인</button>'}</footer></div>`;
const takeoffView = () => `<div class="takeoff"><svg class="takeoff__plane" viewBox="0 0 24 24" aria-hidden="true"><path d="${PLANE_PATH}"/></svg>
  <h1 class="large-title">${to().city}로 떠날 준비가 됐습니다</h1><p class="screen-sub">${durationText(plannedMinutes())} 동안 ${trip.items.length ? `‘${escapeHtml(itemTitles(trip.items))}’에만` : "한 가지에만"} 집중하세요.</p>
  <button class="btn btn--primary btn--wide" data-takeoff>이륙</button><button class="btn" data-go="pass">탑승권으로 돌아가기</button></div>`;

/* 비행 */
const clockText = (minutes) => {
  const s = Math.ceil(minutes * 60);
  return [s / 3600, (s % 3600) / 60, s % 60].map((n) => String(Math.floor(n)).padStart(2, "0")).join(":");
};
const nowAt = () => alongRoute(from(), to(), progress());
const placeName = () => {
  if (extending()) return `${to().city} 상공을 돌고 있습니다`;
  const at = nowAt();
  return `${[...PLACES].sort((a, b) => flightKm(at, a) - flightKm(at, b))[0].name} 부근`;
};
function skyMap(kind) {
  const route = { from: from(), to: to(), progress: progress(), color: colorOf(trip.items) };
  const wide = Boolean(document.querySelector(".device--mac, .is-landscape"));
  const [width, height] = wide ? [900, 760] : [390, 844];
  const middle = alongRoute(from(), to(), 0.5);
  const spans = { route: Math.max(tripKm() * (wide ? 2.4 : 1.6), 420), map: 260, satellite: 160 };
  return flightMap({
    center: kind === "route" ? middle : nowAt(), span: spans[kind], width, height, satellite: kind === "satellite",
    pins: kind === "satellite" ? [] : [{ ...from(), named: true }, { ...to(), named: true }],
    routes: kind === "satellite" ? [] : [route], plane: kind === "satellite" ? null : { at: progress() }, label: "비행 지도",
  });
}
const windowScene = () => (trip.scenery === "satellite" ? skyMap("satellite") : `<div class="clouds" aria-hidden="true">${Array.from({ length: 7 }, (_, i) => `<span class="cloud" style="--i: ${i}"></span>`).join("")}</div>`);
const scene = () => (trip.view === "window"
  ? `<div class="cabin"><div class="porthole"><div class="porthole__view" data-window>${windowScene()}</div></div></div>`
  : `<div class="sky-map" data-sky>${skyMap(trip.view)}</div>`);
function soundPanel() {
  return `<section class="flight-panel" aria-label="기내 소리"><div class="panel-line"><h2 class="popover__title">기내 소리</h2><button class="flight-back" data-panel="" aria-label="닫기">${mockIcon("close", "icon--sidebar")}</button></div>
    <div class="panel-line"><span>이륙·착륙 효과음</span><button class="switch" role="switch" aria-checked="${trip.effects}" aria-label="이륙·착륙 효과음" data-effects><span class="switch__thumb"></span></button></div>
    <label class="panel-line"><span>음량</span><input class="volume" type="range" min="0" max="100" value="${trip.volume}" data-volume></label>
    <div class="sound-grid">${SOUNDS.map((name) => `<button class="sound" data-sound="${name}" aria-pressed="${trip.sound === name}">${name}</button>`).join("")}</div></section>`;
}
const morePanel = () => `<section class="flight-panel" aria-label="비행 설정"><div class="panel-line"><h2 class="popover__title">비행 설정</h2><button class="flight-back" data-panel="" aria-label="닫기">${mockIcon("close", "icon--sidebar")}</button></div>
  <div class="panel-stack"><span>화면 항상 켜기</span>${segmented("awake", "화면 항상 켜기", trip.awake, [["on", "켬"], ["off", "끔"], ["auto", "자동"]])}<span class="screen-sub">자동은 저전력 모드에서 화면을 끕니다.</span></div>
  <div class="panel-stack"><span>창밖 풍경</span>${segmented("scenery", "창밖 풍경", trip.scenery, [["cloud", "구름"], ["satellite", "위성"]])}</div>
  ${trip.asking ? '<div class="panel-stack" role="group" aria-label="포기 확인"><span>비행을 포기할까요? 지금 있는 공항은 바뀌지 않습니다.</span><div class="panel-line"><button class="btn" data-ask="">계속 비행</button><button class="btn btn--danger" data-abandon>포기</button></div></div>' : '<button class="btn btn--danger panel-end" data-ask="1">비행 포기</button>'}</section>`;
const flightView = () => `<div class="inflight ${trip.view === "window" ? "inflight--window" : ""}">${scene()}
  <div class="inflight__top"><a class="btn btn--anchor" href="${HOME_PAGE}">${mockIcon("left")}<span>오늘</span></a>${segmented("view", "보기", trip.view, [["window", "창밖"], ["route", "항로"], ["map", "지도"]])}<span class="inflight__tools"><button class="tool" data-panel="sound" aria-label="기내 소리">${mockIcon("sound", "icon--sidebar")}</button><button class="tool" data-panel="more" aria-label="비행 설정">${mockIcon("more", "icon--sidebar")}</button></span></div>
  ${trip.panel === "sound" ? soundPanel() : trip.panel === "more" ? morePanel() : ""}
  <div class="inflight__board"><p class="board__place"><span data-place>${isPaused() ? "일시 정지했습니다" : placeName()}</span><span>${escapeHtml(itemTitles(trip.items))}</span></p>
    <div class="board__numbers"><div><span>남은 시간</span><b class="lcd lcd--large" role="timer" data-left>${clockText(totalMinutes() - elapsedMinutes())}</b></div><div><span>남은 거리</span><b class="lcd"><span data-km>${kmLeft()}</span> <span class="board__unit">km</span></b></div></div>
    <div class="board__bar" role="progressbar" aria-label="진행률" aria-valuemin="0" aria-valuemax="100" aria-valuenow="${Math.round(progress() * 100)}" style="--label: ${colorOf(trip.items)}" data-bar><span style="width: ${progress() * 100}%"></span></div>
    <div class="board__actions"><button class="hold" data-hold><span class="hold__fill"></span><span class="hold__text">길게 눌러 포기</span></button><button class="btn btn--primary" data-pause>${isPaused() ? "다시 비행" : "일시 정지"}</button></div></div></div>`;

/* 착륙 */
function landingView() {
  const { result } = trip;
  if (result === "abandoned") {
    const short = elapsedMinutes() < FLIGHT_RULE.logMinutes;
    return `<div class="landing"><h1 class="large-title">비행을 그만뒀습니다</h1><p class="screen-sub">${durationText(Math.floor(elapsedMinutes())) || "1분 미만"} 비행했습니다. ${short ? "5분이 안 돼 비행 기록에는 나오지 않습니다." : "비행 기록에 포기로 남습니다."} 지금 있는 공항은 그대로 ${from().city}입니다.</p><div class="landing__actions"><button class="btn btn--primary btn--bar" data-again>다시 탑승 준비</button></div></div>`;
  }
  const list = trip.items.length ? `<ul class="landing__items">${trip.items.map((id) => `<li class="row"><span class="status ${result === "done" ? "status--done" : result === "skipped" ? "status--skipped" : ""}">${mockIcon("check", "icon-check")}</span><span class="row__main"><span class="row__title">${escapeHtml(itemOf(id)?.title ?? "지운 일")}</span></span></li>`).join("")}</ul>` : "";
  return `<div class="landing"><p class="lcd lcd--large">${to().code}</p><h1 class="large-title">${to().city}에 도착했습니다</h1>
    ${facts([["비행 시간", durationText(Math.round(totalMinutes()))], ["거리", kmText(tripKm())], ["좌석", trip.seat]])}${list}
    <div class="landing__actions">${result ? `<p class="screen-sub">${result === "done" ? "달성으로 기록했습니다." : "건너뜀으로 기록했습니다."} 다음 비행은 ${to().city}에서 출발합니다.</p><button class="btn btn--primary btn--bar" data-next>다음 비행 준비</button><a class="btn btn--bar btn--center" href="${LOG_PAGE}">비행 기록 보기</a>`
    : `<button class="btn btn--primary btn--bar" data-result="done">달성</button><button class="btn btn--bar" data-result="skipped">건너뛰기</button><div class="landing__extend"><span class="screen-sub">더 하고 싶다면</span>${[5, 10, 15].map((m) => `<button class="chip" data-extend-flight="${m}">${m}분 연장</button>`).join("")}</div>`}</div></div>`;
}

const STAGES = { booking: bookingView, seat: seatView, pass: passView, takeoff: takeoffView, flight: flightView, landing: landingView };
let drawnStage = null;
function draw() {
  const focused = document.activeElement?.closest?.("[data-flight] button, [data-flight] .ruler");
  const mark = focused && [...focused.attributes].filter((a) => a.name.startsWith("data-")).map((a) => `[${a.name}="${CSS.escape(a.value)}"]`).join("");
  const wasRuler = focused?.classList.contains("ruler");
  const scroll = root().querySelector(".seating__plane")?.scrollTop ?? 0;
  root().innerHTML = STAGES[trip.stage]();
  const seats = root().querySelector(".seating__plane");
  if (seats) seats.scrollTop = scroll;
  const device = document.querySelector(".device");
  device.dataset.stage = trip.stage;
  if (drawnStage !== null && drawnStage !== trip.stage) {
    const title = root().querySelector("h1, [data-pause]");
    if (title?.tagName === "H1") title.tabIndex = -1;
    title?.focus();
  } else if (wasRuler) root().querySelector(".ruler")?.focus();
  else if (mark) root().querySelector(mark)?.focus();
  drawnStage = trip.stage;
  saveTrip();
}
function go(stage) {
  trip.stage = stage;
  trip.panel = null;
  draw();
}
function tickFlight() {
  if (trip.stage !== "flight" || isPaused()) return;
  if (elapsedMinutes() >= totalMinutes()) {
    // 늦게 알아챘어도 실제로 닿은 시각을 남긴다. 그래야 연장한 시간이 그대로 남는다.
    const now = Date.now();
    addEvent("arrive", { at: now - ((clockMinutes(now) - totalMinutes()) / trip.speed) * 60000 });
    go("landing");
    live(`${to().city}에 도착했습니다. 달성, 건너뛰기, 연장 중에서 골라 주세요.`);
    return;
  }
  const set = (key, text) => { root().querySelector(`[data-${key}]`).textContent = text; };
  set("left", clockText(totalMinutes() - elapsedMinutes()));
  set("km", kmLeft());
  set("place", placeName());
  const bar = root().querySelector("[data-bar]");
  bar.setAttribute("aria-valuenow", Math.round(progress() * 100));
  bar.firstElementChild.style.width = `${progress() * 100}%`;
  const sky = root().querySelector("[data-sky]");
  if (sky) sky.innerHTML = skyMap(trip.view);
  if (trip.view === "window" && trip.scenery === "satellite") root().querySelector("[data-window]").innerHTML = skyMap("satellite");
}

/* 포기: 누르고 있는 시간이 차야 실행한다. */
let holdTimer = null;
function startHold(button) {
  if (holdTimer) return;
  button.classList.add("is-holding");
  const ms = parseFloat(getComputedStyle(document.documentElement).getPropertyValue("--motion-hold"));
  holdTimer = setTimeout(() => {
    holdTimer = null;
    abandon();
  }, ms);
}
function abandon() {
  if (!isPaused()) addEvent("pause");
  trip.result = "abandoned";
  go("landing");
}
function endHold() {
  clearTimeout(holdTimer);
  holdTimer = null;
  document.querySelector(".is-holding")?.classList.remove("is-holding");
}
document.addEventListener("pointerdown", (e) => {
  const hold = e.target.closest("[data-hold]");
  if (hold && e.button === 0) startHold(hold);
});
["pointerup", "pointercancel", "blur"].forEach((name) => addEventListener(name, endHold));
document.addEventListener("pointerout", (e) => {
  if (e.target.closest?.("[data-hold]") && !e.relatedTarget?.closest?.("[data-hold]")) endHold();
});
document.addEventListener("keyup", endHold);
document.addEventListener("keydown", (e) => {
  const hold = e.target.closest?.("[data-hold]");
  if (hold && [" ", "Enter"].includes(e.key)) {
    e.preventDefault();
    startHold(hold);
  }
  if (e.key === "Escape" && trip.panel) {
    const opener = trip.panel;
    trip.panel = null;
    draw();
    root().querySelector(`[data-panel="${opener}"]`)?.focus();
  }
  const move = { ArrowUp: -5, ArrowDown: 5, ArrowLeft: -5, ArrowRight: 5, PageUp: -30, PageDown: 30 }[e.key];
  if (move && e.target.closest?.(".ruler")) {
    e.preventDefault();
    setMinutes(trip.minutes + move);
    draw();
  }
});
// 눈금자는 끌어서도 바꾼다. 끈 뒤의 누름은 눈금 선택으로 치지 않는다.
let rulerY = null;
let rulerMoved = false;
document.addEventListener("pointerdown", (e) => {
  rulerY = e.target.closest?.(".ruler") ? e.clientY : null;
  rulerMoved = false;
});
document.addEventListener("pointermove", (e) => {
  if (rulerY === null || !e.buttons) return;
  const row = parseFloat(getComputedStyle(document.documentElement).getPropertyValue("--size-wheel-row"));
  const steps = Math.trunc((rulerY - e.clientY) / row);
  if (!steps) return;
  rulerY -= steps * row;
  rulerMoved = true;
  setMinutes(trip.minutes + steps * 5);
  draw();
});
["pointerup", "pointercancel"].forEach((name) => document.addEventListener(name, () => { rulerY = null; }));
let wheelSum = 0;
document.addEventListener("wheel", (e) => {
  if (!e.target.closest?.(".ruler")) return;
  e.preventDefault();
  wheelSum += e.deltaY;
  if (Math.abs(wheelSum) < 30) return;
  setMinutes(trip.minutes + Math.sign(wheelSum) * 5);
  wheelSum = 0;
  draw();
}, { passive: false });
document.addEventListener("input", (e) => {
  if (e.target.matches("[data-volume]")) trip.volume = Number(e.target.value);
  if (e.target.matches("[data-query]")) {
    trip.query = e.target.value;
    const list = listed();
    root().querySelector("[data-results]").innerHTML = list.length ? `<ul class="dest-list" aria-label="목적지">${list.map(destRow).join("")}</ul>` : '<p class="empty__text">찾는 공항이 비행 범위 안에 없습니다.</p>';
  }
});

document.addEventListener("click", (e) => {
  if (rulerMoved) {
    rulerMoved = false;
    return;
  }
  // 떠 있는 창은 바깥을 누르면 닫힌다.
  if (trip.panel && e.target.closest("[data-sky], .cabin")) {
    trip.panel = null;
    draw();
    return;
  }
  const at = (key) => e.target.closest(`[data-${key}]`);
  const { dataset } = e.target.closest("button, [data-dest], [data-minutes], [data-speed]") ?? { dataset: {} };
  if (at("go")) go(dataset.go);
  else if (at("set")) {
    trip[dataset.set] = dataset.value;
    if (dataset.set === "mode" && trip.mode !== "search") setMinutes(trip.minutes);
    draw();
  } else if (at("minutes") || at("shift")) {
    setMinutes(dataset.minutes ? Number(dataset.minutes) : trip.minutes + Number(dataset.shift));
    draw();
  } else if (at("draw")) {
    const pool = nearTime().filter((a) => a.code !== trip.dest);
    if (pool.length) trip.dest = pool[Math.floor(Math.random() * pool.length)].code;
    draw();
  } else if (at("dest")) {
    trip.dest = dataset.dest;
    // 지도에서 고른 공항이 시간 목록에도 보이도록 시간을 맞춘다.
    if (!nearTime().some((a) => a.code === trip.dest)) trip.minutes = Math.max(minMinutes(), Math.round(plannedMinutes() / 5) * 5);
    draw();
  } else if (at("seat")) {
    trip.seat = dataset.seat;
    draw();
  } else if (at("item")) {
    const id = dataset.item;
    trip.items = trip.items.includes(id) ? trip.items.filter((i) => i !== id) : [...trip.items, id];
    draw();
  } else if (at("checkin")) {
    trip.checked = true;
    draw();
    root().querySelector("[data-tear]").focus();
  } else if (at("tear")) {
    const pass = root().querySelector(".pass");
    if (pass.classList.contains("is-torn")) return;
    pass.classList.add("is-torn");
    setTimeout(() => { if (trip.stage === "pass") go("takeoff"); }, matchMedia("(prefers-reduced-motion: reduce)").matches ? 0 : parseFloat(getComputedStyle(document.documentElement).getPropertyValue("--motion-tear")) + 300);
  } else if (at("takeoff")) {
    trip.events = [];
    addEvent("takeoff");
    go("flight");
  } else if (at("pause")) {
    addEvent(isPaused() ? "resume" : "pause");
    draw();
  } else if (at("panel")) {
    trip.panel = trip.panel === dataset.panel ? null : dataset.panel || null;
    trip.asking = false;
    draw();
  } else if (at("ask")) {
    trip.asking = Boolean(dataset.ask);
    draw();
    root().querySelector("[data-ask]").focus();
  } else if (at("abandon")) abandon();
  else if (at("sound")) {
    trip.sound = trip.sound === dataset.sound ? null : dataset.sound;
    draw();
  } else if (at("effects")) {
    trip.effects = !trip.effects;
    draw();
  } else if (at("result")) {
    trip.result = dataset.result;
    draw();
    root().querySelector("[data-next]").focus();
  } else if (at("extend-flight")) {
    addEvent("extend", { minutes: Number(dataset.extendFlight) });
    live("");
    go("flight");
  } else if (at("next") || at("again")) {
    const origin = at("next") ? trip.dest : trip.origin;
    trip = freshFlight(origin);
    trip.dest = null;
    setMinutes(50);
    go("booking");
  } else if (at("speed")) {
    // 속도를 바꿔도 지금까지 난 시간은 그대로 둔다.
    if (trip.stage === "flight") {
      const flown = elapsedMinutes();
      const paused = isPaused();
      const extended = trip.events.filter((x) => x.type === "extend");
      trip.events = [...extended.map((x) => ({ ...x, at: Date.now() })), { type: "takeoff", at: Date.now() }, { type: "jump", minutes: flown }];
      if (paused) addEvent("pause");
    }
    trip.speed = Number(dataset.speed);
    drawTools();
    draw();
  } else if (at("near-end") && trip.stage === "flight") {
    trip.events.splice(-1, 0, { type: "jump", minutes: Math.max(0, totalMinutes() - elapsedMinutes() - 2) });
    draw();
  } else if (at("turn")) {
    document.querySelector(".device").classList.toggle("is-landscape");
    draw();
  } else if (at("restart-flight")) {
    trip = freshFlight("GMP");
    draw();
  }
});

function drawTools() {
  const tools = document.querySelector("[data-flight-tools]");
  tools.innerHTML = `<div class="segmented" role="group" aria-label="시안 시계"><button data-speed="60" aria-pressed="${trip.speed === 60}">1초를 1분으로</button><button data-speed="1" aria-pressed="${trip.speed === 1}">실제 시간</button></div>
    <button class="btn" data-near-end>도착 2분 전으로</button>${document.querySelector(".device--phone") ? '<button class="btn" data-turn>가로·세로 바꾸기</button>' : ""}<button class="btn" data-restart-flight>처음부터</button>`;
}

function startFlight() {
  if (demoStage) {
    // 화면 모음에서 단계 하나를 바로 연다.
    const [stage, view] = demoStage.split("-");
    trip = { ...freshFlight("GMP"), stage, seat: "3A", items: ["r5"], view: view ?? "route" };
    if (stage === "booking") trip = freshFlight("GMP");
    if (["flight", "landing"].includes(stage)) {
      addEvent("takeoff");
      trip.events.push({ type: "jump", minutes: stage === "landing" ? plannedMinutes() : 21 });
      addEvent(stage === "landing" ? "arrive" : "takeoff");
    }
    if (MOCK_EMBED) trip.speed = 0;
  } else if (!MOCK_EMBED) {
    try {
      const saved = JSON.parse(sessionStorage.getItem(FLIGHT_KEY) ?? "null");
      if (saved?.stage) trip = { ...trip, ...saved, panel: null };
    } catch {
      // 저장값을 못 읽으면 처음부터 시작한다.
    }
  }
  drawTools();
  draw();
  setInterval(tickFlight, 1000);
}
