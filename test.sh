#!/usr/bin/env bash
# Comprehensive test suite for Google Calendar Telegram Notifier
# Tests each component in isolation and end-to-end

set -euo pipefail

# ============================================================================
# Colors
# ============================================================================

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

log_test() {
    echo -e "${BLUE}[TEST]${NC} $*"
}

log_pass() {
    echo -e "${GREEN}[PASS]${NC} $*"
}

log_fail() {
    echo -e "${RED}[FAIL]${NC} $*"
}

log_skip() {
    echo -e "${YELLOW}[SKIP]${NC} $*"
}

# ============================================================================
# Test State
# ============================================================================

TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0
TESTS_SKIPPED=0

TEST_RUN_ID="test-$(date +%s)"

# ============================================================================
# Helper Functions
# ============================================================================

run_test() {
    local test_name="$1"
    local test_func="$2"
    
    TESTS_RUN=$((TESTS_RUN + 1))
    log_test "${test_name}"
    
    if $test_func; then
        TESTS_PASSED=$((TESTS_PASSED + 1))
        log_pass "${test_name}"
        return 0
    else
        TESTS_FAILED=$((TESTS_FAILED + 1))
        log_fail "${test_name}"
        return 1
    fi
}

skip_test() {
    local test_name="$1"
    local reason="$2"
    
    TESTS_RUN=$((TESTS_RUN + 1))
    TESTS_SKIPPED=$((TESTS_SKIPPED + 1))
    log_skip "${test_name} (${reason})"
}

# ============================================================================
# Environment Tests
# ============================================================================

test_env_required_vars() {
    local required_vars=("PG_CONNECTION_STRING" "TELEGRAM_USER_ID")
    local missing=()
    
    for var in "${required_vars[@]}"; do
        if [[ -z "${!var:-}" ]]; then
            missing+=("$var")
        fi
    done
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        echo "Missing: ${missing[*]}" >&2
        return 1
    fi
    return 0
}

test_env_google_calendar() {
    if [[ -z "${GOOGLE_CALENDAR_CREDENTIALS:-}" ]] || [[ -z "${GOOGLE_CALENDAR_TOKEN:-}" ]]; then
        return 1
    fi
    return 0
}

test_commands_available() {
    local required_cmds=("python3" "psql" "pip3")
    local missing=()
    
    for cmd in "${required_cmds[@]}"; do
        if ! command -v "$cmd" &> /dev/null; then
            missing+=("$cmd")
        fi
    done
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        echo "Missing commands: ${missing[*]}" >&2
        return 1
    fi
    return 0
}

# ============================================================================
# Database Tests
# ============================================================================

test_db_connection() {
    psql "${PG_CONNECTION_STRING}" -c "SELECT 1;" &> /dev/null
}

test_db_tables_exist() {
    local tables=("result_daily_events" "result_daily_summaries")
    
    for table in "${tables[@]}"; do
        if ! psql "${PG_CONNECTION_STRING}" -c "SELECT 1 FROM ${table} LIMIT 0;" &> /dev/null; then
            echo "Table ${table} not found" >&2
            return 1
        fi
    done
    return 0
}

test_db_schema_idempotent() {
    # Run schema twice - should not error
    bash skills/data-writer/provision.sh &> /dev/null
    bash skills/data-writer/provision.sh &> /dev/null
}

# ============================================================================
# Python Dependencies Tests
# ============================================================================

test_python_deps() {
    python3 -c "
import google.auth
import google.oauth2.credentials
import googleapiclient.discovery
import psycopg2
" 2>&1
}

# ============================================================================
# Skill Tests
# ============================================================================

test_skill_data_writer() {
    export RUN_ID="${TEST_RUN_ID}"
    bash skills/data-writer/provision.sh &> /tmp/test-data-writer.log
}

test_skill_google_calendar_fetcher() {
    if [[ -z "${GOOGLE_CALENDAR_CREDENTIALS:-}" ]] || [[ -z "${GOOGLE_CALENDAR_TOKEN:-}" ]]; then
        return 2  # Skip code
    fi
    
    export RUN_ID="${TEST_RUN_ID}"
    python3 skills/google-calendar-fetcher/fetch_events.py &> /tmp/test-fetcher.log
    
    # Check output file exists
    if [[ ! -f "/tmp/calendar_events_${TEST_RUN_ID}.json" ]]; then
        echo "Output JSON not created" >&2
        return 1
    fi
    
    # Validate JSON structure
    python3 -c "
import json
with open('/tmp/calendar_events_${TEST_RUN_ID}.json') as f:
    data = json.load(f)
    assert 'run_id' in data
    assert 'events_count' in data
    assert 'events' in data
" 2>&1
}

