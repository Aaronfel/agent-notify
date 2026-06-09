#!/bin/bash
INPUT=$(cat)

# Detect event type from hook payload
EVENT=$(echo "$INPUT" | python3 -c "import sys,json; print(json.load(sys.stdin).get('hook_event_name',''))" 2>/dev/null)
TOOL=$(echo "$INPUT" | python3 -c "import sys,json; print(json.load(sys.stdin).get('tool_name',''))" 2>/dev/null)

# Determine notification type
if [ "$EVENT" = "Stop" ]; then
    TYPE="stop"
elif [ "$EVENT" = "PermissionRequest" ]; then
    TYPE="permission"
elif [ "$EVENT" = "PreToolUse" ] && [ "$TOOL" = "AskUserQuestion" ]; then
    TYPE="question"
else
    exit 0
fi

# Frontmost app suppression — skip if Warp is focused AND this is the active tab
FRONTMOST=$(osascript -e 'tell application "System Events" to get bundle identifier of first application process whose frontmost is true' 2>/dev/null)
if [ "$FRONTMOST" = "dev.warp.Warp-Stable" ]; then
    SESSION_UUID="${WARP_TERMINAL_SESSION_UUID:-}"
    DB_CHECK="$HOME/Library/Group Containers/2BBY89MBSN.dev.warp/Library/Application Support/dev.warp.Warp-Stable/warp.sqlite"
    if [ -f "$DB_CHECK" ] && [ -n "$SESSION_UUID" ]; then
        UUID_UPPER=$(echo "$SESSION_UUID" | tr '[:lower:]' '[:upper:]')
        ACTIVE_IDX=$(sqlite3 "$DB_CHECK" "SELECT active_tab_index FROM windows ORDER BY id LIMIT 1;" 2>/dev/null)
        TAB_IDX=$(sqlite3 "$DB_CHECK" "
            SELECT pos FROM (
                SELECT ROW_NUMBER() OVER (ORDER BY t.id) - 1 AS pos, hex(tp.uuid) AS uuid_hex
                FROM tabs t
                JOIN terminal_panes tp ON tp.id = t.id
                WHERE t.window_id = (SELECT id FROM windows ORDER BY id LIMIT 1)
            ) WHERE uuid_hex = '$UUID_UPPER' LIMIT 1;
        " 2>/dev/null)
        [ -n "$TAB_IDX" ] && [ "$TAB_IDX" = "$ACTIVE_IDX" ] && exit 0
    fi
fi

# Extract common fields
CWD=$(echo "$INPUT" | python3 -c "import sys,json; print(json.load(sys.stdin).get('cwd',''))" 2>/dev/null)
FOLDER=$(basename "$CWD")
SID=$(echo "$INPUT" | python3 -c "import sys,json; print(json.load(sys.stdin).get('session_id','agent'))" 2>/dev/null)

# Extract type-specific body content
case "$TYPE" in
    stop)
        BODY=$(echo "$INPUT" | python3 -c "
import sys,json
msg = json.load(sys.stdin).get('last_assistant_message','')
msg = ' '.join(msg.split())
print(msg)
" 2>/dev/null)
        SHORT_CWD=$(echo "$CWD" | sed "s|^$HOME|~|")
        BODY="${BODY:-Done}
${SHORT_CWD}"
        SUBTITLE="${FOLDER:-Claude}"
        GROUP="${SID:-agent}-stop"
        ;;
    permission)
        BODY=$(echo "$INPUT" | python3 -c "
import sys,json
d = json.load(sys.stdin)
tool = d.get('tool_name','Unknown tool')
tool_input = d.get('tool_input','')
if isinstance(tool_input, dict):
    preview = str(list(tool_input.values())[0])[:80] if tool_input else ''
elif isinstance(tool_input, str):
    preview = tool_input[:80]
else:
    preview = str(tool_input)[:80]
print(f'{tool}: {preview}')
" 2>/dev/null)
        SUBTITLE="Permission Required"
        GROUP="${SID:-agent}-permission"
        ;;
    question)
        BODY=$(echo "$INPUT" | python3 -c "
import sys,json
d = json.load(sys.stdin)
tool_input = d.get('tool_input', {})
if isinstance(tool_input, dict):
    questions = tool_input.get('questions', [])
    if questions and isinstance(questions, list):
        q = questions[0].get('question', 'Question waiting')
    else:
        q = 'Question waiting'
else:
    q = 'Question waiting'
print(q)
" 2>/dev/null)
        SUBTITLE="Question"
        GROUP="${SID:-agent}-question"
        ;;
esac

INSTALL_DIR="$HOME/.agent-notify"
APP="$INSTALL_DIR/AgentNotifier.app/Contents/MacOS/AgentNotifier"

# Find tab position from Warp's database
DB="$HOME/Library/Group Containers/2BBY89MBSN.dev.warp/Library/Application Support/dev.warp.Warp-Stable/warp.sqlite"
TAB_POS=""
if [ -f "$DB" ]; then
    SESSION_UUID="${WARP_TERMINAL_SESSION_UUID:-}"
    if [ -n "$SESSION_UUID" ]; then
        UUID_UPPER=$(echo "$SESSION_UUID" | tr '[:lower:]' '[:upper:]')
        TAB_POS=$(sqlite3 "$DB" "
            SELECT pos FROM (
                SELECT ROW_NUMBER() OVER (ORDER BY t.id) - 1 AS pos, hex(tp.uuid) AS uuid_hex
                FROM tabs t
                JOIN terminal_panes tp ON tp.id = t.id
                WHERE t.window_id = (SELECT id FROM windows ORDER BY id LIMIT 1)
            ) WHERE uuid_hex = '$UUID_UPPER' LIMIT 1;
        " 2>/dev/null)
    fi
fi

"$APP" "Claude Code" "$SUBTITLE" "$BODY" "Glass" "$GROUP" "$CWD" "$TAB_POS" "$TYPE" &
