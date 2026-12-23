#!/usr/bin/env python3
"""Natural Earth(퍼블릭 도메인) 지도 그림을 지구본 질감 두 장(사실, 무채색)으로 줄인다. Pillow가 필요하다.

원본: https://naciscdn.org/naturalearth/50m/raster/NE2_50M_SR_W.zip 안의 .tif
쓰기: scripts/make-earth-texture.py <NE2_50M_SR_W.tif>
"""
import sys
from pathlib import Path

from PIL import Image, ImageOps

Image.MAX_IMAGE_PIXELS = None
OUT = Path(__file__).resolve().parent.parent / "App/Shared/Flight/Textures"


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    source = Image.open(sys.argv[1]).convert("RGB")
    if source.width != source.height * 2:
        sys.exit("가로가 세로의 두 배인 등장방형 그림이어야 합니다.")
    OUT.mkdir(parents=True, exist_ok=True)
    earth = source.resize((4096, 2048), Image.LANCZOS)
    earth.save(OUT / "earth.jpg", quality=82, optimize=True)
    mono = ImageOps.autocontrast(earth.resize((2048, 1024), Image.LANCZOS).convert("L"), cutoff=1)
    mono.save(OUT / "earth-mono.jpg", quality=80, optimize=True)


if __name__ == "__main__":
    main()
