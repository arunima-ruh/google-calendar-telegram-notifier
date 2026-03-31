#!/bin/bash
set -euo pipefail

# Verification Script for Google Calendar Telegram Notifier
# Tests all components and dependencies before deployment

echo "🔍 Google Calendar Telegram Notifier - Verification"
echo "======================================================"
echo ""

ERRORS=0
WARNINGS=0

# Helper functions
check() {
    if eval "$1" > /dev/null 2>&1; then
        echo "✅ $2"
    else
        echo "❌ $2"
        ((ERRORS++))
    fi
}

warn() {
    if eval "$1" > /dev/null 2>&1; then
        echo "✅ $2"
    else
        echo "⚠️  $2"
        ((WARNINGS++))
    fi
}

# 1. Check required commands
echo "📦 Checking Dependencies"
echo "------------------------"
check "command -v bash" "bash is installed"
check "command -v jq" "jq is installed"
check "command -v curl" "curl is installed"
check "command -v psql" "psql (PostgreSQL client) is installed"
check "command -v date" "date command is available"
warn "command -v openclaw" "openclaw CLI is available"
echo ""

# 2. Check environment file
echo "🔐 Checking Environment Configuration"
echo "--------------------------------------"
if [[ -f .env ]]; then
    echo "✅ .env file exists"
    source .env 2>/dev/null || true
else
    echo "❌ .env file not found (copy from .env.example)"
    ((ERRORS++))
fi
echo ""

# 3. Validate required environment variables
echo "🌍 Checking Environment Variables"
echo "----------------------------------"
if [[ -n "${GOOGLE_CALENDAR_CREDENTIALS:-}" ]]; then
    echo "✅ GOOGLE_CALENDAR_CREDENTIALS is set"
    
    # Validate JSON structure
    if echo "$GOOGLE_CALENDAR_CREDENTIALS" | jq -e '.installed // .web' > /dev/null 2>&1; then
        echo "✅ GOOGLE_CALENDAR_CREDENTIALS is valid JSON"
    else
        echo "❌ GOOGLE_CALENDAR_CREDENTIALS is not valid JSON"
        ((ERRORS++))
    fi
else
    echo "❌ GOOGLE_CALENDAR_CREDENTIALS is not set"
    ((ERRORS++))
fi

if [[ -n "${GOOGLE_CALENDAR_TOKEN:-}" ]]; then
    echo "✅ GOOGLE_CALENDAR_TOKEN is set"
    
    # Validate JSON structure
    if echo "$GOOGLE_CALENDAR_TOKEN" | jq -e '.access_token' > /dev/null 2>&1; then
        echo "✅ GOOGLE_CALENDAR_TOKEN is valid JSON"
        
        # Check expiry
        EXPIRY=$(echo "$GOOGLE_CALENDAR_TOKEN" | jq -r '.expiry_date // 0')
        CURRENT=$(date +%s)000
        if [[ "$EXPIRY" -gt "$CURRENT" ]]; then
            echo "✅ GOOGLE_CALENDAR_TOKEN is not expired"
        else
            echo "⚠️  GOOGLE_CALENDAR_TOKEN is expired (will auto-refresh)"
            ((WARNINGS++))
        fi
    else
        echo "❌ GOOGLE_CALENDAR_TOKEN is not valid JSON"
        ((ERRORS++))
    fi
else
    echo "❌ GOOGLE_CALENDAR_TOKEN is not set"
    ((ERRORS++))
fi

if [[ -n "${PG_CONNECTION_STRING:-}" ]]; then
    echo "✅ PG_CONNECTION_STRING is set"
else
    echo "❌ PG_CONNECTION_STRING is not set"
    ((ERRORS++))
fi

if [[ -n "${TELEGRAM_TARGET:-}" ]]; then
    echo "✅ TELEGRAM_TARGET is set"
else
    echo "❌ TELEGRAM_TARGET is not set"
    ((ERRORS++))
fi
echo ""

# 4. Test database connection
echo "🗄️  Testing Database Connection"
echo "--------------------------------"
if [[ -n "${PG_CONNECTION_STRING:-}" ]]; then
    if psql "$PG_CONNECTION_STRING" -c "SELECT 1;" > /dev/null 2>&1; then
        echo "✅ Database connection successful"
        
        # Check if tables exist
        if psql "$PG_CONNECTION_STRING" -tAc "SELECT to_regclass('result_daily_events');" | grep -q 'result_daily_events'; then
            echo "✅ result_daily_events table exists"
        else
            echo "⚠️  result_daily_events table not found (run provision.sh)"
            ((WARNINGS++))
        fi
        
        if psql "$PG_CONNECTION_STRING" -tAc "SELECT to_regclass('result_daily_summaries');" | grep -q 'result_daily_summaries'; then
            echo "✅ result_daily_summaries table exists"
        else
            echo "⚠️  result_daily_summaries table not found (run provision.sh)"
            ((WARNINGS++))
        fi
    else
        echo "❌ Database connection failed"
        ((ERRORS++))
    fi
