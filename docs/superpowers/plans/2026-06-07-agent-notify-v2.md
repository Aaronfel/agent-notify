# agent-notify v2 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace macOS system notifications with custom NSWindow-based notifications — zero required permissions, expandable messages, instant click response.

**Architecture:** Single-process server with IPC via `NSDistributedNotificationCenter`. First invocation becomes server (manages floating NSWindow stack), subsequent invocations post a distributed notification and exit. Server terminates 5s after last window dismissed.

**Tech Stack:** Swift, AppKit (NSWindow, NSView, Auto Layout), CoreGraphics (CGEvent for tab switching)

**Spec:** `docs/superpowers/specs/2026-06-07-agent-notify-v2-design.md`

---

## File Structure

| File | Action | Responsibility |
|------|--------|---------------|
| `src/AgentNotifier.swift` | **Rewrite** | Entry point, client/server IPC, config, notification view (Auto Layout), stack manager, terminal activation |
| `hooks/claude-code/stop-notify.sh` | **Modify:7-12** | Remove 200-char truncation of last_assistant_message |
| `install.sh` | **Modify:1,34,46-73,130-147** | Bump version, remove `-framework UserNotifications`, remove `NSUserNotificationAlertStyle` from plist, update permissions text |
| `config/Info.plist.template` | **Modify:23-24** | Remove `NSUserNotificationAlertStyle` key |
| `.github/workflows/release.yml` | **Modify:20,27** | Remove `-framework UserNotifications` from both arch builds |
| `README.md` | **Modify:49-119** | Update how-it-works, permissions, config, troubleshooting |

---

### Task 1: Rewrite src/AgentNotifier.swift

**Files:**
- Rewrite: `src/AgentNotifier.swift`

This is the core of v2 — a full rewrite replacing `UNUserNotificationCenter` with custom `NSWindow` notifications, IPC via `NSDistributedNotificationCenter`, Auto Layout UI, and a notification stack manager.

- [ ] **Step 1: Write the complete rewrite**

Replace the entire contents of `src/AgentNotifier.swift` with:

