import Foundation

/// The companions' voices, made from scratch like their drawings: a few short glides of pitch each.
public enum Voice {
    public enum Moment: CaseIterable, Sendable {
        /// Claude is waiting for the person.
        case needsYou
        case done
        case stroked
    }

    static let rate = 22_050.0

    /// One cry: its pitch in Hz at points spread evenly over it, and how it's coloured.
    struct Cry {
        var pitch: [Double]
        var seconds: Double
        /// How much of each overtone, the pitch itself first.
        var tones: [Double] = [1]
        var breath = 0.0
        /// Beats a second, for a purr.
        var flutter = 0.0
        var pause = 0.05
        /// For a bark: what the mouth lets through, in Hz, over the cry. The throat behind it is rough.
        var mouth: [Double] = []
    }

    /// A puppy's yip: high, short, only a little rough, with a flick up and down. The mouth opening and closing is what
    /// makes it a bark and not a whistle.
    static func yip(_ pitch: Double, seconds: Double = 0.12, pause: Double = 0.1) -> Cry {
        Cry(pitch: [pitch * 0.8, pitch * 1.12, pitch * 1.05, pitch * 0.78], seconds: seconds, breath: 0.22, pause: pause,
            mouth: [pitch * 1.2, pitch * 2.2, pitch * 1.9, pitch * 1.2])
    }

    static func cries(_ companion: Companion, _ moment: Moment) -> [Cry] {
        let mew = [1, 0.55, 0.35, 0.15], whistle = [1, 0.12]
        switch (companion, moment) {
        // A question goes up at the end.
        case (.cat, .needsYou): return [Cry(pitch: [430, 560, 620, 860], seconds: 0.42, tones: mew)]
        case (.cat, .done): return [Cry(pitch: [600, 820, 780], seconds: 0.16, tones: mew), Cry(pitch: [560, 900, 760, 480], seconds: 0.46, tones: mew)]
        case (.cat, .stroked): return [Cry(pitch: [75, 80, 75], seconds: 1.1, tones: [1, 0.9, 0.8, 0.6, 0.5, 0.4], breath: 0.35, flutter: 24)]
        case (.dog, .needsYou): return [yip(820, seconds: 0.1, pause: 0.07), yip(980, seconds: 0.13)]
        case (.dog, .done): return [yip(860, pause: 0.09), yip(900, pause: 0.12), yip(800, seconds: 0.15)]
        case (.dog, .stroked): return [yip(700)]
        case (.parrot, .needsYou): return [Cry(pitch: [1500, 1900], seconds: 0.11, tones: whistle, pause: 0.07), Cry(pitch: [1700, 2100, 2900], seconds: 0.22, tones: whistle)]
        case (.parrot, .done): return (0..<4).map { Cry(pitch: [1900 + Double($0) * 200, 2700 + Double($0) * 200, 2200], seconds: 0.08, tones: whistle, pause: 0.03) }
        case (.parrot, .stroked): return [Cry(pitch: [2000, 2700, 2300], seconds: 0.14, tones: whistle)]
        case (_, .needsYou): return [call(companion, 1, pause: 0.08), call(companion, 1.25)]
        case (_, .done): return [call(companion, 1, pause: 0.06), call(companion, 1.12, pause: 0.06), call(companion, 1.28)]
        case (_, .stroked): return [call(companion, 0.92)]
        }
    }

    /// One call from any of the others, higher or lower by `by`.
    private static func call(_ companion: Companion, _ by: Double, pause: Double = 0.05) -> Cry {
        func cry(_ pitch: [Double], _ seconds: Double, _ tones: [Double], breath: Double = 0, flutter: Double = 0) -> Cry {
            Cry(pitch: pitch.map { $0 * by }, seconds: seconds, tones: tones, breath: breath, flutter: flutter, pause: pause)
        }
        switch companion {
        case .cat, .dog, .parrot, .fox: return yip(1080 * by, seconds: 0.11, pause: pause)
        case .rabbit: return cry([900, 1250, 1100], 0.09, [1, 0.3])
        case .hamster: return cry([1900, 2500, 2100], 0.08, [1, 0.35])
        case .panda: return cry([300, 380, 330, 270], 0.3, [1, 0.6, 0.35, 0.2], breath: 0.1, flutter: 11)
        case .redPanda: return cry([1250, 1500, 1150], 0.15, [1, 0.4, 0.15], flutter: 26)
        case .hedgehog: return cry([240, 320, 260], 0.12, [0.5, 0.3], breath: 0.9)
        case .frog: return cry([190, 260, 330], 0.24, [1, 0.9, 0.8, 0.6, 0.4], flutter: 34)
        case .penguin: return cry([420, 520, 440], 0.22, [1, 0.8, 0.7, 0.4, 0.3], breath: 0.1, flutter: 18)
        case .duck: return Cry(pitch: [330 * by, 360 * by, 250 * by], seconds: 0.17, breath: 0.35, pause: pause, mouth: [1150, 1350, 900])
        case .owl: return cry([350, 400, 370, 330], 0.32, [1, 0.12], breath: 0.03)
        }
    }