else
    echo "⚠️  Skipping (PG_CONNECTION_STRING not set)"
fi
echo ""

# 5. Check script permissions
echo "📝 Checking Script Permissions"
echo "-------------------------------"
check "test -x ./run.sh" "run.sh is executable"
check "test -x ./skills/data-writer/provision.sh" "provision.sh is executable"
check "test -x ./skills/google-calendar-fetcher/fetch.sh" "fetch.sh is executable"
check "test -x ./skills/summary-formatter/format.sh" "format.sh is executable"
check "test -x ./scripts/auth.sh" "auth.sh is executable"
echo ""

# 6. Test Google Calendar API (optional)
echo "🌐 Testing Google Calendar API"
echo "-------------------------------"
if [[ -n "${GOOGLE_CALENDAR_CREDENTIALS:-}" ]] && [[ -n "${GOOGLE_CALENDAR_TOKEN:-}" ]]; then
    ACCESS_TOKEN=$(echo "$GOOGLE_CALENDAR_TOKEN" | jq -r '.access_token' 2>/dev/null || echo "")
    
    if [[ -n "$ACCESS_TOKEN" ]] && [[ "$ACCESS_TOKEN" != "null" ]]; then
        CALENDAR_ID="${GOOGLE_CALENDAR_ID:-primary}"
        API_RESPONSE=$(curl -s -w "\n%{http_code}" \
            -H "Authorization: Bearer $ACCESS_TOKEN" \
            "https://www.googleapis.com/calendar/v3/calendars/$CALENDAR_ID")
        
        HTTP_CODE=$(echo "$API_RESPONSE" | tail -n1)
        
        if [[ "$HTTP_CODE" == "200" ]]; then
            echo "✅ Google Calendar API access confirmed"
        elif [[ "$HTTP_CODE" == "401" ]]; then
            echo "⚠️  Token expired or invalid (will auto-refresh on first run)"
            ((WARNINGS++))
        else
            echo "⚠️  Google Calendar API returned HTTP $HTTP_CODE"
            ((WARNINGS++))
        fi
    else
        echo "⚠️  Cannot extract access token for testing"
        ((WARNINGS++))
    fi
else
    echo "⚠️  Skipping (credentials not set)"
fi
echo ""

# 7. Test Telegram delivery (optional, requires openclaw)
echo "💬 Testing Telegram Delivery"
echo "-----------------------------"
if command -v openclaw > /dev/null 2>&1 && [[ -n "${TELEGRAM_TARGET:-}" ]]; then
    echo "⚠️  Skipping (run 'openclaw message send --target $TELEGRAM_TARGET \"Test\"' manually)"
    ((WARNINGS++))
else
    echo "⚠️  Skipping (openclaw CLI not available or TELEGRAM_TARGET not set)"
    ((WARNINGS++))
fi
echo ""

# Summary
echo "======================================================"
echo "📊 Verification Summary"
echo "======================================================"
echo ""

if [[ $ERRORS -eq 0 ]] && [[ $WARNINGS -eq 0 ]]; then
    echo "🎉 All checks passed! System is ready for deployment."
    echo ""
    echo "Next steps:"
    echo "  1. Run: ./run.sh (test manual execution)"
    echo "  2. Schedule: lobster cron-add google-calendar-daily \"30 1 * * *\" \"cd \$(pwd) && ./run.sh\""
    exit 0
elif [[ $ERRORS -eq 0 ]]; then
    echo "⚠️  $WARNINGS warning(s) found, but no critical errors."
    echo ""
    echo "You can proceed, but review warnings above."
    echo ""
    echo "Next steps:"
    echo "  1. Address warnings (optional)"
    echo "  2. Run: ./run.sh (test manual execution)"
    echo "  3. Schedule: lobster cron-add google-calendar-daily \"30 1 * * *\" \"cd \$(pwd) && ./run.sh\""
    exit 0
else
    echo "❌ $ERRORS error(s) and $WARNINGS warning(s) found."
    echo ""
    echo "Fix the errors above before proceeding:"
    echo ""
    
    if [[ ! -f .env ]]; then
        echo "  → Copy .env.example to .env and fill in values"
    fi
    
    if [[ -z "${GOOGLE_CALENDAR_CREDENTIALS:-}" ]] || [[ -z "${GOOGLE_CALENDAR_TOKEN:-}" ]]; then
        echo "  → Run ./scripts/auth.sh to set up Google Calendar OAuth"
    fi
    
    if [[ -z "${PG_CONNECTION_STRING:-}" ]]; then
        echo "  → Set PG_CONNECTION_STRING in .env"
    fi
    
    if [[ -z "${TELEGRAM_TARGET:-}" ]]; then
        echo "  → Set TELEGRAM_TARGET in .env (message @userinfobot on Telegram)"
    fi
    
    echo ""
    echo "See QUICKSTART.md for detailed setup instructions."
    exit 1
fi
