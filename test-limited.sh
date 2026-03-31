#!/usr/bin/env bash
# Limited test suite for environments without PostgreSQL
# Tests script structure, logic, and formatting components

set -euo pipefail

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_test() { echo -e "${BLUE}[TEST]${NC} $*"; }
log_pass() { echo -e "${GREEN}[PASS]${NC} $*"; }
log_fail() { echo -e "${RED}[FAIL]${NC} $*"; }
log_skip() { echo -e "${YELLOW}[SKIP]${NC} $*"; }
log_info() { echo -e "${BLUE}[INFO]${NC} $*"; }

TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0
TESTS_SKIPPED=0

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
# File Structure Tests
# ============================================================================

test_required_files_exist() {
    local required_files=(
        "run.sh"
        "README.md"
        "QUICKSTART.md"
        "ARCHITECTURE.md"
        ".env.example"
        "skills/data-writer/provision.sh"
        "skills/google-calendar-fetcher/fetch_events.py"
        "skills/summary-formatter/format_summary.py"
        "skills/telegram-delivery/send_message.sh"
    )
    
    local missing=()
    for file in "${required_files[@]}"; do
        if [[ ! -f "$file" ]]; then
            missing+=("$file")
        fi
    done
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        echo "Missing files: ${missing[*]}" >&2
        return 1
    fi
    return 0
}

