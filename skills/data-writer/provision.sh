#!/bin/bash
set -euo pipefail

# Database Schema Provisioner for Google Calendar Notifier
# Creates tables: result_daily_events, result_daily_summaries

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load environment
if [[ -f "$SCRIPT_DIR/../../.env" ]]; then
    set -a
    source "$SCRIPT_DIR/../../.env"
    set +a
fi

: "${PG_CONNECTION_STRING:?Missing PG_CONNECTION_STRING}"

echo "📊 Provisioning database schema..."

# Create SQL schema
cat > /tmp/schema_provision.sql <<'EOF'
-- result_daily_events: All calendar events with metadata
CREATE TABLE IF NOT EXISTS result_daily_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    run_id UUID NOT NULL,
    computed_at TIMESTAMP NOT NULL DEFAULT NOW(),
    
    -- Conflict keys
    event_id VARCHAR(255) NOT NULL,
    date_key VARCHAR(10) NOT NULL,
    
    -- Event data
    event_title VARCHAR(500) NOT NULL,
    start_time TIMESTAMP NOT NULL,
    end_time TIMESTAMP NOT NULL,
    location VARCHAR(500),
    attendees_count INTEGER,
    event_status VARCHAR(50) NOT NULL,
    is_all_day BOOLEAN NOT NULL,
    event_data JSONB,
    
    CONSTRAINT result_daily_events_unique UNIQUE (event_id, date_key)
);

CREATE INDEX IF NOT EXISTS idx_daily_events_date ON result_daily_events(date_key);
CREATE INDEX IF NOT EXISTS idx_daily_events_run ON result_daily_events(run_id);
CREATE INDEX IF NOT EXISTS idx_daily_events_computed ON result_daily_events(computed_at);

-- result_daily_summaries: Daily formatted summaries sent to Telegram
CREATE TABLE IF NOT EXISTS result_daily_summaries (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    run_id UUID NOT NULL,
    computed_at TIMESTAMP NOT NULL DEFAULT NOW(),
    
    -- Conflict key
    date_key VARCHAR(10) NOT NULL UNIQUE,
    
    -- Summary data
    events_count INTEGER NOT NULL,
    summary_text TEXT NOT NULL,
    sent_at TIMESTAMP NOT NULL,
    delivery_status VARCHAR(50) NOT NULL,
    
    CONSTRAINT result_daily_summaries_unique UNIQUE (date_key)
);

CREATE INDEX IF NOT EXISTS idx_daily_summaries_date ON result_daily_summaries(date_key);
CREATE INDEX IF NOT EXISTS idx_daily_summaries_run ON result_daily_summaries(run_id);
CREATE INDEX IF NOT EXISTS idx_daily_summaries_sent ON result_daily_summaries(sent_at);
EOF

# Execute schema creation
psql "$PG_CONNECTION_STRING" -f /tmp/schema_provision.sql

if [[ $? -eq 0 ]]; then
    echo "✅ Database schema provisioned successfully"
    rm /tmp/schema_provision.sql
else
    echo "❌ Database provisioning failed"
    cat /tmp/schema_provision.sql
    rm /tmp/schema_provision.sql
    exit 1
fi

# Verify tables exist
echo "🔍 Verifying tables..."
psql "$PG_CONNECTION_STRING" -c "\dt result_daily_*" || true

echo "✅ Data writer ready"
