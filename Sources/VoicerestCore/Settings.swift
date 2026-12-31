import Foundation

public struct Settings {
    private let defaults: UserDefaults
    public let mic: String
    private let output: String
    private let builtIn: Bool

    public init(mic: String, output: String, builtIn: Bool, defaults: UserDefaults = .standard) {
        self.mic = mic
        self.output = output
        self.builtIn = builtIn
        self.defaults = defaults
    }

    package static func migrate(defaults: UserDefaults = .standard, from domain: String = "com.adityarajsingh.VoiceApp") {
        guard !defaults.bool(forKey: "migratedSettings"),
              let previous = defaults.persistentDomain(forName: domain) else { return }
        for (key, value) in previous where defaults.object(forKey: key) == nil {
            if key == "microphone" || ["chain.", "boost.", "speakers."].contains(where: key.hasPrefix) {
                defaults.set(value, forKey: key)
            }
        }
        defaults.set(true, forKey: "migratedSettings")
    }

    public var processing: Processing {
        get { defaults.string(forKey: "chain.\(mic)").flatMap(Processing.init) ?? .d }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "chain.\(mic)") }
    }

    public var speakers: Bool {
        get { defaults.object(forKey: "speakers.\(output)") as? Bool ?? builtIn }
        nonmutating set { defaults.set(newValue, forKey: "speakers.\(output)") }
    }

    public var maximum: Float { 18 }

    public var boost: Float {
        get {
            let stored = (defaults.object(forKey: "boost.\(mic)") as? NSNumber)?.floatValue ?? 12
            return min(maximum, max(0, stored))
        }
        nonmutating set { defaults.set(min(maximum, max(0, newValue)), forKey: "boost.\(mic)") }
    }
}
