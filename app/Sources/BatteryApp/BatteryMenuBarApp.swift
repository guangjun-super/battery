import AppKit
import Foundation

@MainActor
final class BatteryAppDelegate: NSObject, NSApplicationDelegate {
    private let statusBarController = BatteryStatusBarController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        statusBarController.start()
    }
}

@main
struct BatteryMenuBarApp {
    static func main() {
        let application = NSApplication.shared
        let delegate = BatteryAppDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) {
            application.run()
        }
    }
}