test_skill_summary_formatter() {
    # Create dummy input if not exists
    if [[ ! -f "/tmp/calendar_events_${TEST_RUN_ID}.json" ]]; then
        cat > "/tmp/calendar_events_${TEST_RUN_ID}.json" <<EOF
{
  "run_id": "${TEST_RUN_ID}",
  "fetched_at": "2026-03-31T09:00:00Z",
  "events_count": 2,
  "events": [
    {
      "event_id": "test1",
      "date_key": "2026-03-31",
      "event_title": "Test Meeting",
      "start_time": "2026-03-31T10:00:00+00:00",
      "end_time": "2026-03-31T11:00:00+00:00",
      "location": "Conference Room",
      "attendees_count": 5,
      "event_status": "confirmed",
      "is_all_day": false,
      "event_data": {}
    },
    {
      "event_id": "test2",
      "date_key": "2026-03-31",
      "event_title": "All Day Event",
      "start_time": "2026-03-31T00:00:00+00:00",
      "end_time": "2026-04-01T00:00:00+00:00",
      "location": null,
      "attendees_count": 0,
      "event_status": "confirmed",
      "is_all_day": true,
      "event_data": {}
    }
  ]
}
EOF
    fi
    
    export RUN_ID="${TEST_RUN_ID}"
    python3 skills/summary-formatter/format_summary.py &> /tmp/test-formatter.log
    
    # Check output file exists
    if [[ ! -f "/tmp/formatted_summary_${TEST_RUN_ID}.txt" ]]; then
        echo "Output text not created" >&2
        return 1
    fi
    
    # Check content is not empty
    local content
    content=$(cat "/tmp/formatted_summary_${TEST_RUN_ID}.txt")
    if [[ -z "$content" ]]; then
        echo "Output text is empty" >&2
        return 1
    fi
    
    # Check for expected strings
    if ! echo "$content" | grep -q "Today's Calendar"; then
        echo "Missing expected header" >&2
        return 1
    fi
    
    return 0
}

test_skill_telegram_delivery_dry_run() {
    # Create dummy input if not exists
    if [[ ! -f "/tmp/formatted_summary_${TEST_RUN_ID}.txt" ]]; then
        echo "📅 Test message" > "/tmp/formatted_summary_${TEST_RUN_ID}.txt"
    fi
    
    export RUN_ID="${TEST_RUN_ID}"
    export DRY_RUN="true"
    bash skills/telegram-delivery/send_message.sh &> /tmp/test-delivery.log
}

# ============================================================================
# Integration Tests
# ============================================================================

test_end_to_end_dry_run() {
    export RUN_ID="e2e-test-$(date +%s)"
    export DRY_RUN="true"
    
    # Run full pipeline (if Google Calendar is configured)
    if [[ -n "${GOOGLE_CALENDAR_CREDENTIALS:-}" ]] && [[ -n "${GOOGLE_CALENDAR_TOKEN:-}" ]]; then
        bash skills/data-writer/provision.sh &> /tmp/test-e2e-1.log || return 1
        python3 skills/google-calendar-fetcher/fetch_events.py &> /tmp/test-e2e-2.log || return 1
        python3 skills/summary-formatter/format_summary.py &> /tmp/test-e2e-3.log || return 1
        bash skills/telegram-delivery/send_message.sh &> /tmp/test-e2e-4.log || return 1
    else
        # Run with mock data
        bash skills/data-writer/provision.sh &> /tmp/test-e2e-1.log || return 1
        
        # Create mock events
        cat > "/tmp/calendar_events_${RUN_ID}.json" <<EOF
{
  "run_id": "${RUN_ID}",
  "fetched_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "events_count": 1,
  "events": [
    {
      "event_id": "mock-event",
      "date_key": "$(date -u +%Y-%m-%d)",
      "event_title": "Mock Meeting",
      "start_time": "$(date -u +%Y-%m-%dT10:00:00+00:00)",
      "end_time": "$(date -u +%Y-%m-%dT11:00:00+00:00)",
      "location": null,
      "attendees_count": 2,
      "event_status": "confirmed",
      "is_all_day": false,
      "event_data": {}
    }
  ]
}
EOF
        
        python3 skills/summary-formatter/format_summary.py &> /tmp/test-e2e-3.log || return 1
        bash skills/telegram-delivery/send_message.sh &> /tmp/test-e2e-4.log || return 1
    fi
    
    return 0
}

# ============================================================================
# Data Validation Tests
# ============================================================================

