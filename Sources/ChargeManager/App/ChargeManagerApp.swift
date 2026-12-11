import AppKit
import CoreServices
import SwiftUI

private enum ChargeWindow {
    static let id = "charge-overview"
}

@main
struct ChargeManagerApp: App {
    @NSApplicationDelegateAdaptor(ChargeAppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup("充电管理", id: ChargeWindow.id, for: String.self) { _ in
            MainWindowView(model: delegate.model)
        } defaultValue: {
            ChargeWindow.id
        }
        .defaultSize(width: 620, height: 660)
        .restorationBehavior(.disabled)
        .commands { CommandGroup(replacing: .newItem) {} }

        MenuBarExtra {
            ChargeMenuBarRoot(delegate: delegate)
        } label: {
            Image(systemName: batteryIconName(delegate.model.battery))
                .accessibilityLabel("充电管理")
                .accessibilityValue(batteryStateLabel(delegate.model.battery))
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(model: delegate.model)
        }
    }
}

private struct ChargeMenuBarRoot: View {
    let delegate: ChargeAppDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        MenuBarPanel(model: delegate.model) {
            delegate.activate()
            openWindow(id: ChargeWindow.id, value: ChargeWindow.id)
        } quit: {
            NSApp.terminate(nil)
        }
    }
}

@MainActor
final class ChargeAppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var launchedToMenuBar = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        launchedToMenuBar = event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if launchedToMenuBar {
            NSApp.setActivationPolicy(.accessory)
            Task { @MainActor [weak self] in
                if self?.launchedToMenuBar == true { NSApp.hide(nil) }
            }
        } else {
            activate()
        }
        model.updateAppearance()
        model.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        activate()
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model.updateLoginStatus()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
    }

    func activate() {
        launchedToMenuBar = false
        NSApp.setActivationPolicy(.regular)
        NSApp.unhide(nil)
        NSApp.activate()
    }
}