    /// Between -1 and 1, starting and ending in silence so it doesn't click.
    static func samples(_ companion: Companion, _ moment: Moment) -> [Double] { samples(cries(companion, moment)) }

    static func samples(_ cries: [Cry]) -> [Double] {
        var out: [Double] = [], seed: UInt32 = 1
        func noise() -> Double {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return Double(seed >> 16) / 32_768 - 1
        }
        for cry in cries {
            let count = Int(cry.seconds * rate), loudest = cry.tones.reduce(0, +) + cry.breath
            var turn = 0.0, wobble = 0.0, soft = 0.0, softer = 0.0, mouth = Resonance(), palate = Resonance()
            for index in 0..<count {
                let along = Double(index) / Double(count - 1), pitch = level(cry.pitch, along)
                if !cry.mouth.isEmpty {
                    // The pitch shakes, every other beat is weaker, and breath comes with the beat: that's the roughness.
                    wobble += (noise() - wobble) * 0.02
                    turn += pitch * (1 + wobble * cry.breath * 3) / rate
                    let beat = turn.truncatingRemainder(dividingBy: 1), odd = Int(turn) % 2 == 0 ? 1 : 1 - cry.breath * 0.8
                    let throat = (1 - 2 * beat) * odd + noise() * cry.breath * (1.3 - beat)
                    let open = level(cry.mouth, along)
                    let voice = mouth.pass(throat, open, width: 260) + 0.5 * palate.pass(throat, open * 1.9, width: 420)
                    // Takes the fizz off the top.
                    soft += (tanh(voice * 2.5) - soft) * 0.55
                    softer += (soft - softer) * 0.55
                    out.append(softer * min(1, along * cry.seconds / 0.008) * pow(1 - along, 0.7))
                    continue
                }
                turn += pitch / rate
                var value = 0.0
                for (overtone, amount) in cry.tones.enumerated() { value += amount * sin(2 * .pi * turn * Double(overtone + 1)) }
                value += cry.breath * noise()
                if cry.flutter > 0 { value *= 0.55 + 0.45 * sin(2 * .pi * cry.flutter * Double(index) / rate) }
                out.append(value / loudest * min(1, along * 12) * min(1, (1 - along) * 4))
            }
            out += [Double](repeating: 0, count: Int(cry.pause * rate))
        }
        // The same loudness for all of them: a low one with many overtones would come out quieter.
        let peak = out.map(abs).max() ?? 1
        return out.map { $0 / peak * 0.8 }
    }

    /// Where a glide has got to, `along` from 0 to 1.
    private static func level(_ points: [Double], _ along: Double) -> Double {
        let at = along * Double(points.count - 1), step = min(Int(at), points.count - 2)
        return points[step] + (points[step + 1] - points[step]) * (at - Double(step))
    }

    /// Lets through what's near one pitch, as a mouth does.
    private struct Resonance {
        private var (x1, x2, y1, y2) = (0.0, 0.0, 0.0, 0.0)
        mutating func pass(_ x: Double, _ hertz: Double, width: Double) -> Double {
            let turn = 2 * .pi * hertz / rate, alpha = sin(turn) * width / hertz / 2
            let y = (alpha * (x - x2) + 2 * cos(turn) * y1 - (1 - alpha) * y2) / (1 + alpha)
            (x2, x1, y2, y1) = (x1, x, y1, y)
            return y
        }
    }

    /// The sound as a WAV file, 16-bit mono.
    public static func wav(_ companion: Companion, _ moment: Moment) -> Data { wav(samples(companion, moment)) }

    static func wav(_ samples: [Double]) -> Data {
        var data = Data()
        func add<Number: FixedWidthInteger>(_ number: Number) { withUnsafeBytes(of: number.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        data += Data("RIFF".utf8); add(36 + bytes); data += Data("WAVEfmt ".utf8)
        add(UInt32(16)); add(UInt16(1)); add(UInt16(1)); add(UInt32(rate)); add(UInt32(rate) * 2); add(UInt16(2)); add(UInt16(16))
        data += Data("data".utf8); add(bytes)
        for sample in samples { add(Int16(sample * 32_767)) }
        return data
    }
}
