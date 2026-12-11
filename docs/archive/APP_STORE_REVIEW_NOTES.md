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
