import VoicerestCore

extension PreviewSession.Phase {
    var status: String? {
        switch self {
        case .recording(let left): return "Recording \(left)s · Feed off"
        case .playing(let left): return "Playing \(left)s · Feed off"
        case .done: return nil
        }
    }
}
