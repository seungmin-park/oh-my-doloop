// 비행 기록, 방문한 공항, 지구본. Mac과 iPhone이 같이 쓴다.
const logState = {
  tab: ["log", "airports", "globe"].includes(mockParams.get("tab")) ? mockParams.get("tab") : "log",
  filter: "all", order: "new", picked: mockParams.get("flight"), notes: {}, mono: false, tint: false, flat: false, lon: 130, lat: 28,
};
const isMac = Boolean(document.querySelector(".device--mac"));
const dayText = (date) => `${Number(date.slice(5, 7))}월 ${Number(date.slice(8))}일`;
const addClock = (start, minutes) => {
  const sum = Number(start.slice(0, 2)) * 60 + Number(start.slice(3)) + minutes;
  return `${String(Math.floor(sum / 60) % 24).padStart(2, "0")}:${String(sum % 60).padStart(2, "0")}`;
};
const flown = FLIGHT_LOG.filter((f) => f.result !== "abandoned");
const shown = () => FLIGHT_LOG.filter((f) => logState.filter === "all" || f.result === logState.filter)
  .sort((a, b) => (logState.order === "new" ? -1 : 1) * a.date.localeCompare(b.date));
const setButtons = (name, label, options) => `<div class="segmented" role="group" aria-label="${label}">${options.map(([id, text]) => `<button data-log-set="${name}" data-value="${id}" aria-pressed="${logState[name] === id}">${text}</button>`).join("")}</div>`;

const ticket = (f) => `<li><button class="ticket" data-flight-id="${f.id}" aria-pressed="${logState.picked === f.id}" style="--label: ${colorOf(f.items)}"><span class="ticket__main"><span class="ticket__route lcd">${f.from}<svg class="ticket__plane" viewBox="0 0 24 24" aria-hidden="true"><path d="${PLANE_PATH}" transform="rotate(90 12 12)"/></svg><span class="sr-only">에서</span>${f.to}</span><span class="row__context">${escapeHtml(itemTitles(f.items))}</span></span><span class="ticket__stub"><span>${dayText(f.date)}</span><span>${durationText(f.flying)}</span><span class="result result--${f.result}">${RESULT_NAME[f.result]}</span></span></button></li>`;
const logList = () => `<div class="log-filters"><div class="chips">${[["all", "모두"], ...Object.entries(RESULT_NAME)].map(([id, name]) => `<button class="chip" data-log-set="filter" data-value="${id}" aria-pressed="${logState.filter === id}">${name}</button>`).join("")}</div>${setButtons("order", "정렬", [["new", "최근순"], ["old", "오래된순"]])}</div>
  ${shown().length ? `<ul class="tickets">${shown().map(ticket).join("")}</ul>` : '<p class="empty__text">조건에 맞는 비행이 없습니다.</p>'}`;

function detail() {
  const f = FLIGHT_LOG.find((x) => x.id === logState.picked);
  if (!f) return '<div class="empty"><p class="empty__title">비행을 골라 주세요</p><p class="empty__text">좌석, 시각, 메모를 볼 수 있습니다.</p></div>';
  const [a, b] = [airport(f.from), airport(f.to)];
  const late = f.actual - f.planned;
  return `<div class="log-detail">${passRoute(a, b)}
    <div class="log-detail__map">${flightMap({ center: alongRoute(a, b, 0.5), span: Math.max(500, flightKm(a, b) * 2.8), height: 200, pins: [{ ...a, named: true }, { ...b, named: true }], routes: [{ from: a, to: b, progress: f.progress, color: colorOf(f.items) }], label: `${a.city}에서 ${b.city}까지 항로` })}</div>
    <ul class="flight-tags">${itemTags(f.items)}</ul>
    ${facts([["결과", RESULT_NAME[f.result]], ["날짜", dayText(f.date)], ["좌석", f.seat], ["거리", kmText(f.km)], ["출발", f.start], [f.result === "abandoned" ? "종료" : "도착", addClock(f.start, f.actual)], ["예상", durationText(f.planned)], ["실제", durationText(f.actual)], ["지연", f.result === "abandoned" ? "없음" : late > 0 ? durationText(late) : "정시"], ["진행률", `${Math.round(f.progress * 100)}%`]])}
    <label class="flight-note"><span>메모</span><textarea class="text-area" rows="3" data-flight-note placeholder="이 비행에서 남길 말">${escapeHtml(logState.notes[f.id] ?? f.note)}</textarea></label></div>`;
}

