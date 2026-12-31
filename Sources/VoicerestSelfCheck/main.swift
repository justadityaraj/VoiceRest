import Darwin
import Foundation
import VoicerestCore

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments == ["--live"] || arguments == ["--live-soak"] || arguments == ["--listen"] {
    do {
        if arguments == ["--listen"] {
            try Live.run(seconds: 10, generatedRate: nil)
        } else if arguments == ["--live-soak"] {
            try Live.run(seconds: 300, generatedRate: 48000, forceDrops: true)
        } else {
            for rate in [44100.0, 48000.0] { try Live.run(seconds: 10, generatedRate: rate) }
        }
        exit(0)
    } catch {
        print("FAIL live · " + error.localizedDescription)
        exit(1)
    }
}
if arguments == ["--devices"] {
    for device in Device.all {
        print("\(device.name) · \(device.uid) · \(device.rate) Hz · \(device.frames) frames · in \(device.inputs) out \(device.outputs) · mic \(device.microphone)")
    }
    guard let mic = Device.builtInMic, mic.available else { exit(1) }
    print("Initial source \(mic.uid)")
    exit(0)
}
if arguments == ["--soak"] {
    var passed = true
    for block in [256, 128, 512] {
        if !BridgeCheck.simulate(rate: 48000, drift: 150, seconds: 1800, block: block, outputFrames: block) {
            passed = false
        }
    }
    let pass44 = BridgeCheck.simulate(rate: 44100, drift: -150, seconds: 1800)
    exit(passed && pass44 ? 0 : 1)
}
let faults = ["response", "isolation", "speakers", "resume", "notify", "settings", "preview", "bridge", "gain", "peak", "delay", "work", "silence", "click", "pause", "tail", "recovery", "finite"]
let inject: String?
if arguments.isEmpty || arguments == ["--offline"] {
    inject = nil
} else if arguments.count == 2, arguments.first == "--inject", faults.contains(arguments[1]) {
    inject = arguments[1]
} else {
    print("Usage: VoicerestSelfCheck [--devices | --live | --live-soak | --listen | --soak | --offline | --inject <\(faults.joined(separator: "|"))>]")
    exit(2)
}

var failures = [String]()
func check(_ passed: Bool, _ gate: String, _ value: Double, _ units: String = "") {
    let ok = passed && value.isFinite
    print("\(ok ? "PASS" : "FAIL") \(gate) \(String(format: "%.6f", value)) \(units)")
    if !ok { failures.append(gate) }
}