```swift
import AppKit

// MARK: - Constants

private enum C {
    static let windowWidth: CGFloat = 360
    static let padding: CGFloat = 16
    static let cornerRadius: CGFloat = 16
    static let sectionGap: CGFloat = 12
    static let stackMargin: CGFloat = 16
    static let stackGap: CGFloat = 8
    static let iconSize: CGFloat = 40
    static let dismissSize: CGFloat = 24
    static let buttonHeight: CGFloat = 36
    static let buttonRadius: CGFloat = 8

    static let bg = NSColor(red: 0.110, green: 0.110, blue: 0.118, alpha: 0.941)
    static let titleColor = NSColor(red: 0.980, green: 0.980, blue: 0.976, alpha: 1)
    static let subtitleColor = NSColor(red: 0.420, green: 0.420, blue: 0.439, alpha: 1)
    static let bodyColor = NSColor(red: 0.557, green: 0.557, blue: 0.576, alpha: 1)
    static let accent = NSColor(red: 0, green: 0.737, blue: 0.831, alpha: 1)
    static let accentDark = NSColor(red: 0, green: 0.592, blue: 0.655, alpha: 1)
    static let dimBg = NSColor(red: 0.165, green: 0.165, blue: 0.180, alpha: 1)
}

// MARK: - Config

struct NotifyConfig {
    var sound = "Glass"
    var soundEnabled = true

    static func load() -> NotifyConfig {
        var config = NotifyConfig()
        let path = (NSHomeDirectory() as NSString).appendingPathComponent(".agent-notify/config.json")
        guard let data = FileManager.default.contents(atPath: path),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return config
        }
        if let s = json["sound"] as? String { config.sound = s }
        if let e = json["sound_enabled"] as? Bool { config.soundEnabled = e }
        return config
    }
}

// MARK: - ActionButton

private class ActionButton: NSView {
    var onClick: (() -> Void)?
    private var gradient: CAGradientLayer?

    init(title: String, bg: NSColor? = nil, gradientColors: [CGColor]? = nil, textColor: NSColor) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = C.buttonRadius
        if let bg = bg { layer?.backgroundColor = bg.cgColor }
        if let colors = gradientColors {
            let g = CAGradientLayer()
            g.colors = colors
            g.startPoint = CGPoint(x: 0, y: 0.5)
            g.endPoint = CGPoint(x: 1, y: 0.5)
            g.cornerRadius = C.buttonRadius
            layer?.insertSublayer(g, at: 0)
            gradient = g
        }
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = textColor
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: C.buttonHeight)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }
    override func layout() { super.layout(); gradient?.frame = bounds }
    override func mouseDown(with event: NSEvent) { alphaValue = 0.7 }
    override func mouseUp(with event: NSEvent) {
        alphaValue = 1.0
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }
}

// MARK: - NotificationView

protocol NotificationViewDelegate: AnyObject {
    func notificationViewDidClickOpen(_ view: NotificationView)
    func notificationViewDidClickDismiss(_ view: NotificationView)
    func notificationViewDidToggleExpand(_ view: NotificationView)
}

class NotificationView: NSView {
    weak var delegate: NotificationViewDelegate?
    let data: [String: String]
    private let bodyLabel = NSTextField(wrappingLabelWithString: "")
    private let showMoreBtn: NSButton
    private var isExpanded = false
    private var sepToShowMore: NSLayoutConstraint!
    private var sepToBody: NSLayoutConstraint!

    init(data: [String: String]) {
        self.data = data
        showMoreBtn = NSButton(title: "Show More", target: nil, action: nil)
        super.init(frame: NSRect(x: 0, y: 0, width: C.windowWidth, height: 0))
        showMoreBtn.target = self
        showMoreBtn.action = #selector(toggleShowMore)
        setupView()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupView() {
        wantsLayer = true
        layer?.backgroundColor = C.bg.cgColor
        layer?.cornerRadius = C.cornerRadius
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.376
        layer?.shadowOffset = CGSize(width: 0, height: -8)
        layer?.shadowRadius = 16
        translatesAutoresizingMaskIntoConstraints = false

        let icon = NSImageView()
        icon.image = NSApp.applicationIconImage
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.wantsLayer = true
        icon.layer?.cornerRadius = 10
        icon.layer?.masksToBounds = true
        icon.translatesAutoresizingMaskIntoConstraints = false
        addSubview(icon)

        let title = NSTextField(labelWithString: data["title"] ?? "Agent")
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.textColor = C.titleColor
        title.translatesAutoresizingMaskIntoConstraints = false
        addSubview(title)

        let subtitle = NSTextField(labelWithString: data["subtitle"] ?? "")
        subtitle.font = .systemFont(ofSize: 12, weight: .medium)
        subtitle.textColor = C.subtitleColor
        subtitle.translatesAutoresizingMaskIntoConstraints = false
        addSubview(subtitle)

        let xBtn = NSButton(title: "✕", target: self, action: #selector(dismissClicked))
        xBtn.isBordered = false
        xBtn.wantsLayer = true
        xBtn.layer?.cornerRadius = C.dismissSize / 2
        xBtn.layer?.backgroundColor = C.dimBg.cgColor
        xBtn.font = .systemFont(ofSize: 12, weight: .medium)
        xBtn.contentTintColor = C.subtitleColor
        xBtn.translatesAutoresizingMaskIntoConstraints = false
        addSubview(xBtn)

        bodyLabel.maximumNumberOfLines = 3
        bodyLabel.cell?.truncatesLastVisibleLine = true
        bodyLabel.preferredMaxLayoutWidth = C.windowWidth - C.padding * 2
        bodyLabel.translatesAutoresizingMaskIntoConstraints = false
        let ps = NSMutableParagraphStyle()
        ps.lineHeightMultiple = 1.4
        bodyLabel.attributedStringValue = NSAttributedString(
            string: data["body"] ?? "",
            attributes: [
                .font: NSFont.systemFont(ofSize: 13),
                .foregroundColor: C.bodyColor,
                .paragraphStyle: ps
            ]
        )
        addSubview(bodyLabel)

        showMoreBtn.isBordered = false
        showMoreBtn.contentTintColor = C.accent
        showMoreBtn.font = .systemFont(ofSize: 12, weight: .semibold)
        showMoreBtn.translatesAutoresizingMaskIntoConstraints = false
        addSubview(showMoreBtn)

        let sep = NSView()
        sep.wantsLayer = true
        sep.layer?.backgroundColor = C.dimBg.cgColor
        sep.translatesAutoresizingMaskIntoConstraints = false
        addSubview(sep)

        let openBtn = ActionButton(
            title: "Open in Terminal",
            gradientColors: [C.accent.cgColor, C.accentDark.cgColor],
            textColor: .white
        )
        openBtn.onClick = { [weak self] in guard let s = self else { return }; s.delegate?.notificationViewDidClickOpen(s) }
        addSubview(openBtn)

        let dismissBtn = ActionButton(title: "Dismiss", bg: C.dimBg, textColor: C.bodyColor)
        dismissBtn.onClick = { [weak self] in guard let s = self else { return }; s.delegate?.notificationViewDidClickDismiss(s) }
        addSubview(dismissBtn)

        sepToShowMore = sep.topAnchor.constraint(equalTo: showMoreBtn.bottomAnchor, constant: C.sectionGap)
        sepToBody = sep.topAnchor.constraint(equalTo: bodyLabel.bottomAnchor, constant: C.sectionGap)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: C.windowWidth),

            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: C.padding),
            icon.topAnchor.constraint(equalTo: topAnchor, constant: C.padding),
            icon.widthAnchor.constraint(equalToConstant: C.iconSize),
            icon.heightAnchor.constraint(equalToConstant: C.iconSize),

            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            title.topAnchor.constraint(equalTo: icon.topAnchor, constant: 2),
            title.trailingAnchor.constraint(lessThanOrEqualTo: xBtn.leadingAnchor, constant: -8),

            subtitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
            subtitle.trailingAnchor.constraint(equalTo: title.trailingAnchor),

            xBtn.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -C.padding),
            xBtn.topAnchor.constraint(equalTo: topAnchor, constant: C.padding),
            xBtn.widthAnchor.constraint(equalToConstant: C.dismissSize),
            xBtn.heightAnchor.constraint(equalToConstant: C.dismissSize),

            bodyLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: C.padding),
            bodyLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -C.padding),
            bodyLabel.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: C.sectionGap),

            showMoreBtn.leadingAnchor.constraint(equalTo: leadingAnchor, constant: C.padding),
            showMoreBtn.topAnchor.constraint(equalTo: bodyLabel.bottomAnchor, constant: 4),

            sep.leadingAnchor.constraint(equalTo: leadingAnchor, constant: C.padding),
            sep.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -C.padding),
            sep.heightAnchor.constraint(equalToConstant: 1),

            openBtn.leadingAnchor.constraint(equalTo: leadingAnchor, constant: C.padding),
            openBtn.topAnchor.constraint(equalTo: sep.bottomAnchor, constant: C.sectionGap),
            openBtn.trailingAnchor.constraint(equalTo: centerXAnchor, constant: -4),

            dismissBtn.leadingAnchor.constraint(equalTo: centerXAnchor, constant: 4),
            dismissBtn.topAnchor.constraint(equalTo: sep.bottomAnchor, constant: C.sectionGap),
            dismissBtn.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -C.padding),
            dismissBtn.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -C.padding),
        ])

        updateShowMoreVisibility()
    }

    private func updateShowMoreVisibility() {
        let truncated = isTextTruncated()
        showMoreBtn.isHidden = !truncated
        if truncated {
            sepToBody.isActive = false
            sepToShowMore.isActive = true
        } else {
            sepToShowMore.isActive = false
            sepToBody.isActive = true
        }
    }

    private func isTextTruncated() -> Bool {
        let attr = bodyLabel.attributedStringValue
        let maxWidth = C.windowWidth - C.padding * 2
        let rect = attr.boundingRect(
            with: CGSize(width: maxWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let font = NSFont.systemFont(ofSize: 13)
        let lineH = (font.ascender + abs(font.descender) + font.leading) * 1.4
        return rect.height > lineH * 3.2
    }

    @objc private func toggleShowMore() {
        isExpanded.toggle()
        bodyLabel.maximumNumberOfLines = isExpanded ? 0 : 3
        showMoreBtn.title = isExpanded ? "Show Less" : "Show More"
        bodyLabel.invalidateIntrinsicContentSize()
        layoutSubtreeIfNeeded()
        delegate?.notificationViewDidToggleExpand(self)
    }

    @objc private func dismissClicked() {
        delegate?.notificationViewDidClickDismiss(self)
    }
}

// MARK: - NotificationManager

class NotificationManager: NotificationViewDelegate {
    private var windows: [NSWindow] = []
    private var graceTimer: Timer?
    private let config = NotifyConfig.load()

    func showNotification(data: [String: String]) {
        graceTimer?.invalidate()
        graceTimer = nil

        let view = NotificationView(data: data)
        view.delegate = self

        let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.contentView = view

        view.layoutSubtreeIfNeeded()
        let height = view.fittingSize.height

        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visibleFrame = screen.visibleFrame
        let x = screen.frame.maxX - C.windowWidth - C.stackMargin

        var topEdge = visibleFrame.maxY - C.stackMargin
        for w in windows { topEdge -= w.frame.height + C.stackGap }
        let targetY = topEdge - height

        let startX = screen.frame.maxX
        window.setFrame(NSRect(x: startX, y: targetY, width: C.windowWidth, height: height), display: true)
        window.orderFront(nil)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.3
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().setFrame(
                NSRect(x: x, y: targetY, width: C.windowWidth, height: height), display: true
            )
        }

        windows.append(window)
        playSound(data["sound"])
    }

    private func playSound(_ name: String?) {
        guard config.soundEnabled else { return }
        let soundName = name ?? config.sound
        NSSound(named: NSSound.Name(soundName))?.play()
    }

    private func dismissWindow(_ window: NSWindow) {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.2
            window.animator().alphaValue = 0
        }) {
            window.orderOut(nil)
            if let idx = self.windows.firstIndex(of: window) {
                self.windows.remove(at: idx)
            }
            self.restackWindows()
            if self.windows.isEmpty { self.startGraceTimer() }
        }
    }

    private func restackWindows() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let x = screen.frame.maxX - C.windowWidth - C.stackMargin
        var topEdge = screen.visibleFrame.maxY - C.stackMargin

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.25
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            for w in self.windows {
                let y = topEdge - w.frame.height
                w.animator().setFrame(NSRect(x: x, y: y, width: C.windowWidth, height: w.frame.height), display: true)
                topEdge = y - C.stackGap
            }
        }
    }

    private func updateWindowHeight(_ window: NSWindow) {
        guard let view = window.contentView as? NotificationView,
              let screen = NSScreen.main ?? NSScreen.screens.first,
              let idx = windows.firstIndex(of: window) else { return }

        view.layoutSubtreeIfNeeded()
        let newHeight = view.fittingSize.height
        let x = screen.frame.maxX - C.windowWidth - C.stackMargin
        let newY = window.frame.maxY - newHeight

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.25
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().setFrame(
                NSRect(x: x, y: newY, width: C.windowWidth, height: newHeight), display: true
            )
            var topEdge = newY - C.stackGap
            for i in (idx + 1)..<self.windows.count {
                let w = self.windows[i]
                let y = topEdge - w.frame.height
                w.animator().setFrame(NSRect(x: x, y: y, width: C.windowWidth, height: w.frame.height), display: true)
                topEdge = y - C.stackGap
            }
        }
    }

    private func startGraceTimer() {
        graceTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: false) { _ in
            NSApp.terminate(nil)
        }
    }

    // MARK: NotificationViewDelegate

    func notificationViewDidClickOpen(_ view: NotificationView) {
        activateTerminal(data: view.data)
        if let w = view.window { dismissWindow(w) }
    }

    func notificationViewDidClickDismiss(_ view: NotificationView) {
        if let w = view.window { dismissWindow(w) }
    }

    func notificationViewDidToggleExpand(_ view: NotificationView) {
        if let w = view.window { updateWindowHeight(w) }
    }

    // MARK: Terminal Activation

    private func activateTerminal(data: [String: String]) {
        let tabPosStr = data["tabPos"] ?? ""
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

    private func switchToTab(position: Int) {
        let keyCodes: [CGKeyCode] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        guard position >= 0 && position < keyCodes.count else { return }
        let src = CGEventSource(stateID: CGEventSourceStateID(rawValue: 1)!)
        if let down = CGEvent(keyboardEventSource: src, virtualKey: keyCodes[position], keyDown: true),
           let up = CGEvent(keyboardEventSource: src, virtualKey: keyCodes[position], keyDown: false) {
            down.flags = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue)
            up.flags = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue)
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
    }
}

// MARK: - AppDelegate

class AppDelegate: NSObject, NSApplicationDelegate {
    var manager: NotificationManager?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        guard args.count >= 2 else {
            NSApp.terminate(nil)
            return
        }

        let data = parseArgs(args)

        let myPID = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: "com.agentnotify.app")
            .filter { $0.processIdentifier != myPID }

        if !others.isEmpty {
            DistributedNotificationCenter.default().post(
                name: NSNotification.Name("com.agentnotify.show"),
                object: nil,
                userInfo: data,
                deliverImmediately: true
            )
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.terminate(nil) }
        } else {
            manager = NotificationManager()
            DistributedNotificationCenter.default().addObserver(
                self,
                selector: #selector(handleNotification(_:)),
                name: NSNotification.Name("com.agentnotify.show"),
                object: nil
            )
            manager?.showNotification(data: data)
        }
    }

    @objc private func handleNotification(_ notification: Notification) {
        var data: [String: String] = [:]
        if let info = notification.userInfo {
            for (key, value) in info {
                if let k = key as? String, let v = value as? String { data[k] = v }
            }
        }
        guard !data.isEmpty else { return }
        DispatchQueue.main.async { self.manager?.showNotification(data: data) }
    }

    private func parseArgs(_ args: [String]) -> [String: String] {
        [
            "title": args.count > 1 ? args[1] : "Agent",
            "subtitle": args.count > 2 ? args[2] : "",
            "body": args.count > 3 ? args[3] : "",
            "sound": args.count > 4 ? args[4] : "Glass",
            "groupId": args.count > 5 ? args[5] : "agent-default",
            "cwd": args.count > 6 ? args[6] : "",
            "tabPos": args.count > 7 ? args[7] : ""
        ]
    }
}

// MARK: - Main

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
```

