import UserNotifications
import AppKit

class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let openAction = UNNotificationAction(identifier: "OPEN_TERMINAL", title: "Open in Terminal", options: [.foreground])
        let category = UNNotificationCategory(
            identifier: "AGENT_DONE",
            actions: [openAction],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        center.setNotificationCategories([category])

        let args = CommandLine.arguments
        if args.count < 2 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { NSApp.terminate(nil) }
            return
        }

        let title = args.count > 1 ? args[1] : "Agent"
        let subtitle = args.count > 2 ? args[2] : ""
        let body = args.count > 3 ? args[3] : ""
        let soundName = args.count > 4 ? args[4] : "default"
        let groupId = args.count > 5 ? args[5] : "agent-default"
        let cwd = args.count > 6 ? args[6] : ""
        let tabPos = args.count > 7 ? args[7] : ""

        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            guard granted else {
                fputs("Notification permission denied\n", stderr)
                exit(1)
            }

            let content = UNMutableNotificationContent()
            content.title = title
            content.subtitle = subtitle
            content.body = body
            content.threadIdentifier = groupId
            content.categoryIdentifier = "AGENT_DONE"
            content.sound = soundName == "default" ? .default : UNNotificationSound(named: UNNotificationSoundName(soundName))
            content.userInfo = ["cwd": cwd, "groupId": groupId, "tabPos": tabPos]

            let request = UNNotificationRequest(identifier: groupId, content: content, trigger: nil)
            center.add(request) { error in
                if let error = error { fputs("Notification error: \(error)\n", stderr) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { NSApp.terminate(nil) }
            }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler handler: @escaping () -> Void) {
        if response.actionIdentifier == UNNotificationDismissActionIdentifier {
            handler()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.terminate(nil) }
            return
        }

        activateTerminal(userInfo: response.notification.request.content.userInfo)
        handler()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { NSApp.terminate(nil) }
    }

    func activateTerminal(userInfo: [AnyHashable: Any]) {
        let tabPosStr = userInfo["tabPos"] as? String ?? ""

        let warpApps = NSRunningApplication.runningApplications(withBundleIdentifier: "dev.warp.Warp-Stable")
        guard let warp = warpApps.first else {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Warp.app"))
            return
        }

        warp.activate(options: [])

        if let tabPos = Int(tabPosStr), tabPos >= 0 && tabPos < 9 {
            usleep(300_000)
            switchToTab(position: tabPos)
        }
    }

    func switchToTab(position: Int) {
        let keyCodes: [CGKeyCode] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        guard position >= 0 && position < keyCodes.count else { return }

        let src = CGEventSource(stateID: CGEventSourceStateID(rawValue: 1)!)
        if let down = CGEvent(keyboardEventSource: src, virtualKey: keyCodes[position], keyDown: true),
           let up = CGEvent(keyboardEventSource: src, virtualKey: keyCodes[position], keyDown: false) {
            down.flags = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue)
            up.flags = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue)
            down.post(tap: CGEventTapLocation.cghidEventTap)
            up.post(tap: CGEventTapLocation.cghidEventTap)
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
