# 🚀 Quickstart Guide

Get your Google Calendar → Telegram notifier running in 5 minutes.

## Prerequisites

- OpenClaw installed with Telegram channel configured
- PostgreSQL database (local or remote)
- Google account with Calendar access

## Step 1: Clone/Download

```bash
cd /home/node/.openclaw/workspace-builder/google-calendar-telegram-notifier
```

## Step 2: Google Calendar API Setup

### 2a. Create OAuth Credentials

1. Go to [Google Cloud Console](https://console.cloud.google.com/)
2. Create a new project (or select existing)
3. Enable **Google Calendar API**:
   - Navigate to "APIs & Services" → "Library"
   - Search for "Google Calendar API"
   - Click "Enable"
4. Create **OAuth 2.0 Client ID**:
   - Navigate to "APIs & Services" → "Credentials"
   - Click "Create Credentials" → "OAuth client ID"
   - Application type: **Desktop app**
   - Name: `openclaw-calendar-notifier`
   - Click "Create"
5. Download the credentials JSON

### 2b. Set Credentials Environment Variable

```bash
export GOOGLE_CALENDAR_CREDENTIALS='<paste your credentials JSON here>'
```

Or add to `.env` file:

```bash
cp .env.example .env
# Edit .env and paste credentials JSON
```

### 2c. Generate OAuth Token

Run the authentication helper:

```bash
./scripts/auth.sh
```

This will:
1. Print an authorization URL
2. Ask you to open it in your browser
3. Prompt you to paste the authorization code
4. Generate `GOOGLE_CALENDAR_TOKEN` JSON

Copy the token output to your `.env` file.

## Step 3: Configure Environment

Edit `.env` and fill in all required values:

```bash
# Google Calendar (from steps above)
GOOGLE_CALENDAR_CREDENTIALS='{"installed":{...}}'
GOOGLE_CALENDAR_TOKEN='{"access_token":"...","refresh_token":"..."}'

# PostgreSQL connection
PG_CONNECTION_STRING="postgresql://user:password@localhost:5432/openclaw"

# Telegram target (your user ID)
# Find it by messaging @userinfobot on Telegram
TELEGRAM_TARGET="123456789"
```

## Step 4: Provision Database

Create the required tables:

```bash
./skills/data-writer/provision.sh
```

Expected output:
```
📊 Provisioning database schema...
✅ Database schema provisioned successfully
🔍 Verifying tables...
 result_daily_events
 result_daily_summaries
✅ Data writer ready
```

## Step 5: Test Run

Execute the pipeline manually:

```bash
./run.sh
```

Expected output:
```
🚀 Starting calendar notifier run: <uuid>
📅 Date: 2026-03-31
📊 [1/4] Provisioning database...
✅ Data writer ready
📆 [2/4] Fetching calendar events...
✅ Found 3 events
✍️  [3/4] Formatting summary...
✅ Summary created (12 lines)
💬 [4/4] Sending to Telegram...
✅ Sent to Telegram!
🎉 Completed run: <uuid>
```

Check your Telegram — you should receive a message with today's calendar!

## Step 6: Schedule with Cron

Add to lobster-cron (7:00 AM IST daily):

```bash
cd /home/node/.openclaw/workspace-builder/google-calendar-telegram-notifier
lobster cron-add google-calendar-daily "30 1 * * *" "cd $(pwd) && ./run.sh"
```

Verify cron entry:

```bash
lobster cron-list
```

## Step 7: Verify Historical Data

Check database:

```bash
psql "$PG_CONNECTION_STRING" -c "SELECT date_key, events_count FROM result_daily_summaries ORDER BY date_key DESC LIMIT 5;"
```

You should see today's entry with event count.

## Troubleshooting

### ❌ "Token expired" error

Run the auth script again to refresh:

```bash
./scripts/auth.sh
```

### ❌ "No events file generated"

Check Google Calendar credentials:

```bash
echo "$GOOGLE_CALENDAR_CREDENTIALS" | jq '.'
```

Verify the calendar has events for today.

### ❌ "Database write failed"

Check PostgreSQL connection:

```bash
psql "$PG_CONNECTION_STRING" -c "SELECT 1;"
```

Ensure user has CREATE TABLE permissions.

### ❌ "Telegram delivery failed"

Verify OpenClaw Telegram channel is configured:

```bash
openclaw message send --target "$TELEGRAM_TARGET" "Test message"
```

Check `TELEGRAM_TARGET` is your correct user ID (not username).

## Next Steps

- **Customize timezone:** Edit `.env` and set `TIMEZONE=America/New_York`
- **Filter calendars:** Modify `fetch.sh` to specify calendar ID
- **Adjust schedule:** Change cron expression (e.g., `0 6 * * *` for 6 AM UTC)
- **Add formatting:** Enhance `format.sh` with emoji or rich text
- **Query history:** See `ARCHITECTURE.md` for SQL query examples

## Support

- Check logs: `lobster cron-logs google-calendar-daily`
- Read full docs: `README.md` and `ARCHITECTURE.md`
- Test manually: `./run.sh` to debug issues

---

🎉 You're all set! Your calendar summaries will arrive every morning at 7 AM IST.