// 머문 시간은 착륙한 날부터 다음 비행으로 떠난 날까지로 센다.
function visits() {
  const map = new Map();
  flown.forEach((f, i) => {
    const seen = map.get(f.to) ?? { ...airport(f.to), first: f.date, count: 0, days: 0 };
    seen.count += 1;
    seen.days += (new Date(flown[i + 1]?.date ?? "2026-12-23") - new Date(f.date)) / 86400000;
    map.set(f.to, seen);
  });
  return [...map.values()].reverse();
}
const airportList = () => {
  const list = visits();
  return `<div class="log-map">${flightMap({ center: { lat: 31.5, lon: 128 }, span: 2300, height: 300, pins: list.map((a) => ({ ...a, named: true })), label: "방문한 공항 지도" })}</div>
  <h2 class="section__title">공항 ${list.length}곳</h2><ul class="airports">${list.map((a) => `<li class="airport-row"><span class="lcd">${a.code}</span><span class="row__main"><span class="row__title">${a.city}</span><span class="row__context">${dayText(a.first)}에 처음, ${a.count}번 방문</span></span><span class="row__meta">${a.days}일 머묾</span></li>`).join("")}</ul>`;
};
const toggle = (key, name) => `<div class="panel-line"><span>${name}</span><button class="switch" role="switch" aria-checked="${logState[key]}" aria-label="${name}" data-toggle="${key}"><span class="switch__thumb"></span></button></div>`;
const globeOnly = () => globeSvg({ lon0: logState.lon, lat0: logState.lat, flights: flown, mono: logState.mono === "mono", tint: logState.tint, flat: logState.flat });
const globeTab = () => `<div class="globe-page"><div class="globe-stage" tabindex="0" role="img" aria-label="지난 비행 ${flown.length}편이 그려진 지구본. 화살표 키로 돌립니다." data-globe>${globeOnly()}</div>
  <div class="globe-side">${facts([["비행", `${flown.length}편`], ["난 거리", kmText(FLIGHT_LOG.reduce((sum, f) => sum + f.km, 0))]])}
  <div class="panel-stack"><span>지구 모양</span><div class="segmented" role="group" aria-label="지구 모양">${[["real", "사실"], ["mono", "무채색"]].map(([id, name]) => `<button data-log-set="mono" data-value="${id}" aria-pressed="${(logState.mono || "real") === id}">${name}</button>`).join("")}</div></div>
  ${toggle("tint", "목록·묶음 색으로 칠하기")}${logState.tint ? `<ul class="flight-tags" aria-label="항로 색">${[...new Map(flown.map((f) => [groupOf(f.items[0]), f.items[0]]))].map(([name, id]) => `<li class="flight-tag" style="--label: ${colorOf([id])}">${name}</li>`).join("")}</ul>` : ""}${toggle("flat", "항로를 지표에 붙이기")}</div></div>`;

function drawLog() {
  const active = document.activeElement;
  const mark = active?.closest?.("[data-flight]") && [...active.attributes].filter((a) => a.name.startsWith("data-")).map((a) => `[${a.name}="${CSS.escape(a.value)}"]`).join("");
  const top = document.querySelector(".log-body")?.scrollTop ?? 0;
  const back = isMac ? "mac-flight.html" : "ios-flight.html";
  const body = { log: logList, airports: airportList, globe: globeTab }[logState.tab]();
  document.querySelector("[data-flight]").innerHTML = `<div class="log-page"><header class="flight-head"><a class="flight-back" href="${back}" aria-label="탑승 준비로">${mockIcon("left", "icon--sidebar")}</a><h1 class="screen-title flight-head__text">비행 기록</h1></header>
    <div class="log-tabs">${setButtons("tab", "비행 기록 보기", [["log", "비행"], ["airports", "공항"], ["globe", "지구본"]])}</div><div class="log-body">${body}</div></div>
    ${!isMac && logState.picked && logState.tab === "log" ? `<div class="log-sheet" role="dialog" aria-modal="true" aria-label="비행 상세"><button class="flight-back log-sheet__close" data-close-detail aria-label="닫기">${mockIcon("close", "icon--sidebar")}</button>${detail()}</div>` : ""}`;
  document.querySelector(".log-page").inert = Boolean(document.querySelector(".log-sheet"));
  document.querySelector(".log-body").scrollTop = top;
  const side = document.querySelector("[data-log-detail]");
  if (side) {
    side.innerHTML = detail();
    document.querySelector(".device").classList.toggle("has-detail", logState.tab === "log");
  }
  if (mark) document.querySelector(`[data-flight] ${mark}`)?.focus();
}
function closeDetail() {
  const id = logState.picked;
  logState.picked = null;
  drawLog();
  document.querySelector(`[data-flight-id="${id}"]`)?.focus();
}
document.addEventListener("click", (e) => {
  const button = e.target.closest("button");
  if (!button) return;
  const { logSet, value, toggle: key, flightId } = button.dataset;
  if (logSet) logState[logSet] = value;
  else if (key) logState[key] = !logState[key];
  else if (flightId) logState.picked = flightId;
  else if ("closeDetail" in button.dataset) return closeDetail();
  else return;
  drawLog();
  if (flightId && !isMac) document.querySelector("[data-close-detail]").focus();
});
document.addEventListener("input", (e) => {
  if (e.target.matches("[data-flight-note]")) logState.notes[logState.picked] = e.target.value;
});
const turnGlobe = (dx, dy) => {
  logState.lon -= dx;
  logState.lat = Math.max(-80, Math.min(80, logState.lat + dy));
  document.querySelector("[data-globe]").innerHTML = globeOnly();
};
document.addEventListener("pointerdown", (e) => {
  const stage = e.target.closest("[data-globe]");
  if (!stage) return;
  stage.setPointerCapture(e.pointerId);
  let [x, y] = [e.clientX, e.clientY];
  stage.onpointermove = (m) => {
    turnGlobe((m.clientX - x) * 0.4, (m.clientY - y) * 0.4);
    [x, y] = [m.clientX, m.clientY];
  };
  stage.onpointerup = stage.onpointercancel = () => { stage.onpointermove = null; };
});
document.addEventListener("keydown", (e) => {
  if (e.key === "Escape" && document.querySelector(".log-sheet")) closeDetail();
  const step = { ArrowLeft: [10, 0], ArrowRight: [-10, 0], ArrowUp: [0, 10], ArrowDown: [0, -10] }[e.key];
  if (!step || !e.target.closest("[data-globe]")) return;
  e.preventDefault();
  turnGlobe(...step);
});
if (isMac && !logState.picked) logState.picked = "f7";
