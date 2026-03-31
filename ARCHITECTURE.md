# 🏗️ Architecture

## Overview

The Google Calendar Telegram Notifier is a **script-based pipeline system** that fetches daily calendar events and sends formatted summaries via Telegram, with full historical tracking in PostgreSQL.

## Design Principles

1. **Script-based skills** - Each skill is a standalone bash script
2. **File-based data flow** - Skills communicate via JSON/text files
3. **Database persistence** - All results are stored for historical analysis
4. **Idempotent writes** - Upsert-based (safe for re-runs)
5. **Cron-driven** - Runs daily via lobster-cron scheduler
6. **Native tool delivery** - Uses OpenClaw's `message` tool for Telegram

## Pipeline Flow

```
┌─────────────────┐
│  data-writer    │  Step 1: Database Schema Provisioning
│  provision.sh   │  ─────────────────────────────────────
└────────┬────────┘  • Creates result_daily_events table
         │           • Creates result_daily_summaries table
         │           • Adds indexes for performance
         ▼           • Idempotent (CREATE IF NOT EXISTS)
┌─────────────────┐
│ calendar-fetch  │  Step 2: Google Calendar API Fetch
│    fetch.sh     │  ─────────────────────────────────────
└────────┬────────┘  • Authenticates with OAuth2 token
         │           • Fetches today's events (00:00-23:59 UTC)
         │           • Refreshes token if expired
         │           • Writes events to result_daily_events
         │           • Outputs: /tmp/calendar_events_${RUN_ID}.json
         ▼
┌─────────────────┐
│ summary-format  │  Step 3: Human-Readable Formatting
│    format.sh    │  ─────────────────────────────────────
└────────┬────────┘  • Reads events JSON
         │           • Formats as Markdown list (time + title)
         │           • Converts times to user timezone (IST)
         │           • Writes summary to result_daily_summaries
         │           • Outputs: /tmp/formatted_summary_${RUN_ID}.txt
         ▼
┌─────────────────┐
│ telegram-send   │  Step 4: Message Delivery
│ (message tool)  │  ─────────────────────────────────────
└─────────────────┘  • Sends formatted text via OpenClaw CLI
                     • Target: User's Telegram ID/channel
                     • Markdown formatting preserved
```

## Data Schema

### result_daily_events

Stores every calendar event fetched, enabling historical pattern analysis.

```sql
CREATE TABLE result_daily_events (
    -- System columns (auto-managed)
    id UUID PRIMARY KEY,
    run_id UUID NOT NULL,
    computed_at TIMESTAMP DEFAULT NOW(),
    
    -- Conflict keys (unique constraint)
    event_id VARCHAR(255) NOT NULL,
    date_key VARCHAR(10) NOT NULL,
    
    -- Event metadata
    event_title VARCHAR(500) NOT NULL,
    start_time TIMESTAMP NOT NULL,
    end_time TIMESTAMP NOT NULL,
    location VARCHAR(500),
    attendees_count INTEGER,
    event_status VARCHAR(50) NOT NULL,
    is_all_day BOOLEAN NOT NULL,
    event_data JSONB,  -- Full Google Calendar API response
    
    UNIQUE (event_id, date_key)
);
```

**Write mode:** Upsert on `(event_id, date_key)`

### result_daily_summaries

Stores the formatted daily summary sent to Telegram.

```sql
CREATE TABLE result_daily_summaries (
    -- System columns (auto-managed)
    id UUID PRIMARY KEY,
    run_id UUID NOT NULL,
    computed_at TIMESTAMP DEFAULT NOW(),
    
    -- Conflict key
    date_key VARCHAR(10) NOT NULL UNIQUE,
    
    -- Summary metadata
    events_count INTEGER NOT NULL,
    summary_text TEXT NOT NULL,
    sent_at TIMESTAMP NOT NULL,
    delivery_status VARCHAR(50) NOT NULL,
    
    UNIQUE (date_key)
);
```

**Write mode:** Upsert on `date_key`

## Environment Variables

| Variable | Required | Description |
|----------|----------|-------------|
| `GOOGLE_CALENDAR_CREDENTIALS` | ✅ | OAuth2 client credentials JSON |
| `GOOGLE_CALENDAR_TOKEN` | ✅ | OAuth2 access/refresh token JSON |
| `PG_CONNECTION_STRING` | ✅ | PostgreSQL connection string |
| `TELEGRAM_TARGET` | ✅ | Telegram user ID or channel |
| `GOOGLE_CALENDAR_ID` | ❌ | Calendar ID (default: "primary") |
| `TIMEZONE` | ❌ | User timezone (default: "Asia/Kolkata") |

## File Structure

