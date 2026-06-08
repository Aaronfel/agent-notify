#!/bin/bash
set -e

VERSION="1.2.0"
INSTALL_DIR="$HOME/.agent-notify"
APP_DIR="$INSTALL_DIR/AgentNotifier.app"
REPO="Aaronfel/agent-notify"

echo "=== agent-notify installer v${VERSION} ==="
echo ""

# 1. Detect architecture
ARCH=$(uname -m)
echo "Architecture: $ARCH"

# 2. Create directory structure
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"
mkdir -p "$INSTALL_DIR/hooks"

# 3. Get the binary
if command -v swiftc &>/dev/null; then
    echo "Found swiftc — compiling locally..."
    SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
    SRC="$SCRIPT_DIR/src/AgentNotifier.swift"

    # If running via curl|bash, download source first
    if [ ! -f "$SRC" ]; then
        echo "Downloading source..."
        SRC=$(mktemp /tmp/AgentNotifier.XXXXXX.swift)
        curl -fsSL "https://raw.githubusercontent.com/${REPO}/main/src/AgentNotifier.swift" -o "$SRC"
    fi

    swiftc -O -o "$APP_DIR/Contents/MacOS/AgentNotifier" "$SRC" \
        -framework AppKit -framework CoreGraphics
    echo "Compiled successfully."
else
    echo "swiftc not found — downloading pre-built binary..."
    BINARY_URL="https://github.com/${REPO}/releases/latest/download/AgentNotifier-universal"
    curl -fsSL -o "$APP_DIR/Contents/MacOS/AgentNotifier" "$BINARY_URL"
    chmod +x "$APP_DIR/Contents/MacOS/AgentNotifier"
    echo "Downloaded successfully."
fi

# 4. Create Info.plist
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

# 5. Download icon (if not present locally)
SCRIPT_DIR_ICON="$(cd "$(dirname "$0")" 2>/dev/null && pwd)/icons/AppIcon.icns"
if [ -f "$SCRIPT_DIR_ICON" ]; then
    cp "$SCRIPT_DIR_ICON" "$APP_DIR/Contents/Resources/AppIcon.icns"
else
    echo "Downloading icon..."
    curl -fsSL "https://raw.githubusercontent.com/${REPO}/main/icons/AppIcon.icns" \
        -o "$APP_DIR/Contents/Resources/AppIcon.icns"
fi

# 6. Codesign
codesign -f -s - "$APP_DIR" 2>/dev/null
echo "App bundle created at $APP_DIR"

# 7. Install hook script
HOOK_SRC="$(cd "$(dirname "$0")" 2>/dev/null && pwd)/hooks/claude-code/notify.sh"
if [ -f "$HOOK_SRC" ]; then
    cp "$HOOK_SRC" "$INSTALL_DIR/hooks/notify.sh"
else
    echo "Downloading hook script..."
    curl -fsSL "https://raw.githubusercontent.com/${REPO}/main/hooks/claude-code/notify.sh" \
        -o "$INSTALL_DIR/hooks/notify.sh"
fi
chmod +x "$INSTALL_DIR/hooks/notify.sh"

# Remove old hook script if present (migration from v1.1.0)
rm -f "$INSTALL_DIR/hooks/stop-notify.sh"

# 8. Configure Claude Code hooks
CLAUDE_SETTINGS="$HOME/.claude/settings.json"
if [ -f "$CLAUDE_SETTINGS" ]; then
    HOOK_CMD="$INSTALL_DIR/hooks/notify.sh"
    if grep -qF "hooks/notify.sh" "$CLAUDE_SETTINGS" 2>/dev/null; then
        echo "Claude Code hooks already configured for v1.2.0."
    else
        echo "Configuring Claude Code hooks..."
        python3 -c "
import json, sys
with open('$CLAUDE_SETTINGS', 'r') as f:
    settings = json.load(f)
hooks = settings.setdefault('hooks', {})

# Remove old stop-notify.sh entries
for event_key in list(hooks.keys()):
    if isinstance(hooks[event_key], list):
        hooks[event_key] = [
            entry for entry in hooks[event_key]
            if not any('stop-notify' in h.get('command','') for h in entry.get('hooks',[]) if isinstance(h, dict))
        ]
        if not hooks[event_key]:
            del hooks[event_key]

# Add new notify.sh entries
hook_entry = {'hooks': [{'type': 'command', 'command': '$HOOK_CMD'}]}
hooks.setdefault('Stop', []).append(hook_entry.copy())
hooks.setdefault('PermissionRequest', []).append(hook_entry.copy())

question_entry = {'matcher': 'AskUserQuestion', 'hooks': [{'type': 'command', 'command': '$HOOK_CMD'}]}
hooks.setdefault('PreToolUse', []).append(question_entry)

with open('$CLAUDE_SETTINGS', 'w') as f:
    json.dump(settings, f, indent=2)
"
        echo "Hooks configured: Stop, PermissionRequest, PreToolUse (AskUserQuestion)"
    fi
else
    echo "Warning: $CLAUDE_SETTINGS not found. Configure hooks manually."
    echo "See README for instructions."
fi

echo ""
echo "=== Installation complete! ==="
echo ""
echo "Optional: enable tab switching (jump to the right Warp tab on click)"
echo ""
echo "  System Settings > Privacy & Security > Accessibility"
echo "  Enable your terminal (e.g. Warp) — it's the parent process that needs the grant."
echo "  The app will prompt you automatically on first use if it's missing."
echo ""
echo "Done! Start a Claude Code session and the notification will fire when it finishes."
