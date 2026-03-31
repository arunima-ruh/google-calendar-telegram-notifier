# 📅 Google Calendar Telegram Notifier

Daily calendar summaries delivered to Telegram at 7:00 AM IST, with full historical tracking.

## Features

- 📆 Fetches today's events from Google Calendar API
- 💬 Sends formatted summary via Telegram
- 🗄️ Stores all events and summaries in PostgreSQL for historical analysis
- ⏰ Runs automatically via cron (7:00 AM IST / 1:30 AM UTC)
- 🔄 Upsert-based writes (safe for re-runs)

## Setup

### 1. Prerequisites

- OpenClaw with Telegram channel configured
- PostgreSQL database
- Google Calendar API credentials (OAuth2)

### 2. Environment Variables

Copy `.env.example` to `.env` and fill in:

```bash
cp .env.example .env
```

Required variables:
- `GOOGLE_CALENDAR_CREDENTIALS` - Google OAuth2 client credentials (JSON)
- `GOOGLE_CALENDAR_TOKEN` - Google OAuth2 access/refresh token (JSON)
- `PG_CONNECTION_STRING` - PostgreSQL connection string
- `TELEGRAM_TARGET` - Your Telegram user ID or channel

### 3. Google Calendar API Setup

1. Go to [Google Cloud Console](https://console.cloud.google.com/)
2. Create a project and enable Google Calendar API
3. Create OAuth2 credentials (Desktop app)
4. Download credentials JSON → save as credentials to `GOOGLE_CALENDAR_CREDENTIALS`
5. Run the initial auth flow to generate token (see `scripts/auth.sh`)

### 4. Database Provisioning

Run the data-writer provisioner once:

```bash
./skills/data-writer/provision.sh
```

This creates the tables:
- `result_daily_events` - All calendar events with metadata
- `result_daily_summaries` - Daily formatted summaries sent to Telegram

### 5. Test Run

Execute manually to verify setup:

```bash
./run.sh
```

### 6. Schedule with Lobster Cron

Deploy to cron (7:00 AM IST daily):

```bash
lobster cron-add google-calendar-daily "30 1 * * *" "cd $(pwd) && ./run.sh"
```

## Architecture

**Skill Pipeline**:
```
data-writer (DB schema)
    ↓
google-calendar-fetcher (API → JSON)
    ↓
summary-formatter (JSON → text)
    ↓
telegram-delivery (message tool)
```

**Data Flow**:
1. Fetch events from Google Calendar API
2. Write events to `result_daily_events` table
3. Format events into human-readable text
4. Write summary to `result_daily_summaries` table
5. Send via Telegram using OpenClaw's `message` tool

## Files

- `run.sh` - Main orchestration script
- `skills/data-writer/` - Database provisioning
- `skills/google-calendar-fetcher/` - Google Calendar API client
- `skills/summary-formatter/` - Event formatter
- `scripts/auth.sh` - Google OAuth helper (optional)

## Historical Data

Query past summaries:

```sql
SELECT date_key, events_count, summary_text, sent_at 
FROM result_daily_summaries 
ORDER BY date_key DESC 
LIMIT 30;
```

View event patterns:

```sql
SELECT date_key, COUNT(*) as events, 
       SUM(CASE WHEN is_all_day THEN 1 ELSE 0 END) as all_day_events
FROM result_daily_events 
WHERE date_key >= CURRENT_DATE - INTERVAL '90 days'
GROUP BY date_key
ORDER BY date_key DESC;
```

## Troubleshooting

**No events appearing?**
- Check `GOOGLE_CALENDAR_TOKEN` is valid (tokens expire)
- Verify calendar ID is correct (default: 'primary')
- Run `./scripts/auth.sh` to refresh token

**Telegram not sending?**
- Verify `TELEGRAM_TARGET` is correct
- Check OpenClaw Telegram channel is configured
- Test with: `openclaw message send --target $TELEGRAM_TARGET "test"`

**Database errors?**
- Verify `PG_CONNECTION_STRING` is correct
- Ensure database user has CREATE TABLE permissions
- Re-run `./skills/data-writer/provision.sh`

## License

MIT
