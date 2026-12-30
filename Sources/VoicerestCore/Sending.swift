import Foundation
import VoiceAudioRT

package struct FeedMonitor {
    private var lastFrames: UInt64 = 0
    private var lastActivity: TimeInterval
    private var counted: UInt64 = 0
    private var recent: [TimeInterval] = []

    package init(now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        lastActivity = now
    }

    package mutating func check(_ stats: VAStats, now: TimeInterval = ProcessInfo.processInfo.systemUptime) throws -> Bool {
        let total = stats.underruns + stats.overruns
        if total > counted {
            recent.removeAll { now - $0 >= 10 }
            guard total - counted <= 3 - UInt64(recent.count) else {
                throw AudioFault("Repeated audio dropouts.")
            }
            recent.append(contentsOf: repeatElement(now, count: Int(total - counted)))
            counted = total
        }
        if stats.frames != lastFrames {
            lastFrames = stats.frames
            lastActivity = now
        }
        guard now - lastActivity <= 2 else { throw AudioFault("Audio callbacks stopped. Check microphone access.") }
        return lastFrames > 0
    }
}

package protocol AudioStream {
    func check() throws -> Bool
    func stop()
}

extension Feed: AudioStream {}

package final class Sending<Stream: AudioStream> {
    package enum State: Equatable {
        case starting, live, retrying, stopped(String)
    }

    package private(set) var stream: Stream?
    private let start: () throws -> Stream
    private let notify: (String) -> Void
    private var retryAt: TimeInterval?
    private var attempts = 0
    private var liveSince: TimeInterval?
    private var terminal: String?

    package init(start: @escaping () throws -> Stream, notify: @escaping (String) -> Void) {
        self.start = start
        self.notify = notify
    }

    package func poll(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> State {
        if let terminal { return .stopped(terminal) }
        if let retryAt, now < retryAt { return .retrying }
        do {
            if stream == nil {
                if retryAt != nil { attempts += 1 }
                retryAt = nil
                stream = try start()
            }
            guard try stream?.check() == true else { return .starting }
            if let liveSince {
                if now - liveSince >= 10 { attempts = 0 }
            } else {
                liveSince = now
            }
            return .live
        } catch {
            stream?.stop()
            stream = nil
            liveSince = nil
            guard attempts < 3 else {
                let message = VoicerestCore.name + " stopped sending: " + error.localizedDescription
                terminal = message
                notify(message)
                return .stopped(message)
            }
            retryAt = now + Double(1 << attempts)
            return .retrying
        }
    }

    package func stop() {
        terminal = ""
        stream?.stop()
        stream = nil
    }

    deinit { stop() }
}
