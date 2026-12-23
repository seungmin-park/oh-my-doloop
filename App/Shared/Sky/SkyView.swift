import DoloopCore
import MetalKit
import SwiftUI

/// 구름 바다 위의 하늘. 빛은 해 고도 하나로 정해진다.
/// 부드러운 그림이라 포인트 크기로 낮춰 그리고 늘려 보여 줘서 배터리를 아낀다.
struct SkyView: View {
    /// 해 고도(도).
    let elevation: Double
    /// 보는 쪽에서 해가 있는 방향(도). 음수면 왼쪽.
    var azimuth = -8.0
    /// 지평선을 화면 가운데에서 올리는 정도. 0.4면 위쪽 30% 자리에 온다.
    var lift = 0.0
    var isMoving = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var isShown = false

    var body: some View {
        SkyCanvas(scene: SkyScene(elevation: elevation, azimuth: azimuth, lift: lift), isMoving: isMoving && isShown && phase != .background && !reduceMotion && !isLowPower)
            .onAppear { isShown = true }
            .onDisappear { isShown = false }
            .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
                isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
            .accessibilityHidden(true)
    }
}

struct SkyScene: Equatable {
    var elevation: Double
    var azimuth: Double
    var lift: Double
}

/// 셰이더에 넘기는 값. `Sky.metal`의 `SkyUniforms`와 순서가 같다.
private struct SkyUniforms {
    var size = SIMD4<Float>()
    var light = SIMD4<Float>()
    var zenith, mid, horizon, sun, cloudLit, cloudShade: SIMD4<Float>

    init(_ scene: SkyScene, size: CGSize, travel: Double, steps: Int, cover: Double) {
        self.size = SIMD4(Float(size.width), Float(size.height), Float(scene.lift), Float(steps))
        light = SIMD4(Float(scene.elevation), Float(scene.azimuth), Float(cover), Float(travel))
        func color(_ key: KeyPath<Theme.Sky.Palette, UInt32>) -> SIMD4<Float> { SkyLight.linear(key, at: scene.elevation) }
        zenith = color(\.zenith)
        mid = color(\.mid)
        horizon = color(\.horizon)
        sun = color(\.sun)
        cloudLit = color(\.cloudLit)
        cloudShade = color(\.cloudShade)
    }
}

/// 해 고도에 맞는 색 고르기.
enum SkyLight {
    /// 두 색 사이를 선형 공간에서 섞은 값.
    static func linear(_ key: KeyPath<Theme.Sky.Palette, UInt32>, at elevation: Double) -> SIMD4<Float> {
        let position = SkyRules.position(of: elevation)
        let index = min(Theme.Sky.palettes.count - 2, Int(position))
        let part = Float(position - Double(index))
        func value(_ hex: UInt32) -> SIMD4<Float> {
            let parts = SIMD4<Float>(Float(hex >> 16 & 0xFF), Float(hex >> 8 & 0xFF), Float(hex & 0xFF), 255) / 255
            return SIMD4(pow(parts.x, 2.2), pow(parts.y, 2.2), pow(parts.z, 2.2), 1)
        }
        let (a, b) = (value(Theme.Sky.palettes[index][keyPath: key]), value(Theme.Sky.palettes[index + 1][keyPath: key]))
        return a + (b - a) * part
    }

    static func color(_ key: KeyPath<Theme.Sky.Palette, UInt32>, at elevation: Double) -> Color {
        let value = linear(key, at: elevation)
        return Color(.sRGB, red: Double(pow(value.x, 1 / 2.2)), green: Double(pow(value.y, 1 / 2.2)), blue: Double(pow(value.z, 1 / 2.2)))
    }
}

/// 화면 크기가 정해질 때마다 포인트 크기로 그릴 자리를 맞춘다.
private final class SkyMetalView: MTKView {
    #if os(iOS)
    override func layoutSubviews() {
        super.layoutSubviews()
        fit()
    }
    #else
    override func layout() {
        super.layout()
        fit()
    }
    #endif

    private func fit() {
        let size = CGSize(width: bounds.width.rounded(), height: bounds.height.rounded())
        guard size.width > 0, size.height > 0, drawableSize != size else { return }
        drawableSize = size
        redraw()
    }
}

private extension MTKView {
    /// 멈춘 그림을 한 번 다시 그린다.
    func redraw() {
        guard isPaused else { return }
        #if os(iOS)
        setNeedsDisplay()
        #else
        needsDisplay = true
        #endif
    }
}

@MainActor
private final class SkyRenderer: NSObject, MTKViewDelegate {
    private static let shared: (device: MTLDevice, queue: MTLCommandQueue, pipeline: MTLRenderPipelineState)? = {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(), let library = device.makeDefaultLibrary() else { return nil }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "skyVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "skyFragment")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        return (device, queue, pipeline)
    }()

    /// 구름이 1초에 흐르는 거리.
    private static let speed = 0.12
    private static let cover = 0.53
    private static let steps = 24

    private var scene = SkyScene(elevation: 0, azimuth: 0, lift: 0)
    private var travel = Double.random(in: 0..<200)
    private var lastFrame: CFTimeInterval?

    func makeView() -> MTKView {
        let view = SkyMetalView(frame: .zero, device: Self.shared?.device)
        view.delegate = self
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 30
        view.autoResizeDrawable = false
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        return view
    }