- [ ] **Step 2: Commit**

```bash
git add src/AgentNotifier.swift
git commit -m "feat: rewrite AgentNotifier for v2 custom NSWindow notifications

Replace UNUserNotificationCenter with NSWindow-based notification system.
IPC via NSDistributedNotificationCenter, Auto Layout UI, notification
stacking, slide-in/dismiss/expand animations, show more/less toggle."
```

---

### Task 2: Compile and Test

**Files:**
- Verify: `src/AgentNotifier.swift`

- [ ] **Step 1: Compile the binary**

```bash
cd ~/Desktop/Projects/agent-notify
swiftc -O -o /tmp/AgentNotifier-test src/AgentNotifier.swift \
    -framework AppKit -framework CoreGraphics
```

Expected: Compiles with no errors. Note: `-framework UserNotifications` is intentionally removed.

- [ ] **Step 2: Test basic notification**

```bash
/tmp/AgentNotifier-test "Claude Code" "my-project" "Task completed successfully. I've made all the changes you requested." "Glass" "test-1" "$HOME/Projects/test" ""
```

Expected: A dark notification card slides in from the right edge of the screen, positioned in the top-right corner below the menu bar. Shows icon, title "Claude Code", subtitle "my-project", body text, and two buttons ("Open in Terminal", "Dismiss"). Clicking Dismiss fades out the window. App terminates after 5s grace period.

