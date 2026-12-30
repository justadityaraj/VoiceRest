import AppKit
import VoiceAppCore

@main
final class App: NSObject, NSApplicationDelegate {
    private var item: NSStatusItem!

    private var feed: Feed?
    private var timer: Timer?
    private let status = NSMenuItem(title: "Off", action: nil, keyEquivalent: "")
    private let toggle = NSMenuItem(title: "Turn On", action: #selector(enable), keyEquivalent: "")
    private var active = false

    @objc private func enable() {
        if active { stop(); return }
        guard let source = Device.builtInMic else {
            status.title = "Built-in microphone unavailable."
            return
        }
        active = true
        toggle.title = "Stop"
        status.title = "Starting…"
        Permissions.microphone { [weak self] allowed in
            guard let self, self.active else { return }
            guard allowed else { self.stop(Permissions.denied); return }
            do {
                let feed = try Feed(uid: source.uid, boost: 6, processing: .b)
                try feed.start()
                self.feed = feed
                let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
                    guard let self, let feed = self.feed else { return }
                    do {
                        if try feed.check() { self.status.title = "Live · " + source.name + " → BlackHole 2ch" }
                    } catch { self.stop(error.localizedDescription) }
                }
                self.timer = timer
                RunLoop.main.add(timer, forMode: .common)
            } catch { self.stop(error.localizedDescription) }
        }
    }

    private func stop(_ message: String = "Off") {
        active = false
        timer?.invalidate()
        timer = nil
        feed?.stop()
        feed = nil
        toggle.title = "Turn On"
        status.title = message
    }

    func applicationWillTerminate(_ notification: Notification) { stop() }

    static func main() {
        let app = NSApplication.shared
        let delegate = App()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = VoiceAppCore.name
        let menu = NSMenu()
        menu.addItem(status)
        toggle.target = self
        menu.addItem(toggle)
        menu.addItem(withTitle: "Quit VoiceApp", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
    }
}
