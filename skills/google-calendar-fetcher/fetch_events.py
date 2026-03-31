#!/usr/bin/env python3
"""
Google Calendar Fetcher
Fetches today's events from Google Calendar API and writes to database + JSON output
"""

import os
import sys
import json
import psycopg2
from datetime import datetime, timedelta, timezone
from google.auth.transport.requests import Request
from google.oauth2.credentials import Credentials
from googleapiclient.discovery import build
from googleapiclient.errors import HttpError

# ============================================================================
# Configuration
# ============================================================================

# Required environment variables
PG_CONNECTION_STRING = os.environ.get('PG_CONNECTION_STRING')
RUN_ID = os.environ.get('RUN_ID')
GOOGLE_CALENDAR_CREDENTIALS = os.environ.get('GOOGLE_CALENDAR_CREDENTIALS')
GOOGLE_CALENDAR_TOKEN = os.environ.get('GOOGLE_CALENDAR_TOKEN')

# Output file
OUTPUT_FILE = f"/tmp/calendar_events_{RUN_ID}.json"

# Calendar settings
CALENDAR_ID = 'primary'  # Use primary calendar (change if needed)
TIMEZONE_IST = 'Asia/Kolkata'

# ============================================================================
# Validation
# ============================================================================

def validate_env():
    """Ensure all required environment variables are set"""
    missing = []
    if not PG_CONNECTION_STRING:
        missing.append('PG_CONNECTION_STRING')
    if not RUN_ID:
        missing.append('RUN_ID')
    if not GOOGLE_CALENDAR_CREDENTIALS:
        missing.append('GOOGLE_CALENDAR_CREDENTIALS')
    if not GOOGLE_CALENDAR_TOKEN:
        missing.append('GOOGLE_CALENDAR_TOKEN')
    
    if missing:
        print(f"❌ Missing required environment variables: {', '.join(missing)}", file=sys.stderr)
        sys.exit(1)

# ============================================================================
# Google Calendar API
# ============================================================================

def get_calendar_service():
    """Build Google Calendar API service with OAuth2 credentials"""
    try:
        # Parse credentials and token from environment
        creds_data = json.loads(GOOGLE_CALENDAR_CREDENTIALS)
        token_data = json.loads(GOOGLE_CALENDAR_TOKEN)
        
        # Create credentials object
        creds = Credentials(
            token=token_data.get('token'),
            refresh_token=token_data.get('refresh_token'),
            token_uri=creds_data.get('token_uri'),
            client_id=creds_data.get('client_id'),
            client_secret=creds_data.get('client_secret'),
            scopes=['https://www.googleapis.com/auth/calendar.readonly']
        )
        
        # Refresh token if expired
        if creds.expired and creds.refresh_token:
            print("🔄 Refreshing expired token...", file=sys.stderr)
            creds.refresh(Request())
            
            # Update token in environment (for next run)
            updated_token = {
                'token': creds.token,
                'refresh_token': creds.refresh_token,
                'token_uri': creds.token_uri,
                'client_id': creds.client_id,
                'client_secret': creds.client_secret,
                'scopes': creds.scopes
            }
            print(f"💾 Save updated token: export GOOGLE_CALENDAR_TOKEN='{json.dumps(updated_token)}'", file=sys.stderr)
        
        # Build service
        service = build('calendar', 'v3', credentials=creds)
        return service
        
    except Exception as e:
        print(f"❌ Failed to initialize Google Calendar service: {e}", file=sys.stderr)
        sys.exit(1)

def fetch_todays_events(service):
    """Fetch events for today from Google Calendar"""
    try:
        # Get today's date range in IST
        now_utc = datetime.now(timezone.utc)
        today_start = now_utc.replace(hour=0, minute=0, second=0, microsecond=0)
        today_end = today_start + timedelta(days=1)
        
        # Format for API
        time_min = today_start.isoformat()
        time_max = today_end.isoformat()
        
        print(f"📅 Fetching events for {today_start.date()} (UTC)", file=sys.stderr)
        
        # Call Calendar API
        events_result = service.events().list(
            calendarId=CALENDAR_ID,
            timeMin=time_min,
            timeMax=time_max,
            singleEvents=True,
            orderBy='startTime'
        ).execute()
        
        events = events_result.get('items', [])
        print(f"✓ Found {len(events)} events", file=sys.stderr)
        
        return events
        
    except HttpError as e:
        print(f"❌ Google Calendar API error: {e}", file=sys.stderr)
        sys.exit(1)

