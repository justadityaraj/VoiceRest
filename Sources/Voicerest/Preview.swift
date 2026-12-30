import VoicerestCore

extension PreviewSession.Phase {
    var status: String? {
        switch self {
        case .recording(let left): return "Recording \(left)s · Feed off"
        case .original(let left): return "Original \(left)s · Feed off"
        case .gap: return "Up next · Processed"
        case .processed(let left): return "Processed \(left)s · Feed off"
        case .done: return nil
        }
    }
}
