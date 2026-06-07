<p align="center">
  <img src="icons/AppIcon.png" width="128" height="128" alt="agent-notify icon">
</p>

# agent-notify

Desktop notifications for AI coding agents on macOS. Know when Claude stops, needs permission, or asks a question — click to jump back to the right terminal tab.

## Features

- **Persistent notifications** — stay on screen until you click or dismiss (no auto-fade)
- **Last response preview** — see what your agent said without switching windows
- **Project path** — know which project just finished
- **Tab switching** — click the notification to activate your terminal and jump to the correct tab
- **"Open in Terminal" button** — explicit action button on the notification
- **Lightweight** — launches only to send a notification, then exits. Zero background resource usage.

## Notification Types

| Type | Trigger | Color | What You See |
|------|---------|-------|-------------|
| Stop | Session finished | Cyan | Last assistant message + project path |
| Permission | Tool needs approval | Orange | Tool name + input preview |
| Question | Agent asked a question | Yellow | Question text |

All types use the same sound. A colored strip at the top of the notification tells you why Claude is waiting at a glance.

### Frontmost App Suppression

Notifications are automatically suppressed when Warp is the focused application — no interruption when you're already looking at the terminal.

## Quick Install

```bash
curl -fsSL https://raw.githubusercontent.com/Aaronfel/agent-notify/main/install.sh | bash
```

Or clone and install locally:

```bash
git clone https://github.com/Aaronfel/agent-notify.git
cd agent-notify
./install.sh
```

## Supported Agents

| Agent | Status |
|-------|--------|
| Claude Code | Supported |
| OpenCode | Coming soon |
| Codex | Coming soon |

## Supported Terminals

| Terminal | Status | Tab Switching |
|----------|--------|---------------|
| Warp | Supported | Cmd+N via CGEvent |
| iTerm2 | Coming soon | — |
| Terminal.app | Coming soon | — |
| Kitty | Coming soon | — |

## How It Works

1. Claude Code triggers a hook event (stop, permission request, or question)
2. The `notify.sh` hook script reads the event payload
3. If Warp is the frontmost app, the notification is suppressed
4. Otherwise, it extracts event-specific content and launches `AgentNotifier.app`
5. A colored notification appears with context about what Claude needs
6. Click **"Open in Terminal"** to activate Warp and switch to the project tab

## Hook Configuration

The installer registers three Claude Code hooks in `~/.claude/settings.json`:

```json
{
  "hooks": {
    "Stop": [{"hooks": [{"type": "command", "command": "~/.agent-notify/hooks/notify.sh"}]}],
    "PermissionRequest": [{"hooks": [{"type": "command", "command": "~/.agent-notify/hooks/notify.sh"}]}],
    "PreToolUse": [{"matcher": "AskUserQuestion", "hooks": [{"type": "command", "command": "~/.agent-notify/hooks/notify.sh"}]}]
  }
}
```

These are configured automatically by `install.sh`.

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

## Troubleshooting

### Tab doesn't switch when clicking "Open in Terminal"

Check Accessibility permission. `~/.agent-notify/AgentNotifier.app` must be listed and toggled ON in System Settings > Privacy & Security > Accessibility.

### "trusted=false" in logs

The Accessibility permission was not granted or was invalidated. Remove and re-add the app in Accessibility settings.

### Tab switching worked before but stopped

If you recompiled the Swift binary (e.g., after an update), the Accessibility permission is invalidated because the code signature changes. Remove the app from Accessibility, re-add it, and toggle ON.

### Notification doesn't appear

Verify the app is installed: `ls ~/.agent-notify/AgentNotifier.app`. If missing, re-run the installer.

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/Aaronfel/agent-notify/main/uninstall.sh | bash
```

Or if cloned:

```bash
./uninstall.sh
```

Then manually remove AgentNotifier from System Settings > Accessibility.

## Contributing

### Adding terminal support

1. Add a new activation method in `src/AgentNotifier.swift` inside `activateTerminal()`
2. Add the terminal's bundle identifier for activation
3. Implement tab switching (AppleScript, CGEvent, or terminal-specific API)
4. Update the hook script if the terminal stores tab data differently

### Adding agent support

1. Create a new hook script in `hooks/<agent-name>/`
2. Parse the agent's hook event JSON format
3. Extract: working directory, last message, session ID
4. Launch AgentNotifier with the same CLI arguments

## License

MIT
