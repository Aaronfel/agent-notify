#!/bin/bash
set -e

VERSION="1.0.0"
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
        -framework UserNotifications -framework AppKit -framework CoreGraphics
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
    <key>NSUserNotificationAlertStyle</key>
    <string>alert</string>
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
HOOK_SRC="$(cd "$(dirname "$0")" 2>/dev/null && pwd)/hooks/claude-code/stop-notify.sh"
if [ -f "$HOOK_SRC" ]; then
    cp "$HOOK_SRC" "$INSTALL_DIR/hooks/stop-notify.sh"
else
    echo "Downloading hook script..."
    curl -fsSL "https://raw.githubusercontent.com/${REPO}/main/hooks/claude-code/stop-notify.sh" \
        -o "$INSTALL_DIR/hooks/stop-notify.sh"
fi
chmod +x "$INSTALL_DIR/hooks/stop-notify.sh"

# 8. Configure Claude Code hook
CLAUDE_SETTINGS="$HOME/.claude/settings.json"
if [ -f "$CLAUDE_SETTINGS" ]; then
    HOOK_CMD="$INSTALL_DIR/hooks/stop-notify.sh"
    if grep -q "agent-notify" "$CLAUDE_SETTINGS" 2>/dev/null; then
        echo "Claude Code hook already configured."
    else
        echo "Configuring Claude Code Stop hook..."
        python3 -c "
import json, sys
with open('$CLAUDE_SETTINGS', 'r') as f:
    settings = json.load(f)
hooks = settings.setdefault('hooks', {})
stop = hooks.setdefault('Stop', [])
stop.append({
    'hooks': [{
        'type': 'command',
        'command': '$HOOK_CMD'
    }]
})
with open('$CLAUDE_SETTINGS', 'w') as f:
    json.dump(settings, f, indent=2)
" 2>/dev/null
        echo "Hook added to $CLAUDE_SETTINGS"
    fi
else
    echo "Warning: $CLAUDE_SETTINGS not found. Configure the hook manually."
    echo "See README for instructions."
fi

echo ""
echo "=== Installation complete! ==="
echo ""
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
