#!/usr/bin/env python3
"""
Summary Formatter
Reads calendar events JSON and formats into a clean Telegram-friendly summary
"""

import os
import sys
import json
import psycopg2
from datetime import datetime, timezone

# ============================================================================
# Configuration
# ============================================================================

# Required environment variables
PG_CONNECTION_STRING = os.environ.get('PG_CONNECTION_STRING')
RUN_ID = os.environ.get('RUN_ID')

# Input/Output files
INPUT_FILE = f"/tmp/calendar_events_{RUN_ID}.json"
OUTPUT_FILE = f"/tmp/formatted_summary_{RUN_ID}.txt"

# ============================================================================
# Validation
# ============================================================================

def validate_env():
    """Ensure required environment variables are set"""
    missing = []
    if not PG_CONNECTION_STRING:
        missing.append('PG_CONNECTION_STRING')
    if not RUN_ID:
        missing.append('RUN_ID')
    
    if missing:
        print(f"❌ Missing required environment variables: {', '.join(missing)}", file=sys.stderr)
        sys.exit(1)
    
    if not os.path.exists(INPUT_FILE):
        print(f"❌ Input file not found: {INPUT_FILE}", file=sys.stderr)
        sys.exit(1)

# ============================================================================
# Formatting Logic
# ============================================================================

def format_time(iso_timestamp, is_all_day=False):
    """Format timestamp for display in IST"""
    if is_all_day:
        return "All day"
    
    # Parse UTC time
    dt = datetime.fromisoformat(iso_timestamp.replace('Z', '+00:00'))
    
    # Convert to IST (UTC+5:30)
    from datetime import timedelta
    dt_ist = dt + timedelta(hours=5, minutes=30)
    
    return dt_ist.strftime('%I:%M %p').lstrip('0')  # e.g., "9:30 AM"

def format_events(events_data):
    """Format events into a clean summary"""
    events = events_data.get('events', [])
    
    if not events:
        return "📅 *Today's Calendar*\n\nNo events scheduled for today. Enjoy your free day! ☀️"
    
    # Group by all-day vs timed events
    all_day_events = [e for e in events if e['is_all_day']]
    timed_events = [e for e in events if not e['is_all_day']]
    
    # Build summary
    lines = ["📅 *Today's Calendar*\n"]
    
    # All-day events first
    if all_day_events:
        lines.append("🌅 *All Day:*")
        for event in all_day_events:
            title = event['event_title']
            lines.append(f"  • {title}")
        lines.append("")
    
    # Timed events
    if timed_events:
        if all_day_events:
            lines.append("⏰ *Scheduled:*")
        
        for event in timed_events:
            start = format_time(event['start_time'])
            end = format_time(event['end_time'])
            title = event['event_title']
            
            # Add location if present
            location = event.get('location')
            location_str = f" 📍 {location}" if location else ""
            
            # Add attendees count if > 1
            attendees = event.get('attendees_count', 0)
            attendees_str = f" 👥 {attendees}" if attendees > 1 else ""
            
            lines.append(f"  • {start} - {end}: {title}{location_str}{attendees_str}")
    
    # Footer
    lines.append("")
    lines.append(f"_Total: {len(events)} event{'s' if len(events) != 1 else ''}_")
    
    return "\n".join(lines)

# ============================================================================
# Database Write
# ============================================================================

def write_summary_to_database(date_key, events_count, summary_text, delivery_status="pending"):
    """Write formatted summary to database"""
    try:
        conn = psycopg2.connect(PG_CONNECTION_STRING)
        cursor = conn.cursor()
        
        insert_query = """
            INSERT INTO result_daily_summaries (
                run_id, date_key, events_count, summary_text, sent_at, delivery_status
            ) VALUES (
                %s, %s, %s, %s, %s, %s
            )
            ON CONFLICT (date_key)
            DO UPDATE SET
                events_count = EXCLUDED.events_count,
                summary_text = EXCLUDED.summary_text,
                sent_at = EXCLUDED.sent_at,
                delivery_status = EXCLUDED.delivery_status,
                run_id = EXCLUDED.run_id,
                computed_at = NOW()
        """
        
        cursor.execute(insert_query, (
            RUN_ID,
            date_key,
            events_count,
            summary_text,
            datetime.now(timezone.utc),
            delivery_status
        ))
        
        conn.commit()
        print(f"✓ Wrote summary to database (date_key: {date_key})", file=sys.stderr)
        
        cursor.close()
        conn.close()
        
    except Exception as e:
        print(f"❌ Database write error: {e}", file=sys.stderr)
        sys.exit(1)

# ============================================================================
# Main
# ============================================================================

def main():
    print("🎨 Summary Formatter", file=sys.stderr)
    
    # Validate environment
    validate_env()
    
    # Load input JSON
    print(f"📖 Reading {INPUT_FILE}", file=sys.stderr)
    with open(INPUT_FILE, 'r') as f:
        events_data = json.load(f)
    
    events_count = events_data.get('events_count', 0)
    print(f"✓ Loaded {events_count} events", file=sys.stderr)
    
    # Format summary
    summary = format_events(events_data)
    
    # Get date key (today)
    date_key = datetime.now(timezone.utc).date().isoformat()
    
    # Write to database
    write_summary_to_database(date_key, events_count, summary)
    
    # Write text output for next skill
    with open(OUTPUT_FILE, 'w') as f:
        f.write(summary)
    
    print(f"✓ Output written to {OUTPUT_FILE}", file=sys.stderr)
    print(f"✅ Formatting complete", file=sys.stderr)
    
    # Preview (stderr, not sent to next skill)
    print("\n" + "=" * 60, file=sys.stderr)
    print("Preview:", file=sys.stderr)
    print(summary, file=sys.stderr)
    print("=" * 60, file=sys.stderr)

if __name__ == '__main__':
    main()
