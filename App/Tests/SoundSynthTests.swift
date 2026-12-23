import DoloopCore
import Foundation
import Testing

@Suite("기내 소리 합성")
struct SoundSynthTests {
    private func rms(_ samples: some Collection<Float>) -> Float {
        (samples.reduce(0) { $0 + $1 * $1 } / Float(max(1, samples.count))).squareRoot()
    }

    @Test("소리마다 크기가 비슷하고 깨지지 않으며 같은 값이 다시 나온다", arguments: CabinSound.allCases)
    func level(sound: CabinSound) {
        let clip = SoundSynth.loop(sound, seconds: 4)
        #expect(clip.left.count == Int(4 * SoundSynth.sampleRate))
        #expect(clip.right.count == clip.left.count)
        #expect(clip.left.allSatisfy { $0.isFinite && abs($0) <= 1 })
        #expect((0.05...0.13).contains(rms(clip.left)))
        #expect(clip.left != clip.right)
        #expect(clip == SoundSynth.loop(sound, seconds: 4))
    }

    @Test("반복할 때 이어지는 자리에서 튀지 않는다", arguments: CabinSound.allCases)
    func seam(sound: CabinSound) {
        let samples = SoundSynth.loop(sound, seconds: 4).left
        // 이웃한 값의 차이가 소리 안에서 흔히 나오는 크기를 넘지 않는다.
        let steps = zip(samples, samples.dropFirst()).map { abs($0 - $1) }.sorted()
        #expect(abs(samples[samples.count - 1] - samples[0]) <= steps[Int(Double(steps.count) * 0.9999)] * 1.2)
        // 이어지는 자리 앞뒤의 크기가 비슷하다. 파도와 바람은 원래 커졌다 작아진다.
        let edge = Int(0.05 * SoundSynth.sampleRate)
        let ratio = rms(samples.suffix(edge)) / rms(samples.prefix(edge))
        #expect((0.4...2.5).contains(ratio))
    }

    @Test("효과음은 끝에서 조용해진다")
    func effects() {
        for effect in [FlightEffect.takeoff, .arrival] {
            let clip = SoundSynth.effect(effect)
            #expect(clip.left.allSatisfy { $0.isFinite && abs($0) <= 1 })
            #expect(abs(clip.left[clip.left.count - 1]) < 0.001)
        }
    }
}

@Suite("기내 소리 규칙")
struct SoundChoiceTests {
    @Test("이륙한 기기에서 나는 동안만 소리를 낸다")
    func onlyHere() {
        var choice = SoundChoice(selected: .engine, flightID: nil)
        #expect(choice.target(flight: "a", phase: .flying) == nil)
        choice.takeOff("a")
        #expect(choice.target(flight: "a", phase: .flying) == .engine)
        for phase in [FlightProgress.Phase.paused, .arrived, .landed(.done), .abandoned] {
            #expect(choice.target(flight: "a", phase: phase) == nil)
        }
        #expect(choice.target(flight: "b", phase: .flying) == nil)
        #expect(choice.target(flight: nil, phase: nil) == nil)
    }

    @Test("하나만 켜지고 다시 고르면 꺼진다. 다른 기기의 비행도 고르면 이 기기에서 난다")
    func toggle() {
        var choice = SoundChoice(selected: .engine, flightID: "a")
        choice.toggle(.rain, flight: "a")
        #expect(choice.target(flight: "a", phase: .flying) == .rain)
        choice.toggle(.rain, flight: "a")
        #expect(choice.selected == nil)
        choice.toggle(.waves, flight: "b")
        #expect(choice.target(flight: "b", phase: .flying) == .waves)
        // 고른 것이 같아도 아직 나지 않던 비행이면 끄지 않고 켠다.
        choice.toggle(.waves, flight: "c")
        #expect(choice.target(flight: "c", phase: .flying) == .waves)
    }

    @Test("쉬는 동안은 고른 소리를 기억하고, 고르거나 다시 이륙하면 난다")
    func held() {
        var choice = SoundChoice(selected: .engine, flightID: "a")
        choice.isHeld = true
        #expect(choice.target(flight: "a", phase: .flying) == nil)
        #expect(choice.selected == .engine)
        choice.toggle(.engine, flight: "a")
        #expect(choice.target(flight: "a", phase: .flying) == .engine)
        choice.isHeld = true
        choice.takeOff("b")
        #expect(choice.target(flight: "b", phase: .flying) == .engine)
    }

    @Test("도착 시각이 한참 지났으면 효과음을 내지 않는다")
    func lateChime() {
        let due = Date(timeIntervalSince1970: 1_000)
        #expect(SoundChoice.shouldChime(due: due, now: due.addingTimeInterval(1)))
        #expect(!SoundChoice.shouldChime(due: due, now: due.addingTimeInterval(3_600)))
    }
}
