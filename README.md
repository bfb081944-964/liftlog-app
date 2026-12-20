# GymTalk (App Store version)

Voice-first iPhone workout log. Talk to log sets, ask what you did last time, get today's target.

**Start here:** `docs/SETUP.md` (step-by-step, no Mac needed).

## What's in here

| Folder | What it is |
|---|---|
| `ios/` | The iPhone app (SwiftUI, SwiftData + iCloud, Apple speech recognition). `project.yml` builds the Xcode project. |
| `worker/` | Small Cloudflare Worker (free plan) that holds the Claude API key and limits usage. One file, `worker.js`, plus `schema.sql` for its D1 database. |
| `.github/workflows/` | Builds and tests the app on GitHub's Macs and uploads to TestFlight; runs the worker tests. |
| `docs/` | Setup guide, App Store listing, privacy policy. |

## How it works

- **Data**: stored on the phone with SwiftData and synced through the user's private iCloud (CloudKit). No account. Without iCloud (or when iCloud is full) it keeps working on the phone.
- **Voice**: Apple's speech recognition, on-device when available. Tap the mic, talk, pause; it sends by itself. Music ducks while listening.
- **Understanding**: the app sends the text to `worker/`, which calls Claude Haiku with a fixed prompt and tool list. Claude asks the app to run tools (`log_sets`, `get_last`, `edit_last`, …) against the local data; the server never sees workout history beyond what the app includes in a tool result.
- **Offline**: a built-in reader handles simple phrases ("bench 3 sets of 10 at 100", "last time bench") with no connection.
- **Undo**: every change made by voice or by tapping can be undone.

## Code map (ios/LiftLog)

| File | Purpose |
|---|---|
| `Models/Models.swift` | Workout, SetEntry, ExerciseInfo (CloudKit-safe) |
| `Logic/Exercises.swift` | Exercise library matching (strict), muscle groups, library search |
| `Resources/exercises.json` | Exercise library: 176 exercises, 533 nicknames. Edit `tools/catalog.py` and run it to regenerate (paste the same JSON into the Claude version's `CATALOG`). |
| `Logic/Progress.swift` | Summaries, best set, targets (auto / weight / reps), comparisons |
| `Logic/Parser.swift` | Offline sentence reader |
| `Logic/LiftStore.swift` | All reads/writes, undo, light days, auto-finish, Claude tools, offline replies |
| `AI/Assistant.swift` | Server client and tool loop |
| `Voice/VoiceInput.swift` | Tap-to-talk speech recognition with auto stop |
| `Views/*` | Workout, History, Lifts, edit sheet, settings, import/export, onboarding, talk bar |

## Server settings (Cloudflare worker)

Secrets: `ANTHROPIC_API_KEY`, `APP_SECRET` (32+ characters). Variables: `AI_ENABLED` (`on`; anything else pauses AI), `DAILY_BUDGET_USD` (2), `MONTHLY_BUDGET_USD` (60), `INSTALL_DAILY_USD` (0.30), `MODEL` (coach, default `claude-sonnet-5-5`), `LOG_MODEL` (default `claude-haiku-5-5`), `COACH_DAILY` (30), `COACH_MAX_TOKENS` (1500), `MAX_TOKENS` (600), `DAILY_TURNS` (150), `GLOBAL_DAILY_CALLS` (6000), `REGISTRATIONS_PER_IP` (5), `GLOBAL_REGISTRATIONS` (300), `ALERT_URL` (optional). D1 binding: `DB`. See docs/SECURITY.md.

Run tests: `cd worker && npm test` (Node 22+).

## Business model

Free download + **GymTalk Pro** one-time unlock ($4.99, StoreKit 2 non-consumable `<bundle id>.pro`, `Logic/ProStore.swift`). Free: 15 smart (Claude) messages a day, then the offline reader; 30 days of visible history; no charts. Pro: unlimited (server fair-use cap 150/day), full history, charts. Claude Haiku costs roughly $0.05–$0.30 per user per month; the global daily cap and the Claude Console spend limit protect the bill. The free allowance is counted on the phone; the server's per-install cap is the hard limit.

## Next steps (not in 1.0)

- App Attest on `/v1/register` so only the genuine app can get a token (today: signed install tokens + per-install and global limits).
- Siri / App Shortcuts ("Log a set in GymTalk"), Apple Watch, widgets.
