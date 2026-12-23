import AVFoundation
import DoloopCore
import Observation

/// 기내 소리 재생. 이 기기에서 이륙했거나 이 기기에서 켠 비행에만 소리를 낸다.
/// 다른 기기에서 동기화된 비행까지 틀면 두 기기가 함께 울린다.
@MainActor @Observable
final class FlightSound {
    static let shared = FlightSound()

    private enum Key {
        static let sound = "flight.sound"
        static let volume = "flight.volume"
        static let effects = "flight.effects"
        static let flight = "flight.soundFlight"
    }

    private(set) var choice: SoundChoice {
        didSet {
            defaults.set(choice.selected?.rawValue ?? "", forKey: Key.sound)
            defaults.set(choice.flightID, forKey: Key.flight)
        }
    }
    var volume: Double {
        didSet {
            defaults.set(volume, forKey: Key.volume)
            engine.mainMixerNode.outputVolume = Float(volume)
        }
    }
    var effects: Bool { didSet { defaults.set(effects, forKey: Key.effects) } }
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let looper = AVAudioPlayerNode()
    @ObservationIgnored private let chime = AVAudioPlayerNode()
    @ObservationIgnored private let format = AVAudioFormat(standardFormatWithSampleRate: SoundSynth.sampleRate, channels: 2)!
    @ObservationIgnored private var clips: [CabinSound: AVAudioPCMBuffer] = [:]
    @ObservationIgnored private var playing: CabinSound?
    @ObservationIgnored private var target: CabinSound?
    @ObservationIgnored private var chimeEnds = Date.distantPast
    /// 기내 소리용으로 장치를 잡고 있다. 놓을 때까지 효과음도 이 방식으로 내서, 화면을 잠근 채 도착해도 들린다.
    @ObservationIgnored private var holdsPlayback = false
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var fading: Task<Void, Never>?
    @ObservationIgnored private var arrival: Task<Void, Never>?
    @ObservationIgnored private var closing: Task<Void, Never>?

