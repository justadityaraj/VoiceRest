import AppKit
import VoicerestCore

@main
final class App: NSObject, NSApplicationDelegate {
    private var panel: Menu!
    private var sending: Sending<Feed>?
    private let alerts = Alerts()
    private var preview: PreviewSession?
    private var key: StopKey?
    private var timer: Timer?
    private var request: UUID?
    private var output: Device?
    private var micUID = UserDefaults.standard.string(forKey: "microphone") ?? Device.builtInMic?.uid
    private var microphones: [Device] = []
    private var settings: Settings?
    private var isPreview = false
    private var status = "Off"
    private var problem: String?
    private var active: Bool { request != nil }

    static func main() {
        let app = NSApplication.shared
        Settings.migrate()
        let delegate = App()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = Menu(owner: self)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(stop),
            name: NSWorkspace.willSleepNotification, object: nil)
        refresh()
    }

    func applicationWillTerminate(_ notification: Notification) { stop() }

    func refresh() {
        microphones = Device.all.filter(\.microphone)
        if micUID == nil { micUID = microphones.first(where: \.builtIn)?.uid }
        if !active { selectOutput(Device.output) }
        panel.sources(microphones, selected: micUID)
        update()
    }

    private func selectOutput(_ device: Device?) {
        output = device
        settings = micUID.map { Settings(mic: $0, output: device?.uid ?? "", builtIn: device?.builtIn ?? true) }
    }

    private func update() {
        panel.display(status: status, problem: problem, active: active, previewing: isPreview,
                      hotKey: key?.registered == true, settings: settings, output: output?.name)
    }

    @objc func selectMic(_ item: NSMenuItem) {
        guard !active, let uid = item.representedObject as? String else { return }
        micUID = uid
        UserDefaults.standard.set(uid, forKey: "microphone")
        problem = nil
        refresh()
    }

    @objc func selectChain(_ item: NSMenuItem) {
        guard !isPreview, let processing = item.representedObject as? Processing else { return }
        settings?.processing = processing
        apply()
    }

    @objc func speakers() {
        guard !isPreview, let settings else { return }
        settings.speakers.toggle()
        apply()
    }

    @objc func adjust(_ slider: NSSlider) {
        guard !isPreview else { return }
        settings?.boost = slider.floatValue.rounded()
        apply()
    }

    @objc func strength(_ item: NSMenuItem) {
        guard !isPreview else { return }
        settings?.boost = Float(item.tag)
        apply()
    }

    private func apply() {
        if let settings { sending?.stream?.chain.set(boost: settings.boost, processing: settings.processing, speakers: settings.speakers) }
        update()
    }

    @objc func toggle() {
        if active { stop() } else { begin(preview: false) }
    }

    @objc func hearMyself() {
        if isPreview { stop() } else { begin(preview: true) }
    }

    private func begin(preview: Bool) {
        stop()
        refresh()
        guard let settings, microphones.contains(where: { $0.uid == settings.mic }) else {
            finish("Select an available physical microphone.")
            return
        }
        guard let output else { finish("Check your sound output."); return }
        guard preview ? output.canPreview : output.uid != BlackHoleSink.device?.uid else {
            finish("Choose physical speakers or headphones for playback.")
            return
        }
        let token = UUID()
        request = token
        isPreview = preview
        status = "Starting…"
        key = StopKey { [weak self] in self?.stop() }
        update()
        Permissions.microphone { [weak self] allowed in
            guard let self, self.request == token else { return }
            guard allowed else { self.finish(Permissions.denied); return }
            do {
                if preview {
                    guard output.available, output.uid == Device.output?.uid else {
                        self.finish("Output changed. Preview discarded.")
                        return
                    }
                    let clip = try PreviewSession(uid: settings.mic, boost: settings.boost,
                                                  processing: settings.processing, speakers: settings.speakers, output: output)
                    try clip.start()
                    self.preview = clip
                } else {
                    self.alerts.prepare()
                    self.sending = Sending(start: { [weak self] in
                        guard let settings = self?.settings else { throw AudioFault("No microphone selected.") }
                        let feed = try Feed(uid: settings.mic, boost: settings.boost, processing: settings.processing, speakers: settings.speakers)
                        try feed.start()
                        return feed
                    }, notify: self.alerts.post)
                }
                let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
                self.timer = timer
                RunLoop.main.add(timer, forMode: .common)
                self.tick()
            } catch { self.finish(error.localizedDescription) }
        }
    }

    private func tick() {
        let previous = status
        do {
            if let sending {
                let current = Device.output
                if current?.uid != output?.uid {
                    selectOutput(current)
                    apply()
                }
                switch sending.poll() {
                case .live: status = "Live"
                case .starting: status = "Starting…"
                case .retrying: status = "Reconnecting…"
                case .stopped(let message): finish(message); return
                }
                if panel.visible { panel.meters(sending.stream?.peaks() ?? (0, 0)) }
            } else if let preview {
                guard let label = try preview.step().status else { stop(); return }
                status = label
            }
        } catch { finish(error.localizedDescription); return }
        if status != previous { update() }
    }

    @objc func stop() { finish(nil) }

    private func finish(_ message: String?) {
        request = nil
        timer?.invalidate()
        timer = nil
        key = nil
        sending?.stop()
        sending = nil
        preview = nil
        status = "Off"
        problem = message
        isPreview = false
        panel.meters((0, 0))
        update()
    }
}