test_db_data_integrity() {
    # Check if test data was written
    local count
    count=$(psql "${PG_CONNECTION_STRING}" -t -c "
        SELECT COUNT(*) FROM result_daily_events 
        WHERE run_id::text LIKE 'test-%' OR run_id::text LIKE 'e2e-test-%';
    " | tr -d ' ')
    
    if [[ "$count" -lt 1 ]]; then
        echo "No test data found in database" >&2
        return 1
    fi
    
    return 0
}

test_db_upsert_behavior() {
    # Insert test event twice - should not duplicate
    local test_event_id="upsert-test-$(date +%s)"
    local test_date_key="2026-03-31"
    
    psql "${PG_CONNECTION_STRING}" -c "
        INSERT INTO result_daily_events (
            run_id, event_id, date_key, event_title, start_time, end_time,
            location, attendees_count, event_status, is_all_day, event_data
        ) VALUES (
            '${TEST_RUN_ID}', '${test_event_id}', '${test_date_key}',
            'Test Event', '2026-03-31 10:00:00', '2026-03-31 11:00:00',
            NULL, 0, 'confirmed', false, '{}'::jsonb
        )
        ON CONFLICT (event_id, date_key) DO NOTHING;
    " &> /dev/null
    
    psql "${PG_CONNECTION_STRING}" -c "
        INSERT INTO result_daily_events (
            run_id, event_id, date_key, event_title, start_time, end_time,
            location, attendees_count, event_status, is_all_day, event_data
        ) VALUES (
            '${TEST_RUN_ID}', '${test_event_id}', '${test_date_key}',
            'Test Event Updated', '2026-03-31 10:00:00', '2026-03-31 11:00:00',
            NULL, 0, 'confirmed', false, '{}'::jsonb
        )
        ON CONFLICT (event_id, date_key) DO UPDATE SET
            event_title = EXCLUDED.event_title;
    " &> /dev/null
    
    # Should be exactly 1 row
    local count
    count=$(psql "${PG_CONNECTION_STRING}" -t -c "
        SELECT COUNT(*) FROM result_daily_events 
        WHERE event_id = '${test_event_id}' AND date_key = '${test_date_key}';
    " | tr -d ' ')
    
    if [[ "$count" -ne 1 ]]; then
        echo "Upsert created duplicates (count: ${count})" >&2
        return 1
    fi
    
    return 0
}

# ============================================================================
# Cleanup Tests
# ============================================================================

cleanup_test_data() {
    log_test "Cleaning up test data..."
    
    # Remove temp files
    rm -f /tmp/calendar_events_test-*.json
    rm -f /tmp/calendar_events_e2e-test-*.json
    rm -f /tmp/formatted_summary_test-*.txt
    rm -f /tmp/formatted_summary_e2e-test-*.txt
    rm -f /tmp/test-*.log
    
    # Remove test database records (optional - comment out to inspect)
    # psql "${PG_CONNECTION_STRING}" -c "
    #     DELETE FROM result_daily_events 
    #     WHERE run_id::text LIKE 'test-%' OR run_id::text LIKE 'e2e-test-%';
    # " &> /dev/null
    
    # psql "${PG_CONNECTION_STRING}" -c "
    #     DELETE FROM result_daily_summaries 
    #     WHERE run_id::text LIKE 'test-%' OR run_id::text LIKE 'e2e-test-%';
    # " &> /dev/null
    
    log_pass "Cleanup complete"
}

# ============================================================================
# Main Test Runner
# ============================================================================

main() {
    echo ""
    echo "📅 Google Calendar Telegram Notifier - Test Suite"
    echo "================================================================"
    echo ""
    
    # Environment tests
    run_test "Environment: Required variables set" test_env_required_vars
    
    if test_env_google_calendar; then
        log_pass "Environment: Google Calendar configured"
    else
        log_skip "Google Calendar tests" "GOOGLE_CALENDAR_* vars not set"
    fi
    
    run_test "Environment: Required commands available" test_commands_available
    echo ""
    
    # Database tests
    run_test "Database: Connection successful" test_db_connection
    
    # Only run schema tests if connection works
    if test_db_connection; then
        run_test "Database: Schema provisioning" test_db_schema_idempotent
        run_test "Database: Tables exist" test_db_tables_exist
        run_test "Database: Upsert behavior" test_db_upsert_behavior
    fi
    echo ""
    
    # Python dependency tests
    run_test "Python: Dependencies installed" test_python_deps
    echo ""
    
    # Skill tests
    run_test "Skill: Data Writer" test_skill_data_writer
    
    if test_env_google_calendar; then
        run_test "Skill: Google Calendar Fetcher" test_skill_google_calendar_fetcher || {
            skip_test "Skill: Google Calendar Fetcher" "Auth failed or no events"
        }
    else
        skip_test "Skill: Google Calendar Fetcher" "GOOGLE_CALENDAR_* not set"
    fi
    
    run_test "Skill: Summary Formatter" test_skill_summary_formatter
    run_test "Skill: Telegram Delivery (dry run)" test_skill_telegram_delivery_dry_run
    echo ""
    
    # Integration tests
    run_test "Integration: End-to-end dry run" test_end_to_end_dry_run
    
    if test_db_connection; then
        run_test "Integration: Database data integrity" test_db_data_integrity
    fi
    echo ""
    
    # Cleanup
    cleanup_test_data
    echo ""
    
    # Summary
    echo "================================================================"
    echo "Test Results:"
    echo "  Total:   ${TESTS_RUN}"
    echo "  Passed:  ${TESTS_PASSED} ✓"
    echo "  Failed:  ${TESTS_FAILED} ✗"
    echo "  Skipped: ${TESTS_SKIPPED} ○"
    echo "================================================================"
    echo ""
    
    if [[ ${TESTS_FAILED} -gt 0 ]]; then
        echo "❌ Some tests failed. Check logs in /tmp/test-*.log"
        exit 1
    else
        echo "✅ All tests passed!"
        exit 0
    fi
}

# ============================================================================
# Execute
# ============================================================================

main "$@"
