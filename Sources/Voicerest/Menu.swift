import AppKit
import VoicerestCore

final class Menu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private unowned let owner: App
    private let title = NSMenuItem()
    private let detail = NSMenuItem()
    private let toggle = NSMenuItem()
    private let mic = NSMenuItem()
    private let plain = NSMenuItem()
    private let shaped = NSMenuItem()
    private let clear = NSMenuItem()
    private let speakers = NSMenuItem()
    private let boost = NSMenuItem()
    private let preview = NSMenuItem()
    private let destination = NSMenuItem()
    private let slider = NSSlider(frame: NSRect(x: 20, y: 4, width: 256, height: 22))
    private let input = Meter(name: "Input")
    private let output = Meter(name: "Output")
    private(set) var visible = false

    init(owner: App) {
        self.owner = owner
        super.init()
        menu.delegate = self
        menu.minimumWidth = 296
        menu.autoenablesItems = false
        menu.addItem(title)
        menu.addItem(detail)
        configure(toggle, "Turn On", #selector(App.toggle))
        menu.addItem(.separator())
        menu.addItem(mic)
        let destination = NSMenuItem(title: "Send to BlackHole 2ch", action: nil, keyEquivalent: "")
        destination.isEnabled = false
        menu.addItem(destination)
        menu.addItem(.separator())
        configure(plain, "B   Gain + limiter", #selector(App.selectChain))
        configure(shaped, "C   Add EQ + compression", #selector(App.selectChain))
        configure(clear, "D   Clear", #selector(App.selectChain))
        plain.representedObject = Processing.b
        shaped.representedObject = Processing.c
        clear.representedObject = Processing.d
        configure(speakers, "Speakers · Bypass compression in C and D", #selector(App.speakers))
        menu.addItem(boost)
        slider.target = owner
        slider.action = #selector(App.adjust)
        slider.isContinuous = true
        slider.setAccessibilityLabel("Strength in decibels")
        let holder = NSView(frame: NSRect(x: 0, y: 0, width: 296, height: 30))
        holder.addSubview(slider)
        add(holder, "Strength")
        add(input.view, "Input peak")
        add(output.view, "Output peak")
        menu.addItem(.separator())
        configure(preview, "Hear Myself", #selector(App.hearMyself))
        menu.addItem(self.destination)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Voicerest", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        for label in [title, detail, self.destination] { label.isEnabled = false }
        item.menu = menu
    }

    private func configure(_ entry: NSMenuItem, _ name: String, _ action: Selector) {
        entry.title = name
        entry.target = owner
        entry.action = action
        menu.addItem(entry)
    }

    private func add(_ view: NSView, _ name: String) {
        let entry = NSMenuItem(title: name, action: nil, keyEquivalent: "")
        entry.view = view
        menu.addItem(entry)
    }

    func menuWillOpen(_ menu: NSMenu) {
        visible = true
        owner.refresh()
    }

    func menuDidClose(_ menu: NSMenu) { visible = false }

    func sources(_ devices: [Device], selected: String?) {
        let options = NSMenu()
        mic.title = "Mic · " + (devices.first { $0.uid == selected }?.name ?? "Select microphone")
        for device in devices {
            let option = options.addItem(withTitle: device.name, action: #selector(App.selectMic), keyEquivalent: "")
            option.target = owner
            option.representedObject = device.uid
            option.state = device.uid == selected ? .on : .off
        }
        mic.submenu = options
    }

    func display(status: String, problem: String?, active: Bool, previewing: Bool, hotKey: Bool,
                 settings: Settings?, output: String?) {
        let symbol = problem != nil ? "exclamationmark.triangle" : (previewing ? "ear" : (active ? "mic.fill" : "mic.slash"))
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        item.button?.imagePosition = .imageLeading
        item.button?.title = previewing ? " " + String(status.prefix(while: { $0 != "·" })) : (active ? " " + status : "")
        item.button?.toolTip = problem ?? "Voicerest · " + status
        item.button?.setAccessibilityLabel("Voicerest, " + (problem ?? status))
        title.title = VoicerestCore.name + " · " + status
        detail.title = problem ?? (active && !hotKey ? "Stop shortcut unavailable" : "")
        detail.isHidden = detail.title.isEmpty
        toggle.title = previewing ? "Cancel Preview" : (active ? "Stop Sending" : "Turn On")
        toggle.keyEquivalent = active && hotKey ? "m" : ""
        toggle.keyEquivalentModifierMask = [.command, .option, .shift]
        mic.isEnabled = !active
        for control in [plain, shaped, clear, speakers, boost] { control.isEnabled = !previewing && settings != nil }
        plain.state = settings?.processing == .b ? .on : .off
        shaped.state = settings?.processing == .c ? .on : .off
        clear.state = settings?.processing == .d ? .on : .off
        shaped.title = settings?.speakers == true ? "C   Add EQ" : "C   Add EQ + compression"
        speakers.state = settings?.speakers == true ? .on : .off
        slider.isEnabled = !previewing && settings != nil
        let maximum = Int(settings?.maximum ?? 18)
        let value = Int(settings?.boost ?? 0)
        slider.maxValue = Double(maximum)
        slider.integerValue = value
        slider.setAccessibilityValueDescription("+\(value) decibels")
        boost.title = "Strength · +\(value) dB"
        if boost.submenu?.numberOfItems != maximum + 1 {
            let options = NSMenu()
            for i in 0...maximum {
                let option = options.addItem(withTitle: "+\(i) dB", action: #selector(App.strength), keyEquivalent: "")
                option.target = owner
                option.tag = i
            }
            boost.submenu = options
        }
        boost.submenu?.items.forEach { $0.state = $0.tag == value ? .on : .off }
        preview.isHidden = previewing
        preview.title = active ? "Stop & Hear Myself · 5s" : "Hear Myself · 5s"
        destination.title = "Original then Processed · " + (output ?? "No output")
    }

    func meters(_ values: (Float, Float)) {
        input.set(values.0)
        output.set(values.1)
    }
}

private final class Meter {
    let view = NSView(frame: NSRect(x: 0, y: 0, width: 296, height: 24))
    private let level = NSLevelIndicator(frame: NSRect(x: 78, y: 7, width: 128, height: 10))
    private let value = NSTextField(labelWithString: "")

    init(name: String) {
        let caption = NSTextField(labelWithString: name)
        caption.frame = NSRect(x: 22, y: 4, width: 54, height: 17)
        value.frame = NSRect(x: 210, y: 4, width: 66, height: 17)
        value.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        value.alignment = .right
        level.levelIndicatorStyle = .continuousCapacity
        level.minValue = -60
        level.maxValue = 0
        level.warningValue = -6
        level.criticalValue = -1
        level.setAccessibilityLabel(name + " peak in dBFS")
        [caption, level, value].forEach { view.addSubview($0) }
        set(0)
    }

    func set(_ amplitude: Float) {
        let db = 20 * log10(Double(max(0.000001, amplitude)))
        level.doubleValue = min(0, max(-60, db))
        value.stringValue = amplitude >= 1 ? "Clip" : (db <= -60 ? "≤−60 dB" : String(format: "%.0f dB", db))
        level.setAccessibilityValueDescription(value.stringValue)
    }
}