- [ ] **Step 3: Test stacking (in a second terminal)**

While the first notification is still visible, run:

```bash
/tmp/AgentNotifier-test "Claude Code" "other-project" "Second notification with a different message." "Glass" "test-2" "$HOME/Projects/other" ""
```

Expected: Second notification slides in and stacks below the first with an 8px gap. Dismissing the top one causes the bottom to animate upward.

- [ ] **Step 4: Test Show More/Less**

```bash
/tmp/AgentNotifier-test "Claude Code" "project" "$(python3 -c "print('This is a very long message that should exceed three lines. ' * 10)")" "Glass" "test-3" "$HOME" ""
```

Expected: Body text truncated to 3 lines with a "Show More" link visible. Clicking "Show More" expands the body to full text, button changes to "Show Less", window animates height increase. Any notifications below animate downward to make room.

- [ ] **Step 5: Test client/server IPC**

While any notification window is visible from a previous test, run a new notification from another terminal. Expected: The new process detects the running server, posts a distributed notification, and exits. The server shows the new notification without launching a new process.

- [ ] **Step 6: Clean up test binary**

```bash
rm /tmp/AgentNotifier-test
```

---

### Task 3: Update Hook Script

**Files:**
- Modify: `hooks/claude-code/stop-notify.sh:7-12`