    private init(defaults: UserDefaults = AppSettings.defaults) {
        self.defaults = defaults
        // 처음에는 엔진 소리다. 끈 적이 있으면 빈 문자열이 남아 있다.
        let saved = defaults.string(forKey: Key.sound)
        choice = SoundChoice(selected: saved == nil ? .engine : CabinSound(rawValue: saved ?? ""), flightID: defaults.string(forKey: Key.flight))
        volume = defaults.object(forKey: Key.volume) == nil ? 0.6 : min(1, max(0, defaults.double(forKey: Key.volume)))
        effects = defaults.object(forKey: Key.effects) as? Bool ?? true
        engine.attach(looper)
        engine.attach(chime)
        engine.connect(looper, to: engine.mainMixerNode, format: format)
        engine.connect(chime, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = Float(volume)
        observeSystem()
    }

    // MARK: 조작

    /// 소리를 고른다. 나고 있던 소리를 다시 누르면 끈다. 다른 기기에서 이륙한 비행이면 이 기기에서도 내기 시작한다.
    func toggle(_ sound: CabinSound, flight: Flight, progress: FlightProgress) {
        choice.toggle(sound, flight: flight.id)
        follow(flight, progress: progress, isAsked: true)
    }

    /// 이 기기에서 이륙했다.
    func takeOff(_ flight: Flight, progress: FlightProgress) {
        choice.takeOff(flight.id)
        if effects { play(.takeoff) }
        follow(flight, progress: progress)
    }

    /// 비행 상태에 맞춘다. 나는 동안만 틀고 정지·도착·포기하면 멈춘다. 데이터를 다시 읽을 때마다 부른다.
    func follow(_ flight: Flight?, progress: FlightProgress?, isAsked: Bool = false) {
        arrival?.cancel()
        target = choice.target(flight: flight?.id, phase: progress?.phase)
        update(isAsked: isAsked)
        guard let progress, progress.phase == .flying, flight?.id == choice.flightID else { return }
        // 화면을 보고 있지 않아도 도착하면 멈추고 알린다.
        let due = Date(timeIntervalSinceNow: progress.remainingSeconds)
        arrival = Task { [weak self] in
            try? await Task.sleep(for: .seconds(progress.remainingSeconds))
            guard !Task.isCancelled, let self else { return }
            target = nil
            if effects, SoundChoice.shouldChime(due: due, now: Date()) { play(.arrival) }
            update()
        }
    }

    // MARK: 재생

    private func update(isAsked: Bool = false) {
        // 만드는 중이거나 이미 나고 있으면 그대로 둔다. 다른 앱 때문에 장치가 멈췄으면 다시 튼다.
        guard target != playing || (target != nil && loading == nil && !engine.isRunning) else { return }
        loading?.cancel()
        loading = nil
        guard let target else {
            playing = nil
            fade(to: 0) { [weak self] in
                self?.looper.stop()
                self?.closeSoon()
            }
            return
        }
        // 듣던 음악이 있으면 직접 고르기 전까지 끊지 않는다.
        if !isAsked, playing == nil || !engine.isRunning, isOtherAudioPlaying {
            playing = nil
            holdsPlayback = false
            choice.isHeld = true
            return
        }
        playing = target
        loading = Task { [weak self] in
            guard let self, let clip = await clip(for: target), !Task.isCancelled, playing == target else { return }
            loading = nil
            guard start(for: .loop) else {
                playing = nil
                return
            }
            looper.stop()
            looper.volume = 0
            looper.scheduleBuffer(clip, at: nil, options: .loops, completionHandler: nil)
            looper.play()
            fade(to: 1)
        }
    }

    private var isOtherAudioPlaying: Bool {
        #if os(iOS)
        AVAudioSession.sharedInstance().isOtherAudioPlaying
        #else
        // Mac은 여러 앱의 소리가 함께 난다.
        false
        #endif
    }

    private func play(_ effect: FlightEffect) {
        Task { [weak self] in
            let made = await Task.detached { SoundSynth.effect(effect) }.value
            guard let self, let buffer = buffer(made), start(for: .effect) else { return }
            chime.scheduleBuffer(buffer, at: nil, completionHandler: nil)
            chime.play()
            chimeEnds = Date(timeIntervalSinceNow: Double(made.left.count) / SoundSynth.sampleRate)
            closeSoon()
        }
    }

    /// 처음 고를 때 한 번 만들고 다시 쓴다. 만드는 동안 화면이 멈추지 않게 따로 계산한다.
    private func clip(for sound: CabinSound) async -> AVAudioPCMBuffer? {
        if let known = clips[sound] { return known }
        let made = await Task.detached(priority: .userInitiated) { SoundSynth.loop(sound) }.value
        let buffer = buffer(made)
        // 한 번에 하나만 트니 마지막으로 만든 것만 들고 있는다.
        clips = buffer.map { [sound: $0] } ?? [:]
        return buffer
    }

    private func buffer(_ clip: SoundClip) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(clip.left.count)), let channels = buffer.floatChannelData else { return nil }
        buffer.frameLength = buffer.frameCapacity
        for (channel, samples) in [clip.left, clip.right].enumerated() {
            samples.withUnsafeBufferPointer { channels[channel].update(from: $0.baseAddress!, count: samples.count) }
        }
        return buffer
    }

    /// 갑자기 커지거나 끊기지 않게 0.4초에 걸쳐 바꾼다.
    private func fade(to target: Float, then finish: (@MainActor () -> Void)? = nil) {
        fading?.cancel()
        let start = looper.volume
        fading = Task { [weak self] in
            for step in 1...20 {
                try? await Task.sleep(for: .milliseconds(20))
                guard !Task.isCancelled, let self else { return }
                looper.volume = start + (target - start) * Float(step) / 20
            }
            finish?()
        }
    }

    private enum Use { case loop, effect }

    private func start(for use: Use) -> Bool {
        closing?.cancel()
        do {
            #if os(iOS)
            // 기내 소리는 화면을 잠가도 이어지고, 효과음만 낼 때는 다른 앱의 소리와 섞이며 무음 스위치를 따른다.
            let session = AVAudioSession.sharedInstance()
            if use == .loop {
                try session.setCategory(.playback)
                try session.setActive(true)
                holdsPlayback = true
            } else if !holdsPlayback, playing == nil {
                try session.setCategory(.ambient)
                try session.setActive(true)
            }
            #endif
            if !engine.isRunning { try engine.start() }
            return true
        } catch {
            return false
        }
    }

    /// 틀 소리가 없으면 장치를 놓아 다른 앱의 소리가 돌아오게 한다. 효과음은 끝까지 낸다.
    private func closeSoon() {
        closing?.cancel()
        let wait = max(0, chimeEnds.timeIntervalSinceNow) + 0.5
        closing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self, playing == nil else { return }
            chime.stop()
            engine.stop()
            holdsPlayback = false
            #if os(iOS)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            #endif
        }
    }

    // MARK: 시스템 사건

    private func observeSystem() {
        let center = NotificationCenter.default
        // 출력 기기가 바뀌면 엔진이 멈추므로 다시 켠다.
        center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restart() }
        }
        #if os(iOS)
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            // 전화처럼 잠깐 끊긴 뒤 이어도 된다고 하면 바로 다시 튼다. 아니면 앱으로 돌아와 데이터를 다시 읽을 때 정한다.
            let kind = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            MainActor.assumeIsolated {
                if kind == .began { self?.interrupted() }
                if kind == .ended, options.contains(.shouldResume) { self?.update(isAsked: true) }
            }
        }
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            // 이어폰을 빼면 스피커로 새지 않게 끈다. 비행은 계속된다.
            if reason == .oldDeviceUnavailable { MainActor.assumeIsolated { self?.unplugged() } }
        }
        #endif
    }

    /// 고른 소리는 두고 이번 재생만 멈춘다. 나고 있지 않았으면 할 일이 없다.
    private func unplugged() {
        guard playing != nil else { return }
        choice.isHeld = true
        target = nil
        update()
    }

    private func interrupted() {
        loading?.cancel()
        loading = nil
        playing = nil
        // 시스템이 장치를 가져갔다. 다음 효과음은 다시 다른 앱의 소리와 섞는다.
        holdsPlayback = false
    }

    private func restart() {
        guard playing != nil else { return }
        playing = nil
        update(isAsked: true)
    }
}
