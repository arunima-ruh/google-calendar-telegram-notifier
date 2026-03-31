#!/bin/bash
set -euo pipefail

# Calendar Event Summary Formatter
# Formats JSON events into human-readable text for Telegram

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load environment
if [[ -f "$SCRIPT_DIR/../../.env" ]]; then
    set -a
    source "$SCRIPT_DIR/../../.env"
    set +a
fi

: "${PG_CONNECTION_STRING:?Missing PG_CONNECTION_STRING}"
: "${RUN_ID:?Missing RUN_ID}"
: "${DATE_KEY:?Missing DATE_KEY}"

# Input: events JSON file path
EVENTS_FILE="${1:?Missing events file argument}"

if [[ ! -f "$EVENTS_FILE" ]]; then
    echo "❌ Events file not found: $EVENTS_FILE" >&2
    exit 1
fi

# Parse events
EVENTS=$(cat "$EVENTS_FILE")
EVENT_COUNT=$(echo "$EVENTS" | jq 'length')

# Determine user's timezone (default to IST for this use case)
TIMEZONE="${TIMEZONE:-Asia/Kolkata}"

# Generate formatted summary
SUMMARY=""
SUMMARY+="📅 *Your Calendar for $(date -d "$DATE_KEY" '+%A, %B %d, %Y')*\n\n"

if [[ "$EVENT_COUNT" -eq 0 ]]; then
    SUMMARY+="✨ No events scheduled today — enjoy your free day!\n"
else
    SUMMARY+="You have *$EVENT_COUNT event"
    [[ "$EVENT_COUNT" -gt 1 ]] && SUMMARY+="s"
    SUMMARY+="* scheduled:\n\n"
    
    # Format each event
    while IFS= read -r event; do
        TITLE=$(echo "$event" | jq -r '.event_title')
        START=$(echo "$event" | jq -r '.start_time')
        END=$(echo "$event" | jq -r '.end_time')
        LOCATION=$(echo "$event" | jq -r '.location // ""')
        IS_ALL_DAY=$(echo "$event" | jq -r '.is_all_day')
        
        if [[ "$IS_ALL_DAY" == "true" ]]; then
            SUMMARY+="🗓 *All Day:* $TITLE\n"
        else
            # Convert to user timezone
            START_LOCAL=$(TZ="$TIMEZONE" date -d "$START" '+%I:%M %p' | sed 's/^0//')
            END_LOCAL=$(TZ="$TIMEZONE" date -d "$END" '+%I:%M %p' | sed 's/^0//')
            SUMMARY+="🕐 *$START_LOCAL - $END_LOCAL:* $TITLE\n"
        fi
        
        if [[ -n "$LOCATION" ]]; then
            SUMMARY+="   📍 $LOCATION\n"
        fi
        
        SUMMARY+="\n"
    done < <(echo "$EVENTS" | jq -c '.[]')
fi

SUMMARY+="---\n"
SUMMARY+="_Sent at $(TZ="$TIMEZONE" date '+%I:%M %p %Z')_"

# Write summary to database
echo "💾 Writing summary to database..." >&2

SUMMARY_ESCAPED=$(echo -e "$SUMMARY" | sed "s/'/''/g")
SENT_AT=$(date -u +"%Y-%m-%d %H:%M:%S")

SQL_INSERT="INSERT INTO result_daily_summaries (run_id, date_key, events_count, summary_text, sent_at, delivery_status)
VALUES ('$RUN_ID', '$DATE_KEY', $EVENT_COUNT, '$SUMMARY_ESCAPED', '$SENT_AT', 'sent')
ON CONFLICT (date_key) DO UPDATE SET
    run_id = EXCLUDED.run_id,
    computed_at = NOW(),
    events_count = EXCLUDED.events_count,
    summary_text = EXCLUDED.summary_text,
    sent_at = EXCLUDED.sent_at,
    delivery_status = EXCLUDED.delivery_status;"

echo "$SQL_INSERT" | psql "$PG_CONNECTION_STRING" >&2

if [[ $? -eq 0 ]]; then
    echo "✅ Summary written to database" >&2
else
    echo "❌ Database write failed" >&2
    exit 1
fi

# Output formatted summary to stdout (for Telegram delivery)
echo -e "$SUMMARY"