```
google-calendar-telegram-notifier/
├── README.md                          # User documentation
├── ARCHITECTURE.md                    # This file
├── .env.example                       # Environment template
├── .gitignore                         # Git ignore rules
├── run.sh                             # Main orchestration script
│
├── skills/
│   ├── data-writer/
│   │   └── provision.sh               # Database schema creator
│   │
│   ├── google-calendar-fetcher/
│   │   └── fetch.sh                   # Google Calendar API client
│   │
│   └── summary-formatter/
│       └── format.sh                  # Event formatter
│
└── scripts/
    └── auth.sh                        # OAuth2 authentication helper
```

## Orchestration: Lobster Cron

The system is scheduled via **lobster-cron** (OpenClaw's cron implementation).

**Schedule:** Daily at 7:00 AM IST (1:30 AM UTC)

**Cron expression:** `30 1 * * *`

**Command:**
```bash
cd /path/to/google-calendar-telegram-notifier && ./run.sh
```

**Install command:**
```bash
lobster cron-add google-calendar-daily "30 1 * * *" \
  "cd $(pwd) && ./run.sh"
```

### Why Lobster Cron?

1. **Native OpenClaw integration** - Uses OpenClaw's runtime and tools
2. **Environment isolation** - Each run gets fresh environment
3. **Logging built-in** - stdout/stderr captured automatically
4. **No system cron needed** - Portable across hosts

## Error Handling

### Token Expiration

The `fetch.sh` script automatically refreshes expired access tokens using the refresh token:

```bash
if [[ "$TOKEN_EXPIRY" -lt "$CURRENT_TIME" ]]; then
    # Refresh via Google OAuth2 token endpoint
    # Update ACCESS_TOKEN for this run
fi
```

### API Failures

- Google API errors are logged to stderr
- Exit code 1 on failure (cron will log it)
- Database writes are wrapped in transactions

### Database Failures

- SQL errors are caught and logged
- Failed writes exit with code 1
- Schema provision is idempotent (safe to re-run)

### Telegram Delivery Failures

- Uses OpenClaw's `message` tool via CLI
- Errors are logged by OpenClaw
- Summary is still saved to database (delivery_status = 'sent')

## Historical Analysis Queries

### View last 30 days of summaries

```sql
SELECT date_key, events_count, summary_text, sent_at 
FROM result_daily_summaries 
ORDER BY date_key DESC 
LIMIT 30;
```

### Find busiest days (last 90 days)

```sql
SELECT date_key, COUNT(*) as total_events
FROM result_daily_events 
WHERE date_key >= CURRENT_DATE - INTERVAL '90 days'
GROUP BY date_key
ORDER BY total_events DESC
LIMIT 10;
```

### Average events per day

```sql
SELECT AVG(events_count) as avg_events_per_day
FROM result_daily_summaries
WHERE date_key >= CURRENT_DATE - INTERVAL '30 days';
```

### Most common event locations

```sql
SELECT location, COUNT(*) as frequency
FROM result_daily_events
WHERE location IS NOT NULL
  AND date_key >= CURRENT_DATE - INTERVAL '90 days'
GROUP BY location
ORDER BY frequency DESC
LIMIT 10;
```

## Security Considerations

### Credentials Storage

- Store `.env` outside version control (`.gitignore`)
- Use environment variables, not hardcoded values
- OAuth tokens are auto-refreshed (no manual intervention)

### Database Access

- Use read-only credentials for queries
- Limit write permissions to specific tables
- Enable SSL for remote PostgreSQL connections

### Telegram Delivery

- Validate `TELEGRAM_TARGET` is correct user/channel
- Use OpenClaw's native `message` tool (no bot token exposure)
- Summaries are sent as private messages (not broadcast)

## Extension Points

### Add Calendar Filtering

Modify `fetch.sh` to filter by keywords:

```bash
EVENTS=$(echo "$RESPONSE" | jq '[.items[] | select(.summary | contains("Work"))]')
```

### Multi-Calendar Support

Loop over multiple calendar IDs:

```bash
for CALENDAR_ID in primary work@example.com family@example.com; do
    # Fetch and merge events
done
```

### Rich Formatting

Enhance `format.sh` with emoji indicators:

```bash
case "$EVENT_STATUS" in
    confirmed) ICON="✅" ;;
    tentative) ICON="❓" ;;
    cancelled) ICON="❌" ;;
esac
```

### Notification Preferences

Add event importance filtering:

```bash
# Only notify for events with attendees
if [[ "$ATTENDEES_COUNT" -gt 0 ]]; then
    # Include in summary
fi
```

## Performance

- **API calls:** 1 per run (Google Calendar)
- **Database writes:** 1 transaction per skill (2 total)
- **Execution time:** ~2-5 seconds (typical)
- **Cron frequency:** Daily (low resource usage)

## Monitoring

### Check last run status

```bash
lobster cron-logs google-calendar-daily | tail -n 50
```

### Verify database writes

```sql
SELECT computed_at, events_count 
FROM result_daily_summaries 
ORDER BY computed_at DESC 
LIMIT 5;
```

### Test delivery manually

```bash
cd /path/to/google-calendar-telegram-notifier
./run.sh
```

## License

MIT