# ============================================================================
# Data Processing
# ============================================================================

def parse_event(event):
    """Parse a Google Calendar event into our schema format"""
    event_id = event.get('id')
    
    # Handle date vs dateTime (all-day vs timed events)
    start = event.get('start', {})
    end = event.get('end', {})
    
    if 'dateTime' in start:
        start_time = datetime.fromisoformat(start['dateTime'].replace('Z', '+00:00'))
        end_time = datetime.fromisoformat(end['dateTime'].replace('Z', '+00:00'))
        is_all_day = False
    else:
        # All-day event (date only)
        start_date = datetime.fromisoformat(start['date'])
        end_date = datetime.fromisoformat(end['date'])
        start_time = start_date.replace(tzinfo=timezone.utc)
        end_time = end_date.replace(tzinfo=timezone.utc)
        is_all_day = True
    
    # Extract fields
    date_key = start_time.date().isoformat()
    event_title = event.get('summary', '(No title)')
    location = event.get('location')
    attendees = event.get('attendees', [])
    attendees_count = len(attendees) if attendees else 0
    event_status = event.get('status', 'confirmed')
    
    return {
        'event_id': event_id,
        'date_key': date_key,
        'event_title': event_title,
        'start_time': start_time.isoformat(),
        'end_time': end_time.isoformat(),
        'location': location,
        'attendees_count': attendees_count,
        'event_status': event_status,
        'is_all_day': is_all_day,
        'event_data': event  # Full raw event JSON
    }

# ============================================================================
# Database Write
# ============================================================================

def write_to_database(events_data):
    """Write parsed events to PostgreSQL with upsert (ON CONFLICT)"""
    try:
        conn = psycopg2.connect(PG_CONNECTION_STRING)
        cursor = conn.cursor()
        
        insert_query = """
            INSERT INTO result_daily_events (
                run_id, event_id, date_key, event_title, start_time, end_time,
                location, attendees_count, event_status, is_all_day, event_data
            ) VALUES (
                %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s
            )
            ON CONFLICT (event_id, date_key) 
            DO UPDATE SET
                event_title = EXCLUDED.event_title,
                start_time = EXCLUDED.start_time,
                end_time = EXCLUDED.end_time,
                location = EXCLUDED.location,
                attendees_count = EXCLUDED.attendees_count,
                event_status = EXCLUDED.event_status,
                is_all_day = EXCLUDED.is_all_day,
                event_data = EXCLUDED.event_data,
                run_id = EXCLUDED.run_id,
                computed_at = NOW()
        """
        
        for event in events_data:
            cursor.execute(insert_query, (
                RUN_ID,
                event['event_id'],
                event['date_key'],
                event['event_title'],
                event['start_time'],
                event['end_time'],
                event['location'],
                event['attendees_count'],
                event['event_status'],
                event['is_all_day'],
                json.dumps(event['event_data'])
            ))
        
        conn.commit()
        print(f"✓ Wrote {len(events_data)} events to database", file=sys.stderr)
        
        cursor.close()
        conn.close()
        
    except Exception as e:
        print(f"❌ Database write error: {e}", file=sys.stderr)
        sys.exit(1)

# ============================================================================
# Main
# ============================================================================

def main():
    print("🚀 Google Calendar Fetcher", file=sys.stderr)
    
    # Validate environment
    validate_env()
    
    # Initialize Calendar API
    service = get_calendar_service()
    
    # Fetch events
    raw_events = fetch_todays_events(service)
    
    # Parse events
    parsed_events = [parse_event(event) for event in raw_events]
    
    # Write to database
    if parsed_events:
        write_to_database(parsed_events)
    else:
        print("ℹ️  No events to write", file=sys.stderr)
    
    # Write JSON output for next skill
    output_data = {
        'run_id': RUN_ID,
        'fetched_at': datetime.now(timezone.utc).isoformat(),
        'events_count': len(parsed_events),
        'events': parsed_events
    }
    
    with open(OUTPUT_FILE, 'w') as f:
        json.dump(output_data, f, indent=2)
    
    print(f"✓ Output written to {OUTPUT_FILE}", file=sys.stderr)
    print(f"✅ Fetch complete: {len(parsed_events)} events", file=sys.stderr)

if __name__ == '__main__':
    main()
