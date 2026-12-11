#!/usr/bin/env bash
# =============================================================================
# App Store preflight — run before every Archive / App Store upload
# Usage: ./scripts/appstore-preflight.sh [--skip-build]
# =============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

FAIL=0
warn() { echo -e "${YELLOW}⚠️  $*${NC}"; }
pass() { echo -e "${GREEN}✅ $*${NC}"; }
fail() { echo -e "${RED}❌ $*${NC}"; FAIL=1; }

echo ""
echo "🛡️  MyChannel App Store Preflight"
echo "================================="
echo ""

# --- Info.plist: forbidden background modes (Guideline 2.5.4) ---
PLIST="$ROOT/MyChannel/Info.plist"
FORBIDDEN_MODES=(external-accessory voip location bluetooth-central bluetooth-peripheral processing)
if [[ -f "$PLIST" ]]; then
  for mode in "${FORBIDDEN_MODES[@]}"; do
    if plutil -extract UIBackgroundModes raw "$PLIST" 2>/dev/null | grep -q "$mode"; then
      fail "Info.plist UIBackgroundModes contains '$mode' — remove unless truly required"
    fi
  done
  pass "Info.plist UIBackgroundModes: no forbidden entries"
else
  fail "Missing MyChannel/Info.plist"
fi

# --- Hardcoded secrets in Info.plist (should use \$(VAR) + xcconfig / Keychain) ---
HARDCODED_KEYS=(POSTHOG_API_KEY REVENUECAT_API_KEY SENTRY_DSN STRIPE_PUBLISHABLE_KEY)
for key in "${HARDCODED_KEYS[@]}"; do
  if grep -q "<key>${key}</key>" "$PLIST" 2>/dev/null; then
    line_after=$(grep -A1 "<key>${key}</key>" "$PLIST" | tail -1 || true)
    if echo "$line_after" | grep -qE 'phc_|appl_|pk_live_|ingest\.(us\.)?sentry'; then
      fail "Info.plist ${key} looks like a literal secret — use \$(${key}) in Secrets.local.xcconfig"
    else
      pass "Info.plist ${key} uses build setting or placeholder"
    fi
  fi
done

# --- Privacy manifest duplicate tracking domains ---
PRIV="$ROOT/MyChannel/PrivacyInfo.xcprivacy"
if [[ -f "$PRIV" ]]; then
  dupes=$(grep -o 'googleads.g.doubleclick.net' "$PRIV" | wc -l | tr -d ' ')
  if [[ "$dupes" -gt 1 ]]; then
    fail "PrivacyInfo.xcprivacy lists googleads.g.doubleclick.net $dupes times"
  else
    pass "PrivacyInfo.xcprivacy tracking domains (no duplicates)"
  fi
fi

# --- AppConfig launch gates (Release must not enable risky features by default) ---
APP_CONFIG="$ROOT/MyChannel/Core/Config/AppConfig.swift"
for flag in enableLiveTV enableThirdPartyCatalog enableTipping enableCreatorMonetization; do
  if grep -q "static let ${flag} = true" "$APP_CONFIG" 2>/dev/null; then
    fail "AppConfig.Features.${flag} is true — high App Review risk unless ASC attachments are ready"
  fi
done
pass "AppConfig high-risk feature flags default OFF"

# --- Optional Release build ---
if [[ "${1:-}" != "--skip-build" ]]; then
  echo ""
  echo "🔧 Release build (simulator, generic iOS)..."
  if xcodebuild -project MyChannel.xcodeproj -scheme MyChannel -configuration Release \
      -destination 'generic/platform=iOS' build CODE_SIGNING_ALLOWED=NO 2>&1 | tee /tmp/mychannel-preflight-build.log | grep -q "BUILD SUCCEEDED"; then
    pass "Release build succeeded"
  else
    fail "Release build failed — see /tmp/mychannel-preflight-build.log"
  fi
fi

# --- Review notes template ---
cat > "$ROOT/APP_STORE_REVIEW_NOTES.md" << 'EOF'
# App Review Notes (paste into App Store Connect)

## Demo account
- Email: demo@mychannel.live
- Password: (set in Firebase — provide in ASC Review Information)

## What to test (5 minutes)
1. Launch → accept Terms → sign in (Sign in with Apple or demo email).
2. Home → open any video → playback and PiP (chevron minimize).
3. Profile → Settings → **Delete Account** (optional; use demo account only).
4. Subscriptions → **MyChannel Plus** → verify Terms + Privacy links and Restore Purchases.

## Intentionally disabled in this build
- Live TV linear channels (`enableLiveTV = false`) — pending licensing documentation (5.2.2).
- Third-party catalogs / YouTube API feeds (`enableThirdPartyCatalog = false`) — pending licensing (5.2.3).
- Viewer tips / Super Thanks (`enableTipping = false`) — IAP products not yet live.
- Real-money VS Match wagering (`enableCreatorMonetization = false`) — pending legal / 5.3 clearance.
- Live shopping uses **Safari** for external checkout of **physical goods** only (3.1.5(a)).

## UGC safety (1.2)
- In-app Report on videos, comments, profiles, and Flicks.
- Block user from profile and video options.
- EULA gate before content access.

## Privacy
- Privacy Policy: https://mychannel.live/privacy
- Terms: https://mychannel.live/terms
- ATT prompt before personalized ads; non-personalized ads if user declines tracking.

## Contact
- support@mychannel.live
EOF
pass "Wrote APP_STORE_REVIEW_NOTES.md"

echo ""
if [[ "$FAIL" -eq 0 ]]; then
  echo -e "${GREEN}🛡️  Preflight PASSED${NC}"
  exit 0
else
  echo -e "${RED}🛡️  Preflight FAILED — fix items above before upload${NC}"
  exit 1
fi
