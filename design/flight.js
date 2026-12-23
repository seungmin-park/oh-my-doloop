// 비행 목업 공용: 공항, 거리 계산, 지도, 지구본, 탑승권. 화면은 flight-run.js와 flight-log.js가 그린다.
const AIRPORTS = [
  ["GMP", "서울", "김포", 37.558, 126.791], ["CJU", "제주", "제주", 33.511, 126.493],
  ["PUS", "부산", "김해", 35.179, 128.938], ["KWJ", "광주", "광주", 35.126, 126.809],
  ["RSU", "여수", "여수", 34.842, 127.617], ["KPO", "포항", "포항경주", 35.988, 129.42],
  ["FUK", "후쿠오카", "후쿠오카", 33.586, 130.451], ["KMJ", "구마모토", "구마모토", 32.837, 130.855],
  ["KOJ", "가고시마", "가고시마", 31.803, 130.719], ["KIX", "오사카", "간사이", 34.427, 135.244],
  ["NGO", "나고야", "주부", 34.858, 136.805], ["HND", "도쿄", "하네다", 35.552, 139.78],
  ["SDJ", "센다이", "센다이", 38.139, 140.917], ["CTS", "삿포로", "신치토세", 42.775, 141.692],
  ["OKA", "나하", "나하", 26.196, 127.646], ["TPE", "타이베이", "타오위안", 25.077, 121.233],
  ["PVG", "상하이", "푸둥", 31.143, 121.805], ["PEK", "베이징", "서우두", 40.08, 116.585],
  ["TAO", "칭다오", "자오둥", 36.36, 120.09], ["DLC", "다롄", "저우수이쯔", 38.965, 121.539],
  ["SHE", "선양", "타오셴", 41.64, 123.483], ["YNJ", "옌지", "차오양촨", 42.882, 129.451],
  ["HKG", "홍콩", "첵랍콕", 22.308, 113.918],
].map(([code, city, name, lat, lon]) => ({ code, city, name, lat, lon }));
const airport = (code) => AIRPORTS.find((a) => a.code === code);

const FLIGHT_RULE = { fixedMinutes: 15, speed: 800, min: 20, max: 180, step: 5, logMinutes: 5 };
const RAD = Math.PI / 180;
const flightKm = (a, b) => {
  const h = Math.sin(((b.lat - a.lat) * RAD) / 2) ** 2
    + Math.cos(a.lat * RAD) * Math.cos(b.lat * RAD) * Math.sin(((b.lon - a.lon) * RAD) / 2) ** 2;
  return 2 * 6371 * Math.asin(Math.sqrt(h));
};
const flightMinutes = (km) => Math.round(FLIGHT_RULE.fixedMinutes + (km / FLIGHT_RULE.speed) * 60);
const kmText = (km) => `${Math.round(km).toLocaleString("ko-KR")} km`;
const destinationsFrom = (code) => AIRPORTS.filter((a) => a.code !== code)
  .map((a) => {
    const km = flightKm(airport(code), a);
    return { ...a, km, minutes: flightMinutes(km) };
  })
  .filter((a) => a.minutes >= FLIGHT_RULE.min && a.minutes <= FLIGHT_RULE.max)
  .sort((a, b) => a.minutes - b.minutes);

// 색은 목록과 루틴 묶음에 정하고 항목이 따른다. 토큰 번호로만 들고 있는다.
const GROUP_COLOR = { 아침: 1, 저녁: 4, 집안일: 3, "여행 준비": 5 };
const groupOf = (id) => {
  const item = itemOf(id);
  return item?.kind === "task" ? item.list : item?.group;
};
const itemOf = (id) => MOCK_ITEMS.find((i) => i.id === id);
const colorOf = (items) => (items.length ? `var(--color-label-${GROUP_COLOR[groupOf(items[0])] ?? 2})` : "var(--color-text-tertiary)");
const itemTitles = (items) => {
  if (!items.length) return "연결한 일 없음";
  return `${itemOf(items[0])?.title ?? "지운 일"}${items.length > 1 ? ` 외 ${items.length - 1}개` : ""}`;
};
const itemTags = (items) => items.map((id) => `<li class="flight-tag" style="--label: ${colorOf([id])}">${escapeHtml(itemOf(id)?.title ?? "지운 일")}</li>`).join("");