- [ ] **Step 1: Remove 200-char truncation**

In `hooks/claude-code/stop-notify.sh`, replace lines 7-12:

```python
LAST_MSG=$(echo "$INPUT" | python3 -c "
import sys,json
msg = json.load(sys.stdin).get('last_assistant_message','')
msg = ' '.join(msg.split())
print(msg[:200] + '...' if len(msg) > 200 else msg)
" 2>/dev/null)
```

With:

```python
LAST_MSG=$(echo "$INPUT" | python3 -c "
import sys,json
msg = json.load(sys.stdin).get('last_assistant_message','')
msg = ' '.join(msg.split())
print(msg)
" 2>/dev/null)
```

- [ ] **Step 2: Commit**

```bash
git add hooks/claude-code/stop-notify.sh
git commit -m "feat: send full assistant message to v2 notification

UI handles truncation with show more/less instead of shell-side truncation."
```

---

### Task 4: Update Build System

**Files:**
- Modify: `install.sh:1,34,46-73,130-147`
- Modify: `config/Info.plist.template:23-24`
- Modify: `.github/workflows/release.yml:20,27`

- [ ] **Step 1: Update install.sh — bump version**

Change line 4:

```bash
VERSION="1.0.0"
```

To:

```bash
VERSION="2.0.0"
```

