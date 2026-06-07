# agent-notify v2: Custom NSWindow Notifications

## Goal

Replace macOS system notifications (UNUserNotificationCenter) with a custom NSWindow-based notification system. Eliminates notification and alert-style permissions, adds expandable message content, and provides instant click response.

## Architecture

### Single-Process Server with IPC

The app operates in two modes:

**Server mode** — a long-lived process that listens for incoming notifications via `NSDistributedNotificationCenter` and manages a stack of NSWindows. Launched automatically by the first hook invocation if not already running.

**Client mode** — a short-lived process launched by the hook script. Checks if a server is already running via `NSRunningApplication.runningApplications(withBundleIdentifier: "com.agentnotify.app")`. If yes, posts an `NSDistributedNotification` with the notification payload and exits immediately. If no server is running, it transitions into server mode — starts the run loop, begins listening for distributed notifications, and shows the first notification from its own CLI args.

**Process lifecycle:** The server stays alive as long as at least one notification window is visible. When the last window is dismissed, it waits 5 seconds (grace period for rapid-fire notifications), then terminates.

### IPC Protocol

The hook script launches the binary with the same CLI args as v1:

```
AgentNotifier <title> <subtitle> <body> <sound> <groupId> <cwd> <tabPos>
```

In client mode, the binary serializes these args into a dictionary and posts:

```swift
DistributedNotificationCenter.default().postNotificationName(
    NSNotification.Name("com.agentnotify.show"),
    object: nil,
    userInfo: [
        "title": title,
        "subtitle": subtitle,
        "body": body,
        "sound": soundName,
        "groupId": groupId,
        "cwd": cwd,
        "tabPos": tabPos
    ],
    deliverImmediately: true
)
```

The server listens for `com.agentnotify.show` and creates a new notification window for each received message.

## Notification Window

### NSWindow Configuration

```swift
window.styleMask = [.borderless]
window.backgroundColor = .clear
window.isOpaque = false
window.level = .floating
window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
window.hasShadow = false  // custom shadow via layer
window.isReleasedWhenClosed = false
```

### Visual Design

Dark rounded card matching the Pencil designs:

- **Background:** `#1C1C1EF0` (dark with slight transparency)
- **Corner radius:** 16px
- **Width:** 360px fixed
- **Height:** Fits content (collapsed ~160px, expanded grows to fit)
- **Shadow:** Outer shadow `offset(0, 8) blur(32) #00000060` + subtle `offset(0, 1) blur(4) #00000030`
- **Padding:** 16px all sides
- **Gap:** 12px between sections

### Content Layout (Auto Layout)

Built with NSView + Auto Layout (not SwiftUI) to maintain single-file simplicity and broad macOS compatibility.

**Font:** Use `NSFont.systemFont(ofSize:weight:)` (San Francisco) — the macOS system font. Matches native UI and requires no custom font installation. The Pencil designs use DM Sans for visual reference, but the implementation uses SF for native consistency.

**Header row** (horizontal, center-aligned):
- 40x40 app icon with 10px corner radius
- Vertical stack: title (14px semibold, `#FAFAF9`) + subtitle (12px medium, `#6B6B70`)
- 24x24 dismiss X button (circle, `#2A2A2E` background, `#6B6B70` text)

**Body text:**
- 13px regular, `#8E8E93`, line height 1.4
- Truncated to 3 lines by default

**Show More/Less link:**
- 12px semibold, `#00BCD4`
- Toggles between truncated (3 lines) and full message
- Window animates frame height change over 0.25s

**Separator:**
- 1px line, `#2A2A2E`

**Action buttons** (horizontal, equal width):
- "Open in Terminal" — cyan gradient (`#00BCD4` to `#0097A7`), white text, 8px corner radius
- "Dismiss" — `#2A2A2E` background, `#8E8E93` text, 8px corner radius

### Click Behavior

- **"Open in Terminal"** — calls `activateTerminal()` directly in the same process. Instant response, no relaunch. Dismisses the notification window.
- **"Dismiss"** — fades out and removes the notification window.
- **Dismiss X** — same as Dismiss button.