/* 두 공항을 잇는 대권 위의 점 */
function alongRoute(a, b, t) {
  const v = ({ lat, lon }) => [Math.cos(lat * RAD) * Math.cos(lon * RAD), Math.cos(lat * RAD) * Math.sin(lon * RAD), Math.sin(lat * RAD)];
  const p = v(a);
  const q = v(b);
  const angle = Math.acos(Math.min(1, p[0] * q[0] + p[1] * q[1] + p[2] * q[2]));
  if (!angle) return { lat: a.lat, lon: a.lon };
  const [k, m] = [Math.sin((1 - t) * angle) / Math.sin(angle), Math.sin(t * angle) / Math.sin(angle)];
  const [x, y, z] = p.map((n, i) => k * n + m * q[i]);
  return { lat: Math.asin(z) / RAD, lon: Math.atan2(y, x) / RAD };
}

const PLANE_PATH = "M12 1.8c.9 0 1.5 1.1 1.5 2.6v4.4l8 5v2l-8-2.4v4.7l2.4 1.8v1.6L12 20.6l-3.9.9v-1.6l2.4-1.8v-4.7l-8 2.4v-2l8-5V4.4c0-1.5.6-2.6 1.5-2.6z";

/* 지도. 좌표 단위는 viewBox 안의 값이다. */
function flightMap({ center, span, width = 390, height = 300, radius = 0, pins = [], picked, routes = [], plane, label, satellite = false }) {
  const scale = width / span;
  const point = ({ lat, lon }) => [
    width / 2 + (lon - center.lon) * Math.cos(center.lat * RAD) * 111.3 * scale,
    height / 2 - (lat - center.lat) * 110.6 * scale,
  ];
  const path = (points) => points.map(([x, y], i) => `${i ? "L" : "M"}${x.toFixed(1)} ${y.toFixed(1)}`).join("");
  const land = LAND_REGION.map((ring) => `${path(ring.map(([lon, lat]) => point({ lat, lon })))}Z`).join("");
  const line = (route, from, to) => path(Array.from({ length: 25 }, (_, i) => point(alongRoute(route.from, route.to, from + ((to - from) * i) / 24))));
  const routeLines = routes.map((r) => `<path class="map__route" d="${line(r, 0, 1)}"/>${r.progress ? `<path class="map__flown" d="${line(r, 0, r.progress)}" style="--label: ${r.color}"/>` : ""}`).join("");
  const marks = pins.map((pin) => {
    const [x, y] = point(pin);
    if (x < 0 || x > width || y < 0 || y > height) return "";
    const on = pin.code === picked;
    return `<g class="map__pin ${on ? "is-picked" : ""}" ${pin.pick ? `data-dest="${pin.code}"` : ""}>${pin.pick ? `<circle class="map__hit" cx="${x}" cy="${y}" r="14"/>` : ""}<circle cx="${x}" cy="${y}" r="${on ? 5 : 3}"/>${on || pin.named ? `<text x="${x}" y="${y - 10}">${pin.code}</text>` : ""}</g>`;
  }).join("");
  let body = "";
  if (plane) {
    const route = routes[0];
    const [x, y] = point(alongRoute(route.from, route.to, plane.at));
    const near = plane.at > 0.98 ? [plane.at - 0.02, plane.at] : [plane.at, plane.at + 0.02];
    const [p, q] = near.map((t) => point(alongRoute(route.from, route.to, t)));
    const heading = Math.atan2(q[0] - p[0], p[1] - q[1]) / RAD;
    body = `<g transform="translate(${x} ${y}) rotate(${heading}) scale(1.3) translate(-12 -12)"><path class="map__plane" d="${PLANE_PATH}"/></g>`;
  }
  return `<svg class="map ${satellite ? "map--satellite" : ""}" viewBox="0 0 ${width} ${height}" preserveAspectRatio="xMidYMid slice" role="img" aria-label="${label}">
    <path class="map__land" d="${land}"/>
    ${radius ? `<circle class="map__radius" cx="${width / 2}" cy="${height / 2}" r="${radius * scale}"/>` : ""}
    ${routeLines}${marks}${body}</svg>`;
}