- [ ] **Step 2: Update install.sh — remove UserNotifications framework**

Change line 34:

```bash
    swiftc -O -o "$APP_DIR/Contents/MacOS/AgentNotifier" "$SRC" \
        -framework UserNotifications -framework AppKit -framework CoreGraphics
```

To:

```bash
    swiftc -O -o "$APP_DIR/Contents/MacOS/AgentNotifier" "$SRC" \
        -framework AppKit -framework CoreGraphics
```

- [ ] **Step 3: Update install.sh — remove NSUserNotificationAlertStyle from plist**

Replace lines 46-73 (the entire `cat > Info.plist` heredoc):

```bash
cat > "$APP_DIR/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>com.agentnotify.app</string>
    <key>CFBundleName</key>
    <string>AgentNotifier</string>
    <key>CFBundleDisplayName</key>
    <string>Agent Notify</string>
    <key>CFBundleExecutable</key>
    <string>AgentNotifier</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSUserNotificationAlertStyle</key>
    <string>alert</string>
</dict>
</plist>
PLIST
```

With (removed `NSUserNotificationAlertStyle` key):

```bash
cat > "$APP_DIR/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>com.agentnotify.app</string>
    <key>CFBundleName</key>
    <string>AgentNotifier</string>
    <key>CFBundleDisplayName</key>
    <string>Agent Notify</string>
    <key>CFBundleExecutable</key>
    <string>AgentNotifier</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
PLIST
```

