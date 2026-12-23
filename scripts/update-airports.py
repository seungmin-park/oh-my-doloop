#!/usr/bin/env python3
"""OurAirports(퍼블릭 도메인)에서 공항 목록을 받아 앱에 넣을 파일로 줄인다.

정기편이 뜨는 중·대형 공항만 남긴다. 한국어 이름은 airport-names-ko.csv에서 붙인다.
쓰기: scripts/update-airports.py [이미 받은 airports.csv]
"""
import csv
import io
import subprocess
import sys
from pathlib import Path

URL = "https://davidmegginson.github.io/ourairports-data/airports.csv"
ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Packages/DoloopCore/Sources/DoloopCore/Resources/airports.tsv"


def clean(text):
    return " ".join(text.split())


def main():
    if len(sys.argv) > 1:
        source = Path(sys.argv[1]).read_text(encoding="utf-8")
    else:
        source = subprocess.run(["curl", "-sSLf", URL], check=True, capture_output=True).stdout.decode("utf-8")
    with open(ROOT / "scripts/airport-names-ko.csv", encoding="utf-8", newline="") as file:
        korean = {row["iata"]: row for row in csv.DictReader(file)}

    rows = {}
    for row in csv.DictReader(io.StringIO(source)):
        code = row["iata_code"]
        if row["type"] not in ("large_airport", "medium_airport") or row["scheduled_service"] != "yes":
            continue
        if len(code) != 3 or not code.isascii() or not code.isalnum():
            continue
        name = clean(row["name"])
        rows[code] = [
            code, name, clean(row["municipality"]) or name, row["iso_country"],
            f"{float(row['latitude_deg']):.4f}", f"{float(row['longitude_deg']):.4f}",
            korean.get(code, {}).get("name", ""), korean.get(code, {}).get("city", ""),
        ]
    if len(rows) < 2000:
        sys.exit(f"공항이 {len(rows)}곳뿐이라 쓰지 않습니다. 원본 형식이 바뀌었는지 확인하세요.")
    missing = sorted(set(korean) - set(rows))
    if missing:
        print("원본에 없는 한국어 이름:", ", ".join(missing), file=sys.stderr)
    lines = ["\t".join(rows[code]) for code in sorted(rows)]
    OUT.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"공항 {len(rows)}곳 → {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