/* 지구본. 앞면만 채운다. 뒤로 넘어간 구간은 테두리를 따라 짧은 쪽으로 잇는다. */
function globeSvg({ lon0, lat0, flights, mono, tint, flat }) {
  const size = 320;
  const r = 150;
  const project = (lat, lon, lift = 1) => {
    const [sinLat, cosLat] = [Math.sin(lat * RAD), Math.cos(lat * RAD)];
    const [sin0, cos0] = [Math.sin(lat0 * RAD), Math.cos(lat0 * RAD)];
    const turn = (lon - lon0) * RAD;
    const depth = sin0 * sinLat + cos0 * cosLat * Math.cos(turn);
    return { x: cosLat * Math.sin(turn) * lift, y: (cos0 * sinLat - sin0 * cosLat * Math.cos(turn)) * lift, depth };
  };
  const place = ({ x, y }) => `${(size / 2 + x * r).toFixed(1)} ${(size / 2 - y * r).toFixed(1)}`;
  const land = LAND_WORLD.map((ring) => {
    const points = ring.map(([lon, lat]) => project(lat, lon));
    if (points.every((p) => p.depth < 0)) return "";
    // 보이는 점에서 시작하게 돌려 두면 숨은 구간이 배열 끝에서 갈라지지 않는다.
    const first = points.findIndex((p) => p.depth >= 0);
    const ordered = [...points.slice(first), ...points.slice(0, first), points[first]];
    const edge = [];
    let left = null;
    ordered.forEach((p, i) => {
      const prev = ordered[i - 1];
      if (prev && (prev.depth < 0) !== (p.depth < 0)) {
        const t = prev.depth / (prev.depth - p.depth);
        const angle = Math.atan2(prev.y + (p.y - prev.y) * t, prev.x + (p.x - prev.x) * t);
        if (p.depth < 0) left = angle;
        else {
          const turn = Math.atan2(Math.sin(angle - left), Math.cos(angle - left));
          for (let k = 0; k <= 16; k += 1) edge.push({ x: Math.cos(left + (turn * k) / 16), y: Math.sin(left + (turn * k) / 16) });
        }
      }
      if (p.depth >= 0) edge.push(p);
    });
    return `${edge.map((p, i) => `${i ? "L" : "M"}${place(p)}`).join("")}Z`;
  }).join("");
  const arcs = flights.map((f) => {
    const [a, b] = [airport(f.from), airport(f.to)];
    const height = flat ? 0 : Math.min(0.3, flightKm(a, b) / 6000);
    let pen = false;
    const d = Array.from({ length: 33 }, (_, i) => {
      const at = alongRoute(a, b, i / 32);
      const p = project(at.lat, at.lon, 1 + height * Math.sin((i / 32) * Math.PI));
      if (p.depth < 0) {
        pen = false;
        return "";
      }
      const step = `${pen ? "L" : "M"}${place(p)}`;
      pen = true;
      return step;
    }).join("");
    return `<path class="globe__casing ${tint ? "globe__casing--tint" : ""}" d="${d}"/><path class="globe__route" d="${d}" ${tint ? `style="stroke: ${colorOf(f.items)}"` : ""}/>`;
  }).join("");
  return `<svg class="globe ${mono ? "globe--mono" : ""}" viewBox="0 0 ${size} ${size}" aria-hidden="true"><circle class="globe__sea" cx="160" cy="160" r="${r}"/><path class="globe__land" d="${land}"/>${arcs}</svg>`;
}

