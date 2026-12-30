import AVFoundation
import Foundation

enum Permissions {
    static let denied = "Allow Voicerest in System Settings → Privacy & Security → Microphone."

    static func microphone(_ reply: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: reply(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { allowed in
                DispatchQueue.main.async { reply(allowed) }
            }
        default: reply(false)
        }
    }
}
