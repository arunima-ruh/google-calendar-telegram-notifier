#!/bin/bash
set -euo pipefail

# Google Calendar Event Fetcher
# Fetches today's events and writes to both JSON file and PostgreSQL

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load environment
if [[ -f "$SCRIPT_DIR/../../.env" ]]; then
    set -a
    source "$SCRIPT_DIR/../../.env"
    set +a
fi

: "${GOOGLE_CALENDAR_CREDENTIALS:?Missing GOOGLE_CALENDAR_CREDENTIALS}"
: "${GOOGLE_CALENDAR_TOKEN:?Missing GOOGLE_CALENDAR_TOKEN}"
: "${PG_CONNECTION_STRING:?Missing PG_CONNECTION_STRING}"
: "${RUN_ID:?Missing RUN_ID}"
: "${DATE_KEY:?Missing DATE_KEY}"

CALENDAR_ID="${GOOGLE_CALENDAR_ID:-primary}"

# Parse credentials and token
CLIENT_ID=$(echo "$GOOGLE_CALENDAR_CREDENTIALS" | jq -r '.installed.client_id // .web.client_id')
CLIENT_SECRET=$(echo "$GOOGLE_CALENDAR_CREDENTIALS" | jq -r '.installed.client_secret // .web.client_secret')
ACCESS_TOKEN=$(echo "$GOOGLE_CALENDAR_TOKEN" | jq -r '.access_token')
REFRESH_TOKEN=$(echo "$GOOGLE_CALENDAR_TOKEN" | jq -r '.refresh_token')
TOKEN_EXPIRY=$(echo "$GOOGLE_CALENDAR_TOKEN" | jq -r '.expiry_date // 0')

# Check if token is expired and refresh if needed
CURRENT_TIME=$(date +%s)000  # milliseconds
if [[ "$TOKEN_EXPIRY" -lt "$CURRENT_TIME" ]] && [[ -n "$REFRESH_TOKEN" ]] && [[ "$REFRESH_TOKEN" != "null" ]]; then
    echo "🔄 Refreshing expired access token..." >&2
    
    REFRESH_RESPONSE=$(curl -s -X POST https://oauth2.googleapis.com/token \
        -d "client_id=$CLIENT_ID" \
        -d "client_secret=$CLIENT_SECRET" \
        -d "refresh_token=$REFRESH_TOKEN" \
        -d "grant_type=refresh_token")
    
    NEW_ACCESS_TOKEN=$(echo "$REFRESH_RESPONSE" | jq -r '.access_token')
    
    if [[ -n "$NEW_ACCESS_TOKEN" ]] && [[ "$NEW_ACCESS_TOKEN" != "null" ]]; then
        ACCESS_TOKEN="$NEW_ACCESS_TOKEN"
        echo "✅ Token refreshed" >&2
    else
        echo "❌ Token refresh failed: $REFRESH_RESPONSE" >&2
        exit 1
    fi
fi

# Calculate today's time range (00:00 to 23:59 in ISO 8601)
TIME_MIN=$(date -u -d "$DATE_KEY 00:00:00" +%Y-%m-%dT%H:%M:%SZ)
TIME_MAX=$(date -u -d "$DATE_KEY 23:59:59" +%Y-%m-%dT%H:%M:%SZ)

echo "📆 Fetching events for $DATE_KEY ($TIME_MIN to $TIME_MAX)..." >&2

# Fetch events from Google Calendar API
RESPONSE=$(curl -s -X GET \
    "https://www.googleapis.com/calendar/v3/calendars/$CALENDAR_ID/events?timeMin=$TIME_MIN&timeMax=$TIME_MAX&singleEvents=true&orderBy=startTime" \
    -H "Authorization: Bearer $ACCESS_TOKEN" \
    -H "Accept: application/json")

# Check for API errors
if echo "$RESPONSE" | jq -e '.error' > /dev/null 2>&1; then
    echo "❌ Google Calendar API error:" >&2
    echo "$RESPONSE" | jq '.error' >&2
    exit 1
fi

# Extract and transform events
EVENTS=$(echo "$RESPONSE" | jq '[.items[] | {
    event_id: .id,
    date_key: $date_key,
    event_title: .summary // "Untitled Event",
    start_time: (if .start.dateTime then .start.dateTime else (.start.date + "T00:00:00Z") end),
    end_time: (if .end.dateTime then .end.dateTime else (.end.date + "T23:59:59Z") end),
    location: .location // null,
    attendees_count: (.attendees // [] | length),
    event_status: .status // "confirmed",
    is_all_day: (if .start.date then true else false end),
    event_data: .
}]' --arg date_key "$DATE_KEY")

EVENT_COUNT=$(echo "$EVENTS" | jq 'length')
echo "✅ Found $EVENT_COUNT events" >&2

# Write events to database
if [[ "$EVENT_COUNT" -gt 0 ]]; then
    echo "💾 Writing $EVENT_COUNT events to database..." >&2
    
    # Generate SQL INSERT statements
    SQL_FILE="/tmp/insert_events_${RUN_ID}.sql"
    
    echo "BEGIN;" > "$SQL_FILE"
    
    echo "$EVENTS" | jq -r --arg run_id "$RUN_ID" '.[] | 
        "INSERT INTO result_daily_events (run_id, event_id, date_key, event_title, start_time, end_time, location, attendees_count, event_status, is_all_day, event_data) VALUES (" +
        "'\''\\($run_id)'\'', " +
        "'\''\\(.event_id)'\'', " +
        "'\''\\(.date_key)'\'', " +
        "'\''\\(.event_title | gsub("'\''"; "'\'''\''"))'\'', " +
        "'\''\\(.start_time)'\'', " +
        "'\''\\(.end_time)'\'', " +
        (if .location then "'\''\\(.location | gsub("'\''"; "'\'''\''"))'\''" else "NULL" end) + ", " +
        (if .attendees_count then "\\(.attendees_count)" else "NULL" end) + ", " +
        "'\''\\(.event_status)'\'', " +
        (if .is_all_day then "TRUE" else "FALSE" end) + ", " +
        "'\''\\(.event_data | @json | gsub("'\''"; "'\'''\''"))'\''" +
        ") ON CONFLICT (event_id, date_key) DO UPDATE SET " +
        "run_id = EXCLUDED.run_id, " +
        "computed_at = NOW(), " +
        "event_title = EXCLUDED.event_title, " +
        "start_time = EXCLUDED.start_time, " +
        "end_time = EXCLUDED.end_time, " +
        "location = EXCLUDED.location, " +
        "attendees_count = EXCLUDED.attendees_count, " +
        "event_status = EXCLUDED.event_status, " +
        "is_all_day = EXCLUDED.is_all_day, " +
        "event_data = EXCLUDED.event_data;"' >> "$SQL_FILE"
    
    echo "COMMIT;" >> "$SQL_FILE"
    
    # Execute SQL
    psql "$PG_CONNECTION_STRING" -f "$SQL_FILE" >&2
    
    if [[ $? -eq 0 ]]; then
        echo "✅ Events written to database" >&2
        rm "$SQL_FILE"
    else
        echo "❌ Database write failed" >&2
        cat "$SQL_FILE" >&2
        rm "$SQL_FILE"
        exit 1
    fi
fi

# Output events JSON to stdout (for next skill)
echo "$EVENTS"
