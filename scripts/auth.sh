#!/bin/bash
set -euo pipefail

# Google Calendar OAuth2 Authentication Helper
# Generates the initial token for GOOGLE_CALENDAR_TOKEN

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "🔐 Google Calendar OAuth2 Authentication"
echo "========================================="
echo ""

# Check for credentials
if [[ -z "${GOOGLE_CALENDAR_CREDENTIALS:-}" ]]; then
    echo "❌ GOOGLE_CALENDAR_CREDENTIALS not set"
    echo ""
    echo "To get credentials:"
    echo "1. Go to https://console.cloud.google.com/apis/credentials"
    echo "2. Create OAuth 2.0 Client ID (Desktop app)"
    echo "3. Download JSON and set as GOOGLE_CALENDAR_CREDENTIALS env var"
    echo ""
    exit 1
fi

# Parse credentials
CLIENT_ID=$(echo "$GOOGLE_CALENDAR_CREDENTIALS" | jq -r '.installed.client_id // .web.client_id')
CLIENT_SECRET=$(echo "$GOOGLE_CALENDAR_CREDENTIALS" | jq -r '.installed.client_secret // .web.client_secret')

if [[ -z "$CLIENT_ID" ]] || [[ "$CLIENT_ID" == "null" ]]; then
    echo "❌ Invalid credentials JSON"
    exit 1
fi

echo "✅ Credentials loaded"
echo ""

# Generate authorization URL
REDIRECT_URI="urn:ietf:wg:oauth:2.0:oob"
SCOPE="https://www.googleapis.com/auth/calendar.readonly"
STATE=$(openssl rand -hex 16)

AUTH_URL="https://accounts.google.com/o/oauth2/v2/auth?client_id=$CLIENT_ID&redirect_uri=$REDIRECT_URI&response_type=code&scope=$SCOPE&access_type=offline&state=$STATE&prompt=consent"

echo "📋 Step 1: Open this URL in your browser:"
echo ""
echo "$AUTH_URL"
echo ""
echo "📋 Step 2: Authorize the application"
echo "📋 Step 3: Copy the authorization code from the browser"
echo ""
read -p "Enter authorization code: " AUTH_CODE

if [[ -z "$AUTH_CODE" ]]; then
    echo "❌ No code provided"
    exit 1
fi

echo ""
echo "🔄 Exchanging code for token..."

# Exchange code for token
TOKEN_RESPONSE=$(curl -s -X POST https://oauth2.googleapis.com/token \
    -d "client_id=$CLIENT_ID" \
    -d "client_secret=$CLIENT_SECRET" \
    -d "code=$AUTH_CODE" \
    -d "redirect_uri=$REDIRECT_URI" \
    -d "grant_type=authorization_code")

# Check for errors
if echo "$TOKEN_RESPONSE" | jq -e '.error' > /dev/null 2>&1; then
    echo "❌ Token exchange failed:"
    echo "$TOKEN_RESPONSE" | jq '.'
    exit 1
fi

# Calculate expiry date (current time + expires_in)
EXPIRES_IN=$(echo "$TOKEN_RESPONSE" | jq -r '.expires_in')
EXPIRY_DATE=$(($(date +%s) * 1000 + EXPIRES_IN * 1000))

# Build full token JSON
TOKEN_JSON=$(echo "$TOKEN_RESPONSE" | jq --arg expiry "$EXPIRY_DATE" '. + {expiry_date: ($expiry | tonumber)}')

echo "✅ Token obtained successfully!"
echo ""
echo "📝 Add this to your .env file:"
echo ""
echo "GOOGLE_CALENDAR_TOKEN='$TOKEN_JSON'"
echo ""
echo "✅ Authentication complete!"