- [ ] **Step 4: Update install.sh — update post-install permissions text**

Replace lines 130-147:

```bash
echo "Three permissions are required:"
echo ""
echo "1. NOTIFICATIONS (automatic)"
echo "   The first notification will prompt you to allow."
echo ""
echo "2. ACCESSIBILITY (manual)"
echo "   System Settings > Privacy & Security > Accessibility"
echo "   Click +, navigate to: $APP_DIR"
echo "   Toggle ON"
echo ""
echo "3. ALERT STYLE (manual)"
echo "   System Settings > Notifications > Agent Notify"
echo "   Set alert style to 'Alerts' (not 'Banners')"
echo ""
echo "Done! Start a Claude Code session and the notification will fire when it finishes."
```

With:

```bash
echo "One optional permission for tab switching:"
echo ""
echo "ACCESSIBILITY (optional)"
echo "  System Settings > Privacy & Security > Accessibility"
echo "  Click +, navigate to: $APP_DIR"
echo "  Toggle ON"
echo ""
echo "Skip this if you don't need tab switching."
echo ""
echo "Done! Start a Claude Code session and the notification will fire when it finishes."
```

- [ ] **Step 5: Update Info.plist.template — remove NSUserNotificationAlertStyle**

In `config/Info.plist.template`, remove these two lines:

```xml
    <key>NSUserNotificationAlertStyle</key>
    <string>alert</string>
```

The file should end with:

```xml
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
```

- [ ] **Step 6: Update release.yml — remove UserNotifications framework**

In `.github/workflows/release.yml`, update both build steps.

Change the arm64 build (line 20):

```yaml
            src/AgentNotifier.swift \
            -framework UserNotifications -framework AppKit -framework CoreGraphics
```

To:

```yaml
            src/AgentNotifier.swift \
            -framework AppKit -framework CoreGraphics
```

Change the x86_64 build (line 27):

```yaml
            src/AgentNotifier.swift \
            -framework UserNotifications -framework AppKit -framework CoreGraphics
```

To:

```yaml
            src/AgentNotifier.swift \
            -framework AppKit -framework CoreGraphics
```

- [ ] **Step 7: Commit**

```bash
git add install.sh config/Info.plist.template .github/workflows/release.yml
git commit -m "build: update install/CI for v2 — remove UserNotifications, update permissions"
```

---

### Task 5: Update README

**Files:**
- Modify: `README.md`

- [ ] **Step 1: Update How It Works section**

Replace lines 49-56:

```markdown
## How It Works

1. Your AI agent finishes a task
2. The agent's **Stop hook** fires and runs `stop-notify.sh`
3. The hook extracts the last response, project path, and terminal tab position
4. It launches `AgentNotifier.app` which sends a persistent macOS notification
5. You click the notification (or the "Open in Terminal" button)
6. macOS relaunches the app, which activates your terminal and switches to the correct tab
```

With:

```markdown
## How It Works

1. Your AI agent finishes a task
2. The agent's **Stop hook** fires and runs `stop-notify.sh`
3. The hook extracts the last response, project path, and terminal tab position
4. It launches `AgentNotifier.app` which shows a custom floating notification
5. Click **"Show More"** to see the full assistant response
6. Click **"Open in Terminal"** to instantly activate your terminal and switch to the correct tab
```

