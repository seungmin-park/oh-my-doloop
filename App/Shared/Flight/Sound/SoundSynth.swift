import Foundation

/// 비행 중에 틀어 두는 소리. 한 번에 하나만 켠다.
enum CabinSound: String, CaseIterable, Identifiable, Sendable {
    case engine, rain, downpour, waves, waterfall, wind, fire, white, brown
    case stillness, drift, dawn

    var id: Self { self }

    var isMusic: Bool {
        switch self {
        case .stillness, .drift, .dawn: true
        default: false
        }
    }

    var title: String {
        switch self {
        case .engine: "엔진 소리"
        case .rain: "빗소리"
        case .downpour: "장대비"
        case .waves: "파도"
        case .waterfall: "폭포"
        case .wind: "바람"
        case .fire: "모닥불"
        case .white: "백색소음"
        case .brown: "갈색소음"
        case .stillness: "잔잔한 화음"
        case .drift: "느린 물결"
        case .dawn: "새벽 공기"
        }
    }
}

enum FlightEffect: Sendable {
    case takeoff, arrival
}

/// 두 채널의 소리 조각.
struct SoundClip: Sendable, Equatable {
    var left: [Float]
    var right: [Float]
}

/// 기내 소리를 계산으로 만든다. 같은 소리는 늘 같은 값이 나온다.
/// 반복 재생하는 소리는 끝과 처음이 이어지도록 만든다.
enum SoundSynth {
    static let sampleRate = 44_100.0

    static func loop(_ sound: CabinSound, seconds: Double = 24) -> SoundClip {
        let count = Int(seconds * sampleRate)
        var clip: SoundClip
        switch sound {
        case .stillness: clip = pad(count, chords: [[110, 164.81, 220, 277.18], [98, 146.83, 196, 246.94]], shimmer: 0.12)
        case .drift: clip = pad(count, chords: [[87.31, 130.81, 174.61, 220], [103.83, 155.56, 207.65, 261.63], [77.78, 116.54, 155.56, 196]], shimmer: 0.2)
        case .dawn: clip = pad(count, chords: [[146.83, 220, 293.66, 369.99], [130.81, 196, 261.63, 329.63]], shimmer: 0.3)
        default:
            // 뒤에 겹칠 만큼 더 만들어 처음과 섞는다.
            let overlap = Int(2 * sampleRate)
            let total = count + overlap
            let seed = UInt64(CabinSound.allCases.firstIndex(of: sound)! + 1)
            clip = SoundClip(
                left: seamless(noise(sound, total, count, seed: seed * 2), count: count),
                right: seamless(noise(sound, total, count, seed: seed * 2 + 1), count: count)
            )
        }
        level(&clip, to: 0.1)
        return clip
    }

    static func effect(_ effect: FlightEffect) -> SoundClip {
        var clip: SoundClip
        switch effect {
        case .takeoff:
            // 점점 커지고 밝아졌다가 멀어지는 엔진
            let count = Int(4 * sampleRate)
            func channel(_ seed: UInt64) -> [Float] {
                var random = Noise(seed: seed)
                var low = 0.0
                return (0..<count).map { index in
                    let t = Double(index) / Double(count)
                    low += (0.02 + 0.2 * t * t) * (random.next() - low)
                    return Float(low * sin(.pi * pow(t, 0.7)))
                }
            }
            clip = SoundClip(left: channel(91), right: channel(92))
        case .arrival:
            // 두 음으로 된 알림
            let count = Int(2.4 * sampleRate)
            var mono = [Float](repeating: 0, count: count)
            for (start, pitch) in [(0.0, 659.25), (0.45, 523.25)] {
                for index in Int(start * sampleRate)..<count {
                    let t = Double(index) / sampleRate - start
                    let tone = sin(2 * .pi * pitch * t) + 0.25 * sin(4 * .pi * pitch * t)
                    mono[index] += Float(tone * min(1, t * 80) * exp(-t * 2.6))
                }
            }
            clip = SoundClip(left: mono, right: mono)
        }
        level(&clip, to: 0.12)
        fadeEnd(&clip.left)
        fadeEnd(&clip.right)
        return clip
    }

    // MARK: 소음