## Stacking & Positioning

### Initial Position

Top-right corner of the main screen (the one with the menu bar):
- 16px from the right edge
- 16px below the menu bar

### Stacking Rules

- New notifications appear below existing ones with 8px vertical gap
- Stack grows downward
- Each notification is independent

### Dismiss Animation

When a notification is dismissed:
1. The dismissed window fades out over 0.2s
2. All windows below it animate upward over 0.25s to close the gap

### Expand/Collapse Animation

When Show More is clicked:
1. The notification window animates its height change over 0.25s
2. All windows below it animate downward to make room

When Show Less is clicked:
1. The notification window animates its height change over 0.25s
2. All windows below it animate upward

### Screen Bounds

No special handling if notifications overflow past the bottom of the screen. In practice, 3-4 stacked notifications is the realistic maximum.

### Multi-Monitor

Notifications appear on `NSScreen.main` (the screen with the menu bar and currently focused app).

## Slide-In Animation

When a new notification appears:
1. Window is created off-screen to the right (x = screen right edge + window width)
2. Animates to its target position over 0.3s with ease-out timing
3. Existing windows below the insertion point (if any) animate down simultaneously

## Sound

Plays `NSSound(named: soundName)` when a notification appears. Default sound: `"Glass"`.

Configurable via `~/.agent-notify/config.json`:

```json
{
  "sound": "Glass",
  "sound_enabled": true
}
```

If `sound_enabled` is `false`, no sound plays. If the config file doesn't exist, defaults apply.

## Hook Script Changes

### What changes from v1

1. **Remove 200-char truncation.** Send the full `last_assistant_message`. The Swift app handles truncation in the UI.

```python
# v1: truncates
print(msg[:200] + '...' if len(msg) > 200 else msg)

# v2: full message
print(msg)
```

2. **Everything else stays the same.** Same Warp SQLite query, same arg ordering, same launch command.

## Install & Permissions

### Simplified permissions

v1 required 3 permissions: Notifications, Accessibility, Alert Style.

v2 requires **1 optional permission**: Accessibility (for tab switching only).

Accessibility degrades gracefully:
- If granted: clicking "Open in Terminal" activates Warp AND switches to the correct tab
- If not granted: clicking "Open in Terminal" activates Warp (brings to front), tab switching silently skips

### Install script changes

- Remove `NSUserNotificationAlertStyle` from Info.plist (no longer needed)
- Remove `import UserNotifications` from Swift source
- Update post-install message:

```
One optional permission for tab switching:

ACCESSIBILITY (optional)
  System Settings > Privacy & Security > Accessibility
  Click +, navigate to: ~/.agent-notify/AgentNotifier.app
  Toggle ON

Skip this if you don't need tab switching.
```

### Config file

Optional `~/.agent-notify/config.json`:

```json
{
  "sound": "Glass",
  "sound_enabled": true
}
```

All fields optional. Sensible defaults if file doesn't exist.

## File Changes Summary

| File | Change |
|------|--------|
| `src/AgentNotifier.swift` | Full rewrite — NSWindow, stacking manager, IPC, Auto Layout UI |
| `hooks/claude-code/stop-notify.sh` | Remove 200-char truncation |
| `install.sh` | Remove NSUserNotificationAlertStyle from plist, update permission instructions |
| `uninstall.sh` | No changes needed |
| `config/Info.plist.template` | Remove NSUserNotificationAlertStyle key |
| `README.md` | Update permissions section, add config.json docs |
| `.github/workflows/release.yml` | Remove `-framework UserNotifications` from build |

## Scope Boundaries

**In scope for v2:**
- Custom NSWindow notification system
- Single-process server with IPC
- Vertical stacking with animations
- Show More/Less expandable messages
- Slide-in animation
- Sound configuration
- Warp-only tab switching
- Graceful Accessibility degradation

**Out of scope (future versions):**
- Multi-terminal support (iTerm2, Terminal.app, Kitty)
- Multi-agent support (OpenCode, Codex)
- Notification history/log
- Do Not Disturb integration
- Custom themes/colors
- Keyboard shortcuts for dismiss
