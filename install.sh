#!/usr/bin/env bash
# Installation script for Google Calendar Telegram Notifier
# Deploys to OpenClaw agents directory and sets up cron job

set -euo pipefail

AGENT_NAME="google-calendar-telegram-notifier"
AGENT_DIR="$HOME/.openclaw/agents/${AGENT_NAME}"
CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ============================================================================
# Colors
# ============================================================================

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

log_info() {
    echo -e "${BLUE}ℹ${NC} $*"
}

log_success() {
    echo -e "${GREEN}✓${NC} $*"
}

log_warning() {
    echo -e "${YELLOW}⚠${NC} $*"
}

log_error() {
    echo -e "${RED}✗${NC} $*"
}

# ============================================================================
# Pre-flight Checks
# ============================================================================

preflight_checks() {
    log_info "Running pre-flight checks..."
    
    # Check required commands
    local required_cmds=("python3" "psql" "pip3")
    for cmd in "${required_cmds[@]}"; do
        if ! command -v "$cmd" &> /dev/null; then
            log_error "Required command not found: $cmd"
            exit 1
        fi
    done
    log_success "All required commands available"
    
    # Check environment variables
    local required_env=("PG_CONNECTION_STRING" "TELEGRAM_USER_ID")
    local missing_env=()
    
    for var in "${required_env[@]}"; do
        if [[ -z "${!var:-}" ]]; then
            missing_env+=("$var")
        fi
    done
    
    if [[ ${#missing_env[@]} -gt 0 ]]; then
        log_error "Missing required environment variables:"
        for var in "${missing_env[@]}"; do
            echo "  - $var"
        done
        echo ""
        log_info "Add these to your environment (.bashrc, .zshrc, or OpenClaw .env):"
        echo ""
        echo "export PG_CONNECTION_STRING='postgresql://user:pass@localhost:5432/openclaw'"
        echo "export TELEGRAM_USER_ID='123456789'"
        echo "export GOOGLE_CALENDAR_CREDENTIALS='\$(cat /path/to/credentials.json)'"
        echo "export GOOGLE_CALENDAR_TOKEN='\$(cat /path/to/token.json)'"
        echo ""
        exit 1
    fi
    log_success "All required environment variables set"
    
    # Test database connection
    if psql "$PG_CONNECTION_STRING" -c "SELECT 1;" &> /dev/null; then
        log_success "Database connection OK"
    else
        log_error "Cannot connect to database. Check PG_CONNECTION_STRING."
        exit 1
    fi
}

# ============================================================================
# Install Dependencies
# ============================================================================

install_dependencies() {
    log_info "Installing Python dependencies..."
    
    pip3 install --quiet --upgrade \
        google-auth \
        google-auth-oauthlib \
        google-auth-httplib2 \
        google-api-python-client \
        psycopg2-binary
    
    log_success "Dependencies installed"
}

# ============================================================================
# Deploy Agent
# ============================================================================

deploy_agent() {
    log_info "Deploying agent to ${AGENT_DIR}..."
    
    # Create agents directory if needed
    mkdir -p "$HOME/.openclaw/agents"
    
    # Copy agent files
    if [[ -d "${AGENT_DIR}" ]]; then
        log_warning "Agent directory already exists. Backing up..."
        mv "${AGENT_DIR}" "${AGENT_DIR}.backup.$(date +%s)"
    fi
    
    cp -r "${CURRENT_DIR}" "${AGENT_DIR}"
    log_success "Agent deployed"
}

# ============================================================================
# Provision Database
# ============================================================================

provision_database() {
    log_info "Provisioning database schema..."
    
    cd "${AGENT_DIR}"
    bash skills/data-writer/provision.sh
    
    log_success "Database schema ready"
}

# ============================================================================
# Setup Cron Job
# ============================================================================

setup_cron() {
    log_info "Setting up cron job..."
    
    # Check if openclaw command exists
    if ! command -v openclaw &> /dev/null; then
        log_warning "openclaw command not found. Skipping cron setup."
        log_info "To manually add cron job, run:"
        echo ""
        echo "  openclaw cron add \\"
        echo "    --name \"${AGENT_NAME}\" \\"
        echo "    --schedule \"30 1 * * *\" \\"
        echo "    --cmd \"lobster run ${AGENT_DIR}/orchestration/daily-notifier.dag.json\""
        echo ""
        return
    fi
    
    # Add cron job
    openclaw cron add \
        --name "${AGENT_NAME}" \
        --schedule "30 1 * * *" \
        --cmd "lobster run ${AGENT_DIR}/orchestration/daily-notifier.dag.json" \
        2>/dev/null || {
            log_warning "Cron job may already exist or openclaw cron not supported"
        }
    
    log_success "Cron job configured (7:00 AM IST daily)"
}

# ============================================================================
# Google Calendar Setup Check
# ============================================================================

check_google_calendar_auth() {
    log_info "Checking Google Calendar authentication..."
    
    if [[ -z "${GOOGLE_CALENDAR_CREDENTIALS:-}" ]] || [[ -z "${GOOGLE_CALENDAR_TOKEN:-}" ]]; then
        log_warning "Google Calendar auth not configured"
        echo ""
        log_info "To set up authentication:"
        echo ""
        echo "  1. Get credentials.json from Google Cloud Console"
        echo "  2. Run: python3 ${AGENT_DIR}/skills/google-calendar-fetcher/setup_auth.py"
        echo "  3. Add environment variables (shown after auth)"
        echo ""
        return 1
    fi
    
    log_success "Google Calendar authentication configured"
    return 0
}

# ============================================================================
# Test Run
# ============================================================================

test_run() {
    log_info "Running test execution..."
    
    cd "${AGENT_DIR}"
    
    # Set test environment
    export RUN_ID="test-$(date +%s)"
    export DRY_RUN="true"
    
    # Run pipeline
    log_info "Testing data writer..."
    bash skills/data-writer/provision.sh
    
    if check_google_calendar_auth; then
        log_info "Testing calendar fetcher..."
        python3 skills/google-calendar-fetcher/fetch_events.py || {
            log_error "Calendar fetch failed. Check credentials."
            return 1
        }
        
        log_info "Testing summary formatter..."
        python3 skills/summary-formatter/format_summary.py || {
            log_error "Summary formatting failed."
            return 1
        }
        
        log_success "Test run complete!"
    else
        log_warning "Skipping Google Calendar test (auth not configured)"
    fi
}

# ============================================================================
# Main
# ============================================================================

main() {
    echo ""
    echo "📅 Google Calendar Telegram Notifier - Installation"
    echo "=" 60
    echo ""
    
    preflight_checks
    echo ""
    
    install_dependencies
    echo ""
    
    deploy_agent
    echo ""
    
    provision_database
    echo ""
    
    setup_cron
    echo ""
    
    if [[ "${1:-}" != "--skip-test" ]]; then
        test_run || true
    fi
    
    echo ""
    echo "=" 60
    log_success "Installation complete!"
    echo ""
    log_info "Next steps:"
    echo ""
    
    if ! check_google_calendar_auth; then
        echo "  1. Set up Google Calendar authentication:"
        echo "     python3 ${AGENT_DIR}/skills/google-calendar-fetcher/setup_auth.py"
        echo ""
    fi
    
    echo "  2. Verify cron job:"
    echo "     openclaw cron list"
    echo ""
    echo "  3. Test full pipeline:"
    echo "     lobster run ${AGENT_DIR}/orchestration/daily-notifier.dag.json"
    echo ""
    echo "  4. View historical data:"
    echo "     psql \$PG_CONNECTION_STRING -c 'SELECT * FROM result_daily_summaries ORDER BY date_key DESC LIMIT 5;'"
    echo ""
}

main "$@"