/* 탑승권 */
const barcode = (seed) => {
  let x = 0;
  let bars = "";
  for (let i = 0; x < 200; i += 1) {
    const w = 1 + ((seed.charCodeAt(i % seed.length) * (i + 3)) % 4);
    if (i % 2 === 0) bars += `<rect x="${x}" y="0" width="${w}" height="36"/>`;
    x += w;
  }
  return `<svg class="pass__barcode" viewBox="0 0 200 36" preserveAspectRatio="none" aria-hidden="true">${bars}</svg>`;
};
const facts = (rows) => `<dl class="facts">${rows.map(([name, value]) => `<div><dt>${name}</dt><dd>${value}</dd></div>`).join("")}</dl>`;
const passRoute = (from, to) => `<div class="pass__route"><span class="pass__airport"><b class="lcd lcd--large">${from.code}</b>${from.city}</span><svg class="pass__plane" viewBox="0 0 24 24" aria-hidden="true"><path d="${PLANE_PATH}" transform="rotate(90 12 12)"/></svg><span class="pass__airport pass__airport--to"><b class="lcd lcd--large">${to.code}</b>${to.city}</span></div>`;
function boardingPass({ from, to, minutes, seat, items, date, torn = false }) {
  return `<article class="pass ${torn ? "is-torn" : ""}" aria-label="탑승권 ${from.city}에서 ${to.city}" style="--label: ${colorOf(items)}">
    <div class="pass__main">${passRoute(from, to)}
      ${facts([["날짜", date], ["좌석", seat], ["비행 시간", durationText(minutes)], ["거리", kmText(flightKm(from, to))]])}
      <ul class="flight-tags">${itemTags(items) || '<li class="flight-tag">연결한 일 없음</li>'}</ul></div>
    <div class="pass__stub">${barcode(`${from.code}${to.code}${seat}`)}</div>
  </article>`;
}

/* 지난 비행. 다음 출발지는 마지막 착륙 공항이라 앞 비행의 도착지와 이어진다. */
const FLIGHT_LOG = [
  { id: "f1", from: "GMP", to: "CJU", date: "2026-12-02", start: "07:10", seat: "3A", items: ["r2"], result: "done", paused: 0, extended: 0, note: "첫 비행. 창가가 조용했다." },
  { id: "f2", from: "CJU", to: "FUK", date: "2026-12-05", start: "20:30", seat: "7C", items: ["r4"], result: "done", paused: 4, extended: 0, note: "" },
  { id: "f3", from: "FUK", to: "KIX", date: "2026-12-08", start: "21:05", seat: "2F", items: ["t4", "r5"], result: "skipped", paused: 0, extended: 0, note: "" },
  { id: "f4", from: "KIX", to: "HND", date: "2026-12-12", start: "13:40", seat: "5D", items: ["t1"], result: "abandoned", paused: 2, extended: 0, flown: 0.31, note: "전화가 와서 멈춤" },
  { id: "f5", from: "KIX", to: "TPE", date: "2026-12-15", start: "09:00", seat: "1A", items: ["t1"], result: "done", paused: 6, extended: 10, note: "자료 정리를 거의 끝냈다." },
  { id: "f6", from: "TPE", to: "PVG", date: "2026-12-19", start: "10:20", seat: "4A", items: ["t4"], result: "done", paused: 12, extended: 0, note: "" },
  { id: "f7", from: "PVG", to: "GMP", date: "2026-12-21", start: "19:15", seat: "6C", items: ["r2", "r5"], result: "done", paused: 0, extended: 0, note: "" },
].map((f) => {
  const km = flightKm(airport(f.from), airport(f.to));
  const planned = flightMinutes(km);
  const flying = f.result === "abandoned" ? Math.round(planned * f.flown) : planned + f.extended;
  return { ...f, planned, flying, actual: flying + f.paused, progress: f.flown ?? 1, km: km * (f.flown ?? 1) };
});
const RESULT_NAME = { done: "달성", skipped: "건너뜀", abandoned: "포기" };
