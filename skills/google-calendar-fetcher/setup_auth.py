#!/usr/bin/env python3
"""
Google Calendar OAuth2 Setup
Interactive script to generate token.json for first-time authentication
"""

import os
import json
from google_auth_oauthlib.flow import InstalledAppFlow
from google.oauth2.credentials import Credentials

SCOPES = ['https://www.googleapis.com/auth/calendar.readonly']

def main():
    print("🔐 Google Calendar OAuth2 Setup")
    print("=" * 60)
    print()
    
    # Check for credentials file
    creds_path = input("Enter path to credentials.json (or press Enter for ./credentials.json): ").strip()
    if not creds_path:
        creds_path = './credentials.json'
    
    if not os.path.exists(creds_path):
        print(f"❌ Credentials file not found: {creds_path}")
        print()
        print("To get credentials:")
        print("1. Go to https://console.cloud.google.com/")
        print("2. Create a project (or use existing)")
        print("3. Enable Google Calendar API")
        print("4. Create OAuth 2.0 credentials (Desktop app)")
        print("5. Download JSON and save as credentials.json")
        return
    
    # Run OAuth flow
    print(f"✓ Found credentials: {creds_path}")
    print()
    print("🌐 Opening browser for Google sign-in...")
    print("   (If browser doesn't open, copy the URL from the terminal)")
    print()
    
    try:
        flow = InstalledAppFlow.from_client_secrets_file(creds_path, SCOPES)
        creds = flow.run_local_server(port=0)
        
        # Save token
        token_data = {
            'token': creds.token,
            'refresh_token': creds.refresh_token,
            'token_uri': creds.token_uri,
            'client_id': creds.client_id,
            'client_secret': creds.client_secret,
            'scopes': creds.scopes
        }
        
        token_path = './token.json'
        with open(token_path, 'w') as f:
            json.dump(token_data, f, indent=2)
        
        print()
        print("=" * 60)
        print("✅ Authentication successful!")
        print()
        print(f"Token saved to: {token_path}")
        print()
        print("📋 Add these environment variables:")
        print()
        print(f"export GOOGLE_CALENDAR_CREDENTIALS='$(cat {creds_path})'")
        print(f"export GOOGLE_CALENDAR_TOKEN='$(cat {token_path})'")
        print()
        print("Or for inline usage:")
        print()
        
        with open(creds_path, 'r') as f:
            creds_content = f.read().strip()
        with open(token_path, 'r') as f:
            token_content = f.read().strip()
        
        print(f"export GOOGLE_CALENDAR_CREDENTIALS='{creds_content}'")
        print(f"export GOOGLE_CALENDAR_TOKEN='{token_content}'")
        print()
        
    except Exception as e:
        print(f"❌ Authentication failed: {e}")
        return

if __name__ == '__main__':
    main()
