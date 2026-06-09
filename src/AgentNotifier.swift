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
    static let stripHeight: CGFloat = 3

    static let bg = NSColor(red: 0.110, green: 0.110, blue: 0.118, alpha: 0.941)
    static let titleColor = NSColor(red: 0.980, green: 0.980, blue: 0.976, alpha: 1)
    static let subtitleColor = NSColor(red: 0.420, green: 0.420, blue: 0.439, alpha: 1)
    static let bodyColor = NSColor(red: 0.820, green: 0.820, blue: 0.840, alpha: 1)
    static let accent = NSColor(red: 0, green: 0.737, blue: 0.831, alpha: 1)
    static let accentDark = NSColor(red: 0, green: 0.592, blue: 0.655, alpha: 1)
    static let dimBg = NSColor(red: 0.165, green: 0.165, blue: 0.180, alpha: 1)

    static func stripColor(for type: String) -> NSColor {
        switch type {
        case "permission": return NSColor(red: 1.0, green: 0.596, blue: 0, alpha: 1)
        case "question":   return NSColor(red: 1.0, green: 0.839, blue: 0, alpha: 1)
        default:           return accent
        }
    }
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
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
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
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func setupView() {
        wantsLayer = true
        layer?.backgroundColor = C.bg.cgColor
        layer?.cornerRadius = C.cornerRadius
        layer?.masksToBounds = true
        translatesAutoresizingMaskIntoConstraints = false

        let strip = NSView()
        strip.wantsLayer = true
        strip.layer?.backgroundColor = C.stripColor(for: data["type"] ?? "stop").cgColor
        strip.translatesAutoresizingMaskIntoConstraints = false
        addSubview(strip)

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

        let xBtn = NSButton(title: "\u{2715}", target: self, action: #selector(dismissClicked))
        xBtn.isBordered = false
        xBtn.wantsLayer = true
        xBtn.layer?.cornerRadius = C.dismissSize / 2
        xBtn.layer?.backgroundColor = C.dimBg.cgColor
        xBtn.font = .systemFont(ofSize: 12, weight: .medium)
        xBtn.contentTintColor = C.subtitleColor
        xBtn.translatesAutoresizingMaskIntoConstraints = false
        addSubview(xBtn)

        bodyLabel.isSelectable = false
        bodyLabel.maximumNumberOfLines = 3
        bodyLabel.cell?.truncatesLastVisibleLine = true
        bodyLabel.preferredMaxLayoutWidth = C.windowWidth - C.padding * 2
        bodyLabel.translatesAutoresizingMaskIntoConstraints = false
        bodyLabel.attributedStringValue = NotificationView.renderMarkdown(data["body"] ?? "")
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

            strip.topAnchor.constraint(equalTo: topAnchor),
            strip.leadingAnchor.constraint(equalTo: leadingAnchor),
            strip.trailingAnchor.constraint(equalTo: trailingAnchor),
            strip.heightAnchor.constraint(equalToConstant: C.stripHeight),

            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: C.padding),
            icon.topAnchor.constraint(equalTo: strip.bottomAnchor, constant: C.padding),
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
        let font = NSFont.systemFont(ofSize: 14)
        let lineH = (font.ascender + abs(font.descender) + font.leading) * 1.4
        return rect.height > lineH * 3.2
    }

    private static func renderMarkdown(_ text: String) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let baseFont = NSFont.systemFont(ofSize: 14)
        let ps = NSMutableParagraphStyle()
        ps.lineHeightMultiple = 1.4
        let baseAttrs: [NSAttributedString.Key: Any] = [
            .font: baseFont, .foregroundColor: C.bodyColor, .paragraphStyle: ps
        ]

        var first = true
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            if trimmed.count >= 3 && !trimmed.contains(where: { $0 != "-" && $0 != " " }) { continue }

            if !first { result.append(NSAttributedString(string: "\n", attributes: baseAttrs)) }
            first = false

            var lineAttrs = baseAttrs
            var content = trimmed

            if trimmed.hasPrefix("### ") {
                content = String(trimmed.dropFirst(4))
                lineAttrs[.font] = NSFont.boldSystemFont(ofSize: 15)
                lineAttrs[.foregroundColor] = C.titleColor
            } else if trimmed.hasPrefix("## ") {
                content = String(trimmed.dropFirst(3))
                lineAttrs[.font] = NSFont.boldSystemFont(ofSize: 16)
                lineAttrs[.foregroundColor] = C.titleColor
            } else if trimmed.hasPrefix("# ") {
                content = String(trimmed.dropFirst(2))
                lineAttrs[.font] = NSFont.boldSystemFont(ofSize: 17)
                lineAttrs[.foregroundColor] = C.titleColor
            } else if trimmed.hasPrefix("- ") {
                content = "• " + String(trimmed.dropFirst(2))
            } else if trimmed.hasPrefix("> ") {
                content = String(trimmed.dropFirst(2))
                lineAttrs[.foregroundColor] = C.subtitleColor
            }

            result.append(renderInline(content, attrs: lineAttrs))
        }
        return result
    }

    private static func renderInline(_ text: String, attrs: [NSAttributedString.Key: Any]) -> NSAttributedString {
        let mutable = NSMutableAttributedString(string: text, attributes: attrs)
        let nsText = text as NSString

        if let regex = try? NSRegularExpression(pattern: "\\*\\*(.+?)\\*\\*") {
            for match in regex.matches(in: text, range: NSRange(location: 0, length: nsText.length)).reversed() {
                var boldAttrs = attrs
                boldAttrs[.font] = NSFont.boldSystemFont(ofSize: (attrs[.font] as? NSFont)?.pointSize ?? 14)
                boldAttrs[.foregroundColor] = C.titleColor
                mutable.replaceCharacters(in: match.range, with: NSAttributedString(
                    string: nsText.substring(with: match.range(at: 1)), attributes: boldAttrs))
            }
        }

        let updated = mutable.string as NSString
        if let regex = try? NSRegularExpression(pattern: "`([^`]+)`") {
            for match in regex.matches(in: mutable.string, range: NSRange(location: 0, length: updated.length)).reversed() {
                var codeAttrs = attrs
                codeAttrs[.font] = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
                codeAttrs[.foregroundColor] = C.accent
                mutable.replaceCharacters(in: match.range, with: NSAttributedString(
                    string: updated.substring(with: match.range(at: 1)), attributes: codeAttrs))
            }
        }

        return mutable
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

// MARK: - NotificationWindow

private class NotificationWindow: NSWindow {
    override var canBecomeKey: Bool { true }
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

        let window = NotificationWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.hasShadow = true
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
        playSound()
    }

    private func playSound() {
        guard config.soundEnabled else { return }
        NSSound(named: NSSound.Name(config.sound))?.play()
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
        if let tabPos = Int(tabPosStr), tabPos >= 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.switchToTab(position: tabPos) }
        }
    }

    private func switchToTab(position: Int) {
        guard position >= 0 else { return }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else { return }

        let directKeyCodes: [CGKeyCode] = [18, 19, 20, 21, 23, 22, 26, 28]
        let cmdFlags = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue)

        if position < 8 {
            sendKeystroke(keyCode: directKeyCodes[position], flags: cmdFlags)
        } else {
            // Cmd+8 to jump to tab 8, then Shift+Cmd+} forward to target
            sendKeystroke(keyCode: 28, flags: cmdFlags)
            let steps = position - 7
            let shiftCmdFlags = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | CGEventFlags.maskShift.rawValue)
            for i in 0..<steps {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(i + 1) * 0.1) {
                    self.sendKeystroke(keyCode: 30, flags: shiftCmdFlags)
                }
            }
        }
    }

    private func sendKeystroke(keyCode: CGKeyCode, flags: CGEventFlags) {
        let src = CGEventSource(stateID: .hidSystemState)
        if let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true),
           let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) {
            down.flags = flags
            up.flags = flags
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
            DistributedNotificationCenter.default().postNotificationName(
                NSNotification.Name("com.agentnotify.show"),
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
            "tabPos": args.count > 7 ? args[7] : "",
            "type": args.count > 8 ? args[8] : "stop"
        ]
    }
}

// MARK: - Main

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