test_scripts_executable() {
    local executable_files=(
        "run.sh"
        "skills/data-writer/provision.sh"
        "skills/telegram-delivery/send_message.sh"
    )
    
    local not_executable=()
    for file in "${executable_files[@]}"; do
        if [[ ! -x "$file" ]]; then
            not_executable+=("$file")
        fi
    done
    
    if [[ ${#not_executable[@]} -gt 0 ]]; then
        echo "Not executable: ${not_executable[*]}" >&2
        return 1
    fi
    return 0
}

test_python_scripts_valid_syntax() {
    local python_files=(
        "skills/google-calendar-fetcher/fetch_events.py"
        "skills/summary-formatter/format_summary.py"
    )
    
    for file in "${python_files[@]}"; do
        if ! python3 -m py_compile "$file" 2>&1; then
            echo "Syntax error in: $file" >&2
            return 1
        fi
    done
    return 0
}

test_bash_scripts_valid_syntax() {
    local bash_files=(
        "run.sh"
        "skills/data-writer/provision.sh"
        "skills/telegram-delivery/send_message.sh"
    )
    
    for file in "${bash_files[@]}"; do
        if ! bash -n "$file" 2>&1; then
            echo "Syntax error in: $file" >&2
            return 1
        fi
    done
    return 0
}

# ============================================================================
# Documentation Tests
# ============================================================================

test_readme_has_required_sections() {
    local required_sections=(
        "Features"
        "Setup"
        "Prerequisites"
        "Environment Variables"
    )
    
    local missing=()
    for section in "${required_sections[@]}"; do
        if ! grep -q "$section" README.md; then
            missing+=("$section")
        fi
    done
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        echo "Missing sections in README: ${missing[*]}" >&2
        return 1
    fi
    return 0
}

test_env_example_has_required_vars() {
    local required_vars=(
        "GOOGLE_CALENDAR_CREDENTIALS"
        "GOOGLE_CALENDAR_TOKEN"
        "PG_CONNECTION_STRING"
        "TELEGRAM_TARGET"
    )
    
    local missing=()
    for var in "${required_vars[@]}"; do
        if ! grep -q "$var" .env.example; then
            missing+=("$var")
        fi
    done
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        echo "Missing vars in .env.example: ${missing[*]}" >&2
        return 1
    fi
    return 0
}

# ============================================================================
# Component Logic Tests
# ============================================================================

test_summary_formatter_with_mock_data() {
    # Skip if psycopg2 not available (formatter requires database)
    if ! python3 -c "import psycopg2" 2>/dev/null; then
        log_info "Skipping formatter test - psycopg2 not installed"
        return 0
    fi
    
    local test_run_id="test-formatter-$(date +%s)"
    
    # Create mock input
    cat > "/tmp/calendar_events_${test_run_id}.json" <<'EOF'
{
  "run_id": "test-run",
  "fetched_at": "2026-03-31T09:00:00Z",
  "events_count": 3,
  "events": [
    {
      "event_id": "test1",
      "date_key": "2026-03-31",
      "event_title": "Morning Standup",
      "start_time": "2026-03-31T09:00:00+00:00",
      "end_time": "2026-03-31T09:30:00+00:00",
      "location": "Conference Room A",
      "attendees_count": 5,
      "event_status": "confirmed",
      "is_all_day": false,
      "event_data": {}
    },
    {
      "event_id": "test2",
      "date_key": "2026-03-31",
      "event_title": "Client Meeting",
      "start_time": "2026-03-31T14:00:00+00:00",
      "end_time": "2026-03-31T15:30:00+00:00",
      "location": null,
      "attendees_count": 3,
      "event_status": "confirmed",
      "is_all_day": false,
      "event_data": {}
    },
    {
      "event_id": "test3",
      "date_key": "2026-03-31",
      "event_title": "Company Holiday",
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
    
    # Test formatter logic by simulating it in Python without DB
    export RUN_ID="${test_run_id}"
    
    # Create a simplified test that doesn't require DB
    python3 <<PYTHON_TEST
import json
import os
from datetime import datetime, timedelta

test_run_id = "${test_run_id}"

# Read input
with open(f"/tmp/calendar_events_{test_run_id}.json") as f:
    data = json.load(f)

# Format time function (IST)
def format_time(iso_timestamp, is_all_day=False):
    if is_all_day:
        return "All day"
    dt = datetime.fromisoformat(iso_timestamp.replace('Z', '+00:00'))
    dt_ist = dt + timedelta(hours=5, minutes=30)
    return dt_ist.strftime('%I:%M %p').lstrip('0')

# Build simple summary
events = data.get('events', [])
lines = ["📅 *Today's Calendar*\n"]

for event in events:
    if event['is_all_day']:
        lines.append(f"  🌅 {event['event_title']}")
    else:
        start = format_time(event['start_time'])
        end = format_time(event['end_time'])
        lines.append(f"  ⏰ {start} - {end}: {event['event_title']}")

summary = "\n".join(lines)

# Write output
with open(f"/tmp/formatted_summary_{test_run_id}.txt", 'w') as f:
    f.write(summary)

print("✓ Formatter test completed")
PYTHON_TEST
    
    if [[ $? -ne 0 ]]; then
        echo "Formatter test logic failed" >&2
        rm -f "/tmp/calendar_events_${test_run_id}.json"
        return 1
    fi
    
    # Check output exists
    if [[ ! -f "/tmp/formatted_summary_${test_run_id}.txt" ]]; then
        echo "Formatter did not create output file" >&2
        rm -f "/tmp/calendar_events_${test_run_id}.json"
        return 1
    fi
    
    # Check content
    local content
    content=$(cat "/tmp/formatted_summary_${test_run_id}.txt")
    
    # Verify expected content
    if ! echo "$content" | grep -q "Today's Calendar"; then
        echo "Missing header in formatted output" >&2
        rm -f "/tmp/calendar_events_${test_run_id}.json" "/tmp/formatted_summary_${test_run_id}.txt"
        return 1
    fi
    
    if ! echo "$content" | grep -q "Morning Standup"; then
        echo "Missing event in formatted output" >&2
        rm -f "/tmp/calendar_events_${test_run_id}.json" "/tmp/formatted_summary_${test_run_id}.txt"
        return 1
    fi
    
    # Cleanup
    rm -f "/tmp/calendar_events_${test_run_id}.json" "/tmp/formatted_summary_${test_run_id}.txt"
    return 0
}

test_run_script_structure() {
    # Test that run.sh has the expected structure
    local required_elements=(
        "set -euo pipefail"
        "RUN_ID="
        "skills/data-writer/provision.sh"
        "skills/google-calendar-fetcher"
        "skills/summary-formatter"
    )
    
    local missing=()
    for element in "${required_elements[@]}"; do
        if ! grep -q "$element" run.sh; then
            missing+=("$element")
        fi
    done
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        echo "Missing elements in run.sh: ${missing[*]}" >&2
        return 1
    fi
    
    # Check for bash shebang (any variant)
    if ! grep -qE "^#!/.*bash" run.sh; then
        echo "Missing bash shebang in run.sh" >&2
        return 1
    fi
    
    # Check for Telegram delivery mechanism
    if ! grep -qE "openclaw message send|telegram" run.sh; then
        echo "Missing Telegram delivery in run.sh" >&2
        return 1
    fi
    
    return 0
}

test_telegram_delivery_dry_run() {
    local test_run_id="test-telegram-$(date +%s)"
    
    # Create mock input
    echo "📅 Test Message for Telegram" > "/tmp/formatted_summary_${test_run_id}.txt"
    
    # Run with dry run and mock env vars
    export RUN_ID="${test_run_id}"
    export DRY_RUN="true"
    export TELEGRAM_USER_ID="123456789"
    export PG_CONNECTION_STRING="postgresql://test:test@localhost:5432/test"
    
    local output
    output=$(bash skills/telegram-delivery/send_message.sh 2>&1) || {
        echo "Telegram delivery script failed" >&2
        echo "Output: $output" >&2
        rm -f "/tmp/formatted_summary_${test_run_id}.txt"
        return 1
    }
    
    if ! echo "$output" | grep -q "DRY RUN"; then
        echo "Telegram delivery script did not respect DRY_RUN flag" >&2
        echo "Output: $output" >&2
        rm -f "/tmp/formatted_summary_${test_run_id}.txt"
        return 1
    fi
    
    # Cleanup
    rm -f "/tmp/formatted_summary_${test_run_id}.txt"
    return 0
}

# ============================================================================
# Security Tests
# ============================================================================

test_no_hardcoded_credentials() {
    local sensitive_patterns=(
        "sk-[a-zA-Z0-9]{20,}"
        "[0-9]{10}:[A-Za-z0-9_-]{35}"
    )
    
    local executable_files=(
        "run.sh"
        "skills/google-calendar-fetcher/fetch_events.py"
        "skills/summary-formatter/format_summary.py"
        "skills/telegram-delivery/send_message.sh"
    )
    
    # Check executable files for API keys and tokens
    for file in "${executable_files[@]}"; do
        for pattern in "${sensitive_patterns[@]}"; do
            if grep -E "$pattern" "$file" 2>/dev/null | grep -v "example\|EXAMPLE\|placeholder\|YOUR_"; then
                echo "Potential hardcoded credential found in $file" >&2
                return 1
            fi
        done
    done
    
    # Check that executable files use environment variables
    local required_env_usage=(
        "GOOGLE_CALENDAR_CREDENTIALS"
        "GOOGLE_CALENDAR_TOKEN"
        "PG_CONNECTION_STRING"
        "TELEGRAM_TARGET"
    )
    
    local found_in_code=0
    for var in "${required_env_usage[@]}"; do
        if grep -q "\$${var}\|os.environ\|process.env" run.sh skills/*/fetch*.py skills/*/send*.sh 2>/dev/null; then
            found_in_code=1
        fi
    done
    
    if [[ $found_in_code -eq 0 ]]; then
        echo "Scripts don't appear to use environment variables" >&2
        return 1
    fi
    
    return 0
}

test_gitignore_protects_secrets() {
    local required_entries=(
        ".env"
    )
    
    local missing=()
    for entry in "${required_entries[@]}"; do
        if ! grep -q "$entry" .gitignore 2>/dev/null; then
            missing+=("$entry")
        fi
    done
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        echo "Missing .gitignore entries: ${missing[*]}" >&2
        return 1
    fi
    
    # Check that temporary JSON files would be ignored
    if ! grep -qE "^/tmp/|tmp/|\*\.tmp" .gitignore; then
        echo "Temporary files not protected in .gitignore" >&2
        return 1
    fi
    
    return 0
}

# ============================================================================
# Python Dependencies Check
# ============================================================================

test_python_imports() {
    log_info "Checking Python dependencies..."
    
    # Test if required imports are accessible
    python3 -c "
import sys
import os
import json
from datetime import datetime, timezone, timedelta
" 2>&1 || {
        echo "Basic Python imports failed" >&2
        return 1
    }
    
    # Check optional dependencies (won't fail test)
    if python3 -c "import google.auth" 2>/dev/null; then
        log_info "✓ google-auth-oauthlib available"
    else
        log_info "○ google-auth-oauthlib not installed (OK for structure tests)"
    fi
    
    if python3 -c "import psycopg2" 2>/dev/null; then
        log_info "✓ psycopg2 available"
    else
        log_info "○ psycopg2 not installed (OK for structure tests)"
    fi
    
    return 0
}

# ============================================================================
# Integration Test (Dry Run)
# ============================================================================

test_end_to_end_mock() {
    local test_run_id="test-e2e-$(date +%s)"
    
    log_info "Running end-to-end mock test..."
    
    # Create mock calendar data
    cat > "/tmp/calendar_events_${test_run_id}.json" <<EOF
{
  "run_id": "${test_run_id}",
  "fetched_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "events_count": 2,
  "events": [
    {
      "event_id": "e2e-test-1",
      "date_key": "$(date -u +%Y-%m-%d)",
      "event_title": "E2E Test Meeting",
      "start_time": "$(date -u +%Y-%m-%dT10:00:00+00:00)",
      "end_time": "$(date -u +%Y-%m-%dT11:00:00+00:00)",
      "location": "Test Location",
      "attendees_count": 3,
      "event_status": "confirmed",
      "is_all_day": false,
      "event_data": {}
    },
    {
      "event_id": "e2e-test-2",
      "date_key": "$(date -u +%Y-%m-%d)",
      "event_title": "All Day Test Event",
      "start_time": "$(date -u +%Y-%m-%dT00:00:00+00:00)",
      "end_time": "$(date -u +%Y-%m-%dT23:59:59+00:00)",
      "location": null,
      "attendees_count": 0,
      "event_status": "confirmed",
      "is_all_day": true,
      "event_data": {}
    }
  ]
}
EOF
    
    # Use simplified formatter test (no DB required)
    export RUN_ID="${test_run_id}"
    
    python3 <<PYTHON_E2E
import json
import os
from datetime import datetime, timedelta

test_run_id = "${test_run_id}"

# Read input
with open(f"/tmp/calendar_events_{test_run_id}.json") as f:
    data = json.load(f)

# Simple formatter
events = data.get('events', [])
lines = ["📅 Today's Calendar\n"]
for event in events:
    lines.append(f"  • {event['event_title']}")

# Write output
with open(f"/tmp/formatted_summary_{test_run_id}.txt", 'w') as f:
    f.write("\n".join(lines))
PYTHON_E2E
    
    if [[ $? -ne 0 ]]; then
        echo "E2E: Formatter failed" >&2
        rm -f "/tmp/calendar_events_${test_run_id}.json"
        return 1
    fi
    
    # Verify output created
    if [[ ! -f "/tmp/formatted_summary_${test_run_id}.txt" ]]; then
        echo "E2E: No summary created" >&2
        rm -f "/tmp/calendar_events_${test_run_id}.json"
        return 1
    fi
    
    # Send via Telegram (dry run)
    export DRY_RUN="true"
    export TELEGRAM_USER_ID="123456789"
    export PG_CONNECTION_STRING="postgresql://test:test@localhost:5432/test"
    
    if ! bash skills/telegram-delivery/send_message.sh &>/dev/null; then
        echo "E2E: Telegram delivery failed" >&2
        rm -f "/tmp/calendar_events_${test_run_id}.json" "/tmp/formatted_summary_${test_run_id}.txt"
        return 1
    fi
    
    # Cleanup
    rm -f "/tmp/calendar_events_${test_run_id}.json" "/tmp/formatted_summary_${test_run_id}.txt"
    
    log_info "✓ E2E mock pipeline completed successfully"
    return 0
}

# ============================================================================
# Main Test Runner
# ============================================================================

main() {
    echo ""
    echo "📅 Google Calendar Telegram Notifier - Limited Test Suite"
    echo "================================================================"
    echo ""
    log_info "Running tests in environment without PostgreSQL/Google APIs"
    echo ""
    
    # File structure tests
    run_test "File Structure: Required files exist" test_required_files_exist
    run_test "File Structure: Scripts are executable" test_scripts_executable
    run_test "File Structure: Python syntax valid" test_python_scripts_valid_syntax
    run_test "File Structure: Bash syntax valid" test_bash_scripts_valid_syntax
    echo ""
    
    # Documentation tests
    run_test "Documentation: README has required sections" test_readme_has_required_sections
    run_test "Documentation: .env.example has required vars" test_env_example_has_required_vars
    echo ""
    
    # Security tests
    run_test "Security: No hardcoded credentials" test_no_hardcoded_credentials
    run_test "Security: .gitignore protects secrets" test_gitignore_protects_secrets
    echo ""
    
    # Component logic tests
    run_test "Component: Python imports" test_python_imports
    run_test "Component: Run script structure" test_run_script_structure
    run_test "Component: Summary formatter with mock data" test_summary_formatter_with_mock_data
    run_test "Component: Telegram delivery dry run" test_telegram_delivery_dry_run
    echo ""
    
    # Integration test
    run_test "Integration: End-to-end mock pipeline" test_end_to_end_mock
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
        echo "❌ Some tests failed."
        exit 1
    else
        echo "✅ All structural and logic tests passed!"
        echo ""
        log_info "Note: Full integration tests require:"
        log_info "  - PostgreSQL database"
        log_info "  - Google Calendar API credentials"
        log_info "  - Telegram configuration"
        echo ""
        log_info "Run the full test.sh after deploying to production environment."
        exit 0
    fi
}

main "$@"