    func update(_ view: MTKView, scene: SkyScene, isMoving: Bool) {
        let changed = self.scene != scene
        self.scene = scene
        if view.isPaused == isMoving {
            view.isPaused = !isMoving
            view.enableSetNeedsDisplay = !isMoving
            lastFrame = nil
        }
        if changed, !isMoving { view.redraw() }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        // 오래 쉬었다 그리면 구름이 튀므로 한 번에 흐르는 시간을 묶는다.
        if let lastFrame, !view.isPaused { travel += min(0.1, now - lastFrame) * Self.speed }
        lastFrame = now
        guard let shared = Self.shared, let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let buffer = shared.queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass)
        else { return }
        var uniforms = SkyUniforms(scene, size: view.drawableSize, travel: travel, steps: Self.steps, cover: Self.cover)
        encoder.setRenderPipelineState(shared.pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<SkyUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}

private struct SkyCanvas {
    let scene: SkyScene
    let isMoving: Bool

    @MainActor func makeCoordinator() -> SkyRenderer { SkyRenderer() }
}

#if os(iOS)
extension SkyCanvas: UIViewRepresentable {
    func makeUIView(context: Context) -> MTKView { context.coordinator.makeView() }
    func updateUIView(_ view: MTKView, context: Context) { context.coordinator.update(view, scene: scene, isMoving: isMoving) }
}
#else
extension SkyCanvas: NSViewRepresentable {
    func makeNSView(context: Context) -> MTKView { context.coordinator.makeView() }
    func updateNSView(_ view: MTKView, context: Context) { context.coordinator.update(view, scene: scene, isMoving: isMoving) }
}
#endif

/// 하늘 위에 글자를 올릴 때 위아래에 까는 그늘.
struct SkyShade: View {
    let elevation: Double

    /// 하늘의 짙은 파랑을 섞어 밝은 낮에도 잿빛으로 뜨지 않게 한다.
    static func color(at elevation: Double) -> Color { SkyLight.color(\.zenith, at: elevation).mix(with: Theme.Sky.shade, by: 0.3) }

    var body: some View {
        let shade = Self.color(at: elevation)
        LinearGradient(
            stops: [
                .init(color: shade.opacity(Theme.Sky.shadeTop), location: 0),
                .init(color: shade.opacity(Theme.Sky.shadeTop), location: 0.34),
                .init(color: .clear, location: 0.52),
                .init(color: shade.opacity(Theme.Sky.shadeBottom), location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
        .accessibilityHidden(true)
    }
}

#if os(iOS)
/// 하늘이 화면을 채울 때 상태 막대까지 어두운 모양으로 맞춘다.
/// 다른 탭으로 가도 이 화면은 살아 있으므로, 보이는 동안만 바꾼다.
struct DarkScreen: ViewModifier {
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .onAppear { isShown = true }
            .onDisappear { isShown = false }
            .preferredColorScheme(isShown ? .dark : nil)
    }
}
#endif

/// 창가에서 보이는 날개. 오른쪽 좌석이면 좌우를 뒤집는다.
struct WingView: View {
    let elevation: Double
    var isMirrored = false

    var body: some View {
        GeometryReader { box in
            // 넓은 화면에서도 날개 모양이 늘어지지 않게 오른쪽 끝의 세로로 긴 자리에만 그린다.
            let h = box.size.height, w = min(box.size.width, h * 0.8)
            let tip = CGPoint(x: w * 0.56, y: h * 0.545)
            let wing = Path { path in
                path.move(to: tip)
                path.addCurve(to: CGPoint(x: w, y: h * 0.615), control1: CGPoint(x: w * 0.7, y: h * 0.562), control2: CGPoint(x: w * 0.86, y: h * 0.586))
                path.addLine(to: CGPoint(x: w, y: h * 0.715))
                path.addCurve(to: CGPoint(x: tip.x, y: tip.y + 3), control1: CGPoint(x: w * 0.86, y: h * 0.645), control2: CGPoint(x: w * 0.7, y: h * 0.585))
                path.closeSubpath()
            }
            let winglet = Path { path in
                path.move(to: CGPoint(x: tip.x - 1, y: tip.y + 3))
                path.addQuadCurve(to: CGPoint(x: tip.x - 15, y: tip.y - h * 0.034), control: CGPoint(x: tip.x - 9, y: tip.y - 4))
                path.addLine(to: CGPoint(x: tip.x - 9, y: tip.y - h * 0.034))
                path.addQuadCurve(to: CGPoint(x: tip.x + 9, y: tip.y + 1), control: CGPoint(x: tip.x, y: tip.y - 4))
                path.closeSubpath()
            }
            let lit = SkyLight.color(\.cloudLit, at: elevation), shade = SkyLight.color(\.cloudShade, at: elevation)
            ZStack {
                wing.fill(LinearGradient(
                    stops: [.init(color: lit.mix(with: shade, by: 0.25), location: 0.05), .init(color: shade, location: 0.42), .init(color: shade.mix(with: Theme.Sky.shade, by: 0.45), location: 1)],
                    startPoint: UnitPoint(x: 0.7, y: 0.56), endPoint: UnitPoint(x: 0.64, y: 0.66)
                ))
                winglet.fill(lit.mix(with: shade, by: 0.35))
            }
            .frame(width: w)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .scaleEffect(x: isMirrored ? -1 : 1)
        .accessibilityHidden(true)
    }
}
