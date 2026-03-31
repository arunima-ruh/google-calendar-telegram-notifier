#!/bin/bash
set -euo pipefail

# Google Calendar → Telegram Daily Notifier
# Orchestrates: data-writer → calendar-fetcher → formatter → telegram

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Load environment
if [[ -f .env ]]; then
    set -a
    source .env
    set +a
fi

# Validate required env vars
: "${GOOGLE_CALENDAR_CREDENTIALS:?Missing GOOGLE_CALENDAR_CREDENTIALS}"
: "${GOOGLE_CALENDAR_TOKEN:?Missing GOOGLE_CALENDAR_TOKEN}"
: "${PG_CONNECTION_STRING:?Missing PG_CONNECTION_STRING}"
: "${TELEGRAM_TARGET:?Missing TELEGRAM_TARGET}"

# Generate unique run ID for this execution
export RUN_ID="${RUN_ID:-$(uuidgen || date +%s)}"
export DATE_KEY="$(date -u +%Y-%m-%d)"

echo "🚀 Starting calendar notifier run: $RUN_ID"
echo "📅 Date: $DATE_KEY"

# Step 1: Ensure database schema exists
echo "📊 [1/4] Provisioning database..."
./skills/data-writer/provision.sh

# Step 2: Fetch calendar events
echo "📆 [2/4] Fetching calendar events..."
EVENTS_FILE="/tmp/calendar_events_${RUN_ID}.json"
./skills/google-calendar-fetcher/fetch.sh > "$EVENTS_FILE"

if [[ ! -s "$EVENTS_FILE" ]]; then
    echo "❌ No events file generated"
    exit 1
fi

EVENTS_COUNT=$(jq 'length' "$EVENTS_FILE")
echo "✅ Found $EVENTS_COUNT events"

# Step 3: Format summary
echo "✍️  [3/4] Formatting summary..."
SUMMARY_FILE="/tmp/formatted_summary_${RUN_ID}.txt"
./skills/summary-formatter/format.sh "$EVENTS_FILE" > "$SUMMARY_FILE"

if [[ ! -s "$SUMMARY_FILE" ]]; then
    echo "❌ No summary generated"
    exit 1
fi

echo "✅ Summary created ($(wc -l < "$SUMMARY_FILE") lines)"

# Step 4: Send via Telegram
echo "💬 [4/4] Sending to Telegram..."
SUMMARY_TEXT=$(cat "$SUMMARY_FILE")

# Use OpenClaw message tool via CLI
openclaw message send \
    --target "$TELEGRAM_TARGET" \
    "$SUMMARY_TEXT"

echo "✅ Sent to Telegram!"

# Cleanup temp files
rm -f "$EVENTS_FILE" "$SUMMARY_FILE"

echo "🎉 Completed run: $RUN_ID"