- [ ] **Step 2: Update Permissions section**

Replace lines 58-83:

```markdown
## Permissions

Three macOS permissions are required. The installer will guide you.

### 1. Notifications (automatic)

The first notification automatically prompts for permission.

### 2. Accessibility (manual)

Required for tab switching via keyboard shortcuts.

1. Open **System Settings > Privacy & Security > Accessibility**
2. Click **+**
3. Navigate to `~/.agent-notify/AgentNotifier.app` and add it
4. Toggle **ON**

> **Tip:** Press `Cmd+Shift+G` in the file picker and type `~/.agent-notify/` to navigate there quickly.

### 3. Alert Style (manual)

Required for persistent notifications that don't auto-dismiss.

1. Open **System Settings > Notifications**
2. Find **Agent Notify** in the app list
3. Set alert style to **Alerts** (not Banners)
```

With:

```markdown
## Permissions

**No required permissions.** Notifications work out of the box.

### Accessibility (optional)

Only needed for tab switching — clicking "Open in Terminal" will switch to the correct Warp tab.

1. Open **System Settings > Privacy & Security > Accessibility**
2. Click **+**
3. Navigate to `~/.agent-notify/AgentNotifier.app` and add it
4. Toggle **ON**

> **Tip:** Press `Cmd+Shift+G` in the file picker and type `~/.agent-notify/` to navigate there quickly.

Without Accessibility, "Open in Terminal" still activates Warp — tab switching is silently skipped.
```

- [ ] **Step 3: Update Configuration section**

Replace lines 85-98:

```markdown
## Configuration

Optional. Create `~/.agent-notify/config.json`:

```json
{
  "terminal": "warp",
  "sound": "Glass",
  "persistent": true
}
```

Defaults are sensible — no config file needed for standard usage.
```

With:

```markdown
## Configuration

Optional. Create `~/.agent-notify/config.json`:

```json
{
  "sound": "Glass",
  "sound_enabled": true
}
```

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| `sound` | string | `"Glass"` | macOS system sound name |
| `sound_enabled` | bool | `true` | Set `false` to silence notifications |

No config file needed — defaults are sensible.
```

- [ ] **Step 4: Update Troubleshooting section**

Replace lines 99-119:

```markdown
## Troubleshooting

### Notification appears but tab doesn't switch

Check Accessibility permission. Open `~/.agent-notify/AgentNotifier.app` must be listed and toggled ON in System Settings > Privacy & Security > Accessibility.

### "trusted=false" in logs

The Accessibility permission was not granted or was invalidated. Remove and re-add the app in Accessibility settings.

### Notification disappears automatically

Set the alert style to "Alerts" (not "Banners") in System Settings > Notifications > Agent Notify.

### Tab switching worked before but stopped

If you recompiled the Swift binary (e.g., after an update), the Accessibility permission is invalidated because the code signature changes. Remove the app from Accessibility, re-add it, and toggle ON.

### Clicking too quickly doesn't switch tabs

The sending process stays alive for 2 seconds. If you click during that window, tab switching may fail. Wait 3+ seconds after the notification appears, then click.
```

With:

```markdown
## Troubleshooting

### Tab doesn't switch when clicking "Open in Terminal"

Check Accessibility permission. `~/.agent-notify/AgentNotifier.app` must be listed and toggled ON in System Settings > Privacy & Security > Accessibility.

### "trusted=false" in logs

The Accessibility permission was not granted or was invalidated. Remove and re-add the app in Accessibility settings.

### Tab switching worked before but stopped

If you recompiled the Swift binary (e.g., after an update), the Accessibility permission is invalidated because the code signature changes. Remove the app from Accessibility, re-add it, and toggle ON.

### Notification doesn't appear

Verify the app is installed: `ls ~/.agent-notify/AgentNotifier.app`. If missing, re-run the installer.
```

- [ ] **Step 5: Commit**

```bash
git add README.md
git commit -m "docs: update README for v2 — simplified permissions, new config format"
```
