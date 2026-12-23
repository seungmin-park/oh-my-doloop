"""앱 아이콘을 그려 App/Shared/AppIcon.icon(Icon Composer 문서)에 쓴다. iPhone과 Mac이 같이 쓴다.

실행: python3 scripts/make-icon.py

모양: 해를 한 바퀴 돌고 나가는 비행운. 뒤로 지나가는 부분은 그늘지고 앞으로 올수록 굵어진다.
색은 하늘 색(design/tokens.css의 --sky-*)을 바탕으로 작은 크기에서도 읽히게 진하게 한 값이고, 아이콘에만 쓴다.
유리 테두리와 그림자, 둥근 모서리는 시스템이 입힌다.
"""
import json
import math
import pathlib
import shutil

OUT = pathlib.Path(__file__).resolve().parent.parent / "App/Shared/AppIcon.icon"

DUSK = [(0, "16264F"), (0.42, "5B6296"), (0.74, "F08A56"), (1, "FBC98A")]
NIGHT = [(0, "0A1126"), (0.45, "1C2544"), (0.8, "5A3A5C"), (1, "B4766E")]
SUN = "FF6A2A"
SHADE, FAR, TRAIL = "CFA0A0", "FFF1E6", "FFFFFF"

# 1024 단위 좌표. 고리의 중심과 반지름, 들어오고 나가는 기울기, 곡률이 오르내리는 길이.
CENTER, RADIUS, SUN_RADIUS = (496, 440), 240, 112
TILT, RAMP, LEAD = math.radians(20), 460, 900
THIN, THICK = 36, 132
STEPS = 4000


def curve():
    """기운 채 들어와 원을 한 바퀴 돌고 나가는 선."""
    plateau = 2 * math.pi * RADIUS - RAMP
    step = (2 * LEAD + 2 * RAMP + plateau) / STEPS

    def bend(s):
        s -= LEAD
        if s < 0 or s > 2 * RAMP + plateau:
            return 0
        if s < RAMP:
            return (1 - math.cos(math.pi * s / RAMP)) / 2 / RADIUS
        if s < RAMP + plateau:
            return 1 / RADIUS
        return (1 + math.cos(math.pi * (s - RAMP - plateau) / RAMP)) / 2 / RADIUS

    x = y = 0
    heading = TILT
    points = []
    for i in range(STEPS + 1):
        points.append((x, y))
        turn = bend(i * step) * step
        x += math.cos(heading + turn / 2) * step
        y -= math.sin(heading + turn / 2) * step
        heading += turn
    top = points[STEPS // 2]
    middle = TILT + math.pi
    dx = CENTER[0] - top[0] + math.sin(middle) * RADIUS
    dy = CENTER[1] - top[1] + math.cos(middle) * RADIUS
    return [(px + dx, py + dy) for px, py in points]


def width(i):
    v = min(1, max(0, (i / STEPS - 0.15) / 0.7))
    return THIN + (THICK - THIN) * v * v * (3 - 2 * v)


def outline(points, first, last):
    """선의 한 부분을 굵기를 가진 면으로 만든다."""
    left, right = [], []
    for i in range(first, last + 1, 8):
        a, b = points[max(i - 1, 0)], points[min(i + 1, STEPS)]
        dx, dy = b[0] - a[0], b[1] - a[1]
        half = width(i) / 2 / math.hypot(dx, dy)
        x, y = points[i]
        left.append((x - dy * half, y + dx * half))
        right.append((x + dy * half, y - dx * half))
    return "M" + "L".join("%.1f %.1f" % p for p in left + right[::-1]) + "Z"


def gradient(name, start, end, stops):
    marks = "".join(f'<stop offset="{at}" stop-color="#{color}"/>' for at, color in stops)
    return (f'<linearGradient id="{name}" gradientUnits="userSpaceOnUse" x1="{start[0]:.0f}" y1="{start[1]:.0f}" '
            f'x2="{end[0]:.0f}" y2="{end[1]:.0f}">{marks}</linearGradient>')


def trail():
    points = curve()
    half = STEPS // 2
    # 앞부분과 뒷부분이 만나는 교차점. 그 가까이의 뒤쪽 선에 그늘을 넣는다.
    _, cross = min((math.dist(points[i], points[j]), i)
                   for i in range(0, half - 300, 10) for j in range(half + 300, STEPS, 10))
    split = cross + 60
    (cx, cy), r = CENTER, RADIUS
    into = gradient("into", points[max(0, cross - 1100)], points[cross], [(0, FAR), (0.45, FAR), (0.92, SHADE)])
    out = gradient("out", (cx + r * 0.45, cy + r * 0.95), (cx + r, cy - r * 0.15), [(0, SHADE), (0.25, SHADE), (1, TRAIL)])
    return (f'<defs>{into}{out}</defs>'
            f'<path d="{outline(points, 0, split)}" fill="url(#into)"/>'
            f'<path d="{outline(points, split - 8, half + 8)}" fill="url(#out)"/>'
            f'<path d="{outline(points, half, STEPS)}" fill="#{TRAIL}"/>')


def sky(stops):
    return f'<defs>{gradient("sky", (0, 0), (0, 1024), stops)}</defs><rect width="1024" height="1024" fill="url(#sky)"/>'


def color(text):
    return "srgb:" + ",".join("%.5f" % (int(text[i:i + 2], 16) / 255) for i in (0, 2, 4)) + ",1.00000"


def group(layer, shadow="neutral"):
    return {"layers": [layer], "shadow": {"kind": shadow, "opacity": 0.5}, "specular": True, "translucency": {"enabled": False, "value": 0.5}}


assets = {
    "trail": trail(),
    "sun": f'<circle cx="{CENTER[0]}" cy="{CENTER[1]}" r="{SUN_RADIUS}" fill="#{TRAIL}"/>',
    "sky": sky(DUSK),
    "sky-dark": sky(NIGHT),
}
document = {
    # 틴트 모양에서는 하늘을 숨기고 시스템이 고른 색 위에 비행운과 해만 남긴다.
    "fill": {"linear-gradient": [color(DUSK[0][1]), color(DUSK[2][1])], "orientation": {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 1}}},
    "groups": [
        group({"name": "trail", "image-name": "trail.svg", "glass": True}),
        group({"name": "sun", "image-name": "sun.svg", "glass": True, "fill": {"solid": color(SUN)}}),
        group({
            "name": "sky", "glass": False,
            "image-name-specializations": [{"value": "sky.svg"}, {"appearance": "dark", "value": "sky-dark.svg"}],
            "hidden-specializations": [{"appearance": "tinted", "value": True}],
        }, shadow="none"),
    ],
    "supported-platforms": {"squares": "shared"},
}

shutil.rmtree(OUT, ignore_errors=True)
(OUT / "Assets").mkdir(parents=True)
for name, body in assets.items():
    (OUT / "Assets" / f"{name}.svg").write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">{body}</svg>\n')
(OUT / "icon.json").write_text(json.dumps(document, indent=2) + "\n")