    private static func noise(_ sound: CabinSound, _ total: Int, _ period: Int, seed: UInt64) -> [Float] {
        var random = Noise(seed: seed)
        var output = [Float](repeating: 0, count: total)
        var (low, lower, slow) = (0.0, 0.0, 0.0)
        /// 반복 길이 안에서 정수 번 흔들려 이어지는 자리에서 끊기지 않는 느린 파형.
        func swell(_ index: Int, _ times: Double, _ phase: Double = 0) -> Double {
            sin(2 * .pi * (times * Double(index) / Double(period) + phase))
        }
        /// 차단 주파수의 1차 저역 필터 계수.
        func pass(_ hertz: Double) -> Double { 1 - exp(-2 * .pi * hertz / sampleRate) }
        let (deep, mid, soft, bright) = (pass(90), pass(420), pass(1_400), pass(5_000))

        for index in 0..<total {
            let white = random.next()
            var value: Double
            switch sound {
            case .engine:
                low += mid * (white - low)
                lower += deep * (white - lower)
                let hum = 0.05 * swell(index, 1_488) + 0.03 * swell(index, 2_232, 0.3)
                value = lower * 3 + low * 0.7 + hum * (1 + 0.2 * swell(index, 5))
            case .white:
                value = white
            case .brown:
                low += deep * (white - low)
                value = low * 4
            case .rain:
                low += soft * (white - low)
                value = (white - low) * 0.35
            case .downpour:
                low += bright * (white - low)
                lower += mid * (white - lower)
                value = low * 0.6 + lower * 1.2
            case .waterfall:
                low += soft * (white - low)
                lower += deep * (white - lower)
                value = low * 1.1 + lower * 1.6
            case .waves:
                // 밀려올 때 크고 밝고, 물러날 때 작고 어둡다.
                let tide = pow(0.5 + 0.5 * swell(index, 3, Double(seed % 2) * 0.04), 2)
                low += (mid + (bright - mid) * tide) * (white - low)
                value = low * (0.15 + tide)
            case .wind:
                let gust = 0.5 + 0.3 * swell(index, 2) + 0.2 * swell(index, 5, 0.37)
                low += pass(200 + 700 * gust) * (white - low)
                lower += deep * (low - lower)
                value = (low - lower) * (0.3 + gust)
            case .fire:
                lower += deep * (white - lower)
                value = lower * 1.5
            case .stillness, .drift, .dawn:
                value = 0
            }
            output[index] = Float(value)
        }

        // 빗방울과 장작 튀는 소리
        let drops: (perSecond: Double, pitch: ClosedRange<Double>, decay: Double, gain: Double)? = switch sound {
        case .rain: (60, 1_800...5_000, 260, 0.16)
        case .fire: (7, 500...2_600, 420, 0.9)
        default: nil
        }
        if let drops {
            for _ in 0..<Int(drops.perSecond * Double(total) / sampleRate) {
                let start = Int(random.unit() * Double(total))
                let pitch = drops.pitch.lowerBound + random.unit() * (drops.pitch.upperBound - drops.pitch.lowerBound)
                let gain = drops.gain * pow(random.unit(), 2)
                for step in 0..<Int(sampleRate * 0.03) where start + step < total {
                    let t = Double(step) / sampleRate
                    slow = sound == .fire ? random.next() : sin(2 * .pi * pitch * t)
                    output[start + step] += Float(slow * gain * exp(-t * drops.decay))
                }
            }
        }
        return output
    }

    /// 끝에 남은 부분을 처음과 겹쳐 반복할 때 이어지게 한다. 소음끼리는 서로 상관이 없으므로 세기가 일정하게 섞는다.
    private static func seamless(_ samples: [Float], count: Int) -> [Float] {
        var output = Array(samples[0..<count])
        let overlap = samples.count - count
        for index in 0..<overlap {
            let t = Float(index) / Float(overlap)
            output[index] = samples[index] * t.squareRoot() + samples[count + index] * (1 - t).squareRoot()
        }
        return output
    }

    // MARK: 집중 음악

    /// 화음이 천천히 바뀌는 소리. 모든 파형이 반복 길이 안에서 정수 번 흔들려 그대로 이어진다.
    private static func pad(_ count: Int, chords: [[Double]], shimmer: Double) -> SoundClip {
        let seconds = Double(count) / sampleRate
        func channel(_ side: Double) -> [Float] {
            var output = [Float](repeating: 0, count: count)
            for (place, chord) in chords.enumerated() {
                for (voice, pitch) in chord.enumerated() {
                    // 반복 길이에 맞게 아주 조금 옮긴 음높이. 좌우를 한 번 차이 나게 해 넓게 들린다.
                    let turns = (pitch * seconds).rounded() + side
                    let step = 2 * .pi * turns / Double(count)
                    let breath = Double(1 + voice % 3)
                    for index in 0..<count {
                        let t = Double(index) / Double(count)
                        // 화음마다 자기 차례에 가장 크고 다음 화음과 겹쳐 넘어간다.
                        let turn = 0.5 + 0.5 * cos(2 * .pi * (t - Double(place) / Double(chords.count)))
                        let angle = step * Double(index)
                        let tone = sin(angle) + shimmer * sin(2 * angle) + shimmer * 0.4 * sin(3 * angle)
                        let wobble = 0.8 + 0.2 * sin(2 * .pi * (breath * t + Double(voice) * 0.23))
                        output[index] += Float(tone * pow(turn, Double(chords.count)) * wobble / Double(voice + 2))
                    }
                }
            }
            return output
        }
        return SoundClip(left: channel(0), right: channel(1))
    }

    // MARK: 크기

    /// 소리마다 크기가 비슷하도록 평균 세기를 맞춘다. 튀는 값은 부드럽게 눌러 깨지지 않게 한다.
    private static func level(_ clip: inout SoundClip, to target: Float) {
        let sum = (clip.left + clip.right).reduce(Double(0)) { $0 + Double($1) * Double($1) }
        let mean = Float((sum / Double(max(1, clip.left.count + clip.right.count))).squareRoot())
        guard mean > 0 else { return }
        let gain = target / mean
        for index in clip.left.indices { clip.left[index] = tanh(clip.left[index] * gain) }
        for index in clip.right.indices { clip.right[index] = tanh(clip.right[index] * gain) }
    }

    private static func fadeEnd(_ samples: inout [Float]) {
        let count = min(samples.count, Int(0.05 * sampleRate))
        for index in 0..<count { samples[samples.count - 1 - index] *= Float(index) / Float(count) }
    }

    /// 씨앗이 같으면 같은 수열을 내는 난수(SplitMix64).
    private struct Noise {
        private var state: UInt64

        init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }

        /// 0~1
        mutating func unit() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var value = state
            value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
            value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((value ^ (value >> 31)) >> 11) / Double(1 << 53)
        }

        /// -1~1
        mutating func next() -> Double { unit() * 2 - 1 }
    }
}
