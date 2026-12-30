import AppKit
import VoiceAppCore

@main
final class App: NSObject, NSApplicationDelegate {
    private var item: NSStatusItem!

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
        menu.addItem(withTitle: "Off", action: nil, keyEquivalent: "")
        menu.addItem(withTitle: "Quit VoiceApp", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
    }
}
