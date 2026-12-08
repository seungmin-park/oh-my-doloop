// 앱 아이콘을 그려 App/Shared/Assets.xcassets/AppIcon.appiconset에 쓴다.
// 실행: swift scripts/make-icon.swift [미리보기 폴더]
//
// 모양: 오른쪽 위가 열린 원(반복) 안의 체크(할 일). 체크의 긴 획이 원의 틈으로 빠져나간다.
// 색은 design/tokens.css의 --color-accent(라이트)와 흰색(--color-on-accent 라이트)이다.
// 배경 아래쪽 색은 강조색을 어둡게 한 값이고, Mac 그림자는 아이콘에만 쓰는 값이다.
import AppKit
import CoreGraphics
import Foundation

let accent = CGColor(srgbRed: 0x0A / 255, green: 0x6A / 255, blue: 0x8F / 255, alpha: 1)
let accentDeep = CGColor(srgbRed: 0x0A / 255 * 0.74, green: 0x6A / 255 * 0.74, blue: 0x8F / 255 * 0.74, alpha: 1)
let mark = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

/// 1024 단위 좌표(y는 아래로)에서 그림 기호의 획들.
func markPaths() -> [CGPath] {
    let center = CGPoint(x: 512, y: 530)
    let radius: CGFloat = 290
    let degree = CGFloat.pi / 180
    // 오른쪽 위가 열린 원. 체크의 긴 획이 그 틈으로 빠져나간다.
    let ring = CGMutablePath()
    ring.addArc(center: center, radius: radius, startAngle: -22 * degree, endAngle: -68 * degree, clockwise: false)
    let check = CGMutablePath()
    check.move(to: CGPoint(x: 360, y: 540))
    check.addLine(to: CGPoint(x: 470, y: 650))
    let exit = -45 * degree
    check.addLine(to: CGPoint(x: center.x + (radius + 70) * cos(exit), y: center.y + (radius + 70) * sin(exit)))
    return [ring, check]
}

/// 크기 `size` 픽셀의 아이콘. `mac`이면 macOS 모양(둥근 사각형, 여백, 그림자)으로 그린다.
func render(size: Int, mac: Bool) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(size) / 1024
    context.scaleBy(x: scale, y: scale)
    // y를 아래로 뒤집어 1024 좌표 그대로 그린다.
    context.translateBy(x: 0, y: 1024)
    context.scaleBy(x: 1, y: -1)

    var tile = CGRect(x: 0, y: 0, width: 1024, height: 1024)
    var markScale: CGFloat = 1
    if mac {
        // macOS 아이콘 격자: 824 사각형, 모서리 반지름 185, 아래로 살짝 그림자.
        tile = CGRect(x: 100, y: 100, width: 824, height: 824)
        markScale = 824 / 1024
        context.saveGState()
        // 그림자 offset과 blur는 뒤집기와 배율을 따르지 않는 픽셀 단위다. 아래로 향하게 하고 크기에 맞춰 줄인다.
        context.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 20 * scale,
                          color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.3))
        context.addPath(CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil))
        context.setFillColor(accent)
        context.fillPath()
        context.restoreGState()
        context.addPath(CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil))
        context.clip()
    }
    // 위는 강조색, 아래는 조금 깊게.
    let gradient = CGGradient(colorsSpace: space, colors: [accent, accentDeep] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: tile.minY), end: CGPoint(x: 512, y: tile.maxY), options: [])

    context.translateBy(x: 512, y: 512)
    context.scaleBy(x: markScale, y: markScale)
    context.translateBy(x: -512, y: -512)
    context.setStrokeColor(mark)
    context.setLineWidth(80)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    for path in markPaths() {
        context.addPath(path)
        context.strokePath()
    }

    let image = context.makeImage()!
    return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let set = root.appendingPathComponent("App/Shared/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)

var images: [[String: String]] = [
    ["filename": "ios-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"],
]
try render(size: 1024, mac: false).write(to: set.appendingPathComponent("ios-1024.png"))
for points in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let name = "mac-\(points)@\(factor)x.png"
        try render(size: points * factor, mac: true).write(to: set.appendingPathComponent(name))
        images.append(["filename": name, "idiom": "mac", "scale": "\(factor)x", "size": "\(points)x\(points)"])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: set.appendingPathComponent("Contents.json"))
let catalog: [String: Any] = ["info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: catalog, options: [.prettyPrinted, .sortedKeys])
    .write(to: set.deletingLastPathComponent().appendingPathComponent("Contents.json"))

if CommandLine.arguments.count > 1 {
    let preview = URL(fileURLWithPath: CommandLine.arguments[1])
    try render(size: 1024, mac: false).write(to: preview.appendingPathComponent("ios.png"))
    try render(size: 1024, mac: true).write(to: preview.appendingPathComponent("mac.png"))
}