func run(_ mode: Processing) {
    print("Chain \(mode.rawValue) · 48 kHz mono · +12 dB · variable 1 to 1024 frames")
    check(FeatureCheck.settings(mode, inject: inject == "settings"), "settings", 18, "dB maximum")
    let signal = Fixtures.tone(24000, amplitude: 0.05)
    let quiet = Fixtures.render(signal, mode, boost: 0, speakers: true).suffix(4800).map(abs).max()!
    let loud = Fixtures.render(signal, mode, boost: inject == "speakers" ? 6 : 18, speakers: true).suffix(4800).map(abs).max()!
    let gain = 20 * log10(Double(loud / quiet))
    let compressed = Fixtures.render(signal, mode, boost: 18).suffix(4800).map(abs).max()!
    let matches = mode == .b ? loud == compressed : loud > compressed * 1.3
    check(matches && abs(gain - 18) < 0.01, "speakers", gain, "dB")
    let flatFrequency = mode == .d ? 400.0 : 1000.0
    let reference = Fixtures.tone(480000, frequency: flatFrequency)
    let tone = Fixtures.render(reference, mode, boost: inject == "gain" ? 18 : 12)
    let increase = Levels.loudness(tone) - Levels.loudness(reference)
    check(abs(increase - 12) <= 1, "gain", increase, "LU")

    let burst = Fixtures.tone(12000, amplitude: 0.99)
    var limited = Fixtures.render(burst + [Float](repeating: 0, count: 2400), mode)
    if inject == "peak" { limited = burst }
    let peak = Levels.truePeak(limited)
    check(peak <= -1, "peak", peak, "dBTP")

    var pulse = [Float](repeating: 0, count: 1024)
    pulse[128] = 0.01
    var response = Fixtures.render(pulse, mode)
    if inject == "delay" { response.insert(contentsOf: [Float](repeating: 0, count: 48), at: 0) }
    let lag = Levels.delay(pulse, response) ?? -1
    check(lag == 96, "delay", Double(lag), "frames")

    let zeros = [Float](repeating: 0, count: 48000)
    var silent = Fixtures.render(zeros, mode)
    if inject == "silence" { silent[500] = 0.0001 }
    check(silent.allSatisfy { $0 == 0 }, "silence", Double(silent.map(abs).max()!))
    let soft = Fixtures.tone(9600, amplitude: 0.001)
    var spaced = Fixtures.render(soft + zeros + soft, mode)
    if inject == "pause" { spaced[32000] = 0.01 }
    if inject == "tail" { spaced.replaceSubrange(57600..., with: zeros.prefix(9600)) }
    let pause = spaced[24000..<57600].map(abs).max()!
    check(pause < 1e-8, "pause", Double(pause))
    let onset = spaced[57696..<57744].map(abs).max()!
    let ending = spaced.suffix(96).map(abs).max()!
    check(min(onset, ending) > 0.003, "tail", Double(min(onset, ending)))

    var after = Fixtures.render(burst + zeros + soft, mode)
    if inject == "recovery" { after = after.map { $0 * 0.1 } }
    let recovered = Double(after.suffix(4800).map(abs).max()!) / Double(Fixtures.render(soft, mode).suffix(4800).map(abs).max()!)
    check(abs(recovered - 1) < 0.02, "recovery", recovered, "ratio")

    var sanitized = Fixtures.render([.nan, .infinity, -.infinity, .greatestFiniteMagnitude] + zeros + soft, mode)
    if inject == "finite" { sanitized[0] = .nan }
    check(sanitized.allSatisfy(\.isFinite) && sanitized.suffix(96).map(abs).max()! > 0.003, "finite", Double(sanitized.filter { !$0.isFinite }.count), "invalid")
    let jump = Fixtures.switching(mode, inject == "click")
    check(jump < 0.015, "click", jump, "max step")
    let cpu = Fixtures.cpu(mode, inject == "work")
    check(cpu > 0 && cpu < 5, "work", cpu, "% core over 120 s")
}

print("\(ProcessInfo.processInfo.operatingSystemVersionString) · offline")
for mode in Processing.allCases { run(mode) }
for rate in [48000.0, 44100.0] {
    for (hz, target) in [(90, -3.0), (250, -3.0), (2500, 6.0)] {
        let gain = Fixtures.response(frequency: Double(hz), rate: Int(rate), inject: inject == "response")
        check(abs(gain - target) <= 0.5, "response", gain, "dB at \(hz) Hz · D · \(Int(rate)) Hz")
    }
    let previews = Processing.allCases.map { FeatureCheck.preview($0, outputRate: Int(rate), fault: inject) }
    check(previews.allSatisfy(\.audio), "preview", rate, "Hz")
    check(previews.allSatisfy(\.isolated), "isolation", rate, "Hz")
    check(RecoveryCheck.resume(rate: rate, inject: inject == "resume"), "resume", rate, "Hz")
    check(RecoveryCheck.sustained(rate: rate, inject: inject == "notify") && RecoveryCheck.rebuild(rate: rate), "notify", rate, "Hz")
    let ok = BridgeCheck.simulate(rate: rate, drift: 150, seconds: 5, block: 128, fault: inject)
    check(ok && BridgeCheck.toleratesLateBlock(inputRate: rate), "bridge", rate, "Hz")
}
var usage = rusage()
if getrusage(RUSAGE_SELF, &usage) == 0 {
    print(String(format: "Peak SelfCheck RSS %.2f MiB", Double(usage.ru_maxrss) / 1048576))
}
guard failures.isEmpty else { exit(1) }
print("VoicerestSelfCheck passed")
