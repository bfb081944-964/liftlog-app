# Lift Log — Project Brief

## Purpose
Voice-first iPhone workout logger. Record sets by talking; look back at what was done last time on any lift; know what to lift this time (progressive overload by weight or reps).

## Live app
- URL: https://claude.ai/artifact/34DFfMQ2AUAwQD7y7yxJfH
- Artifact slug: 10a50f46-c9ec-4daf-a39e-3ca87022b2e8
- Artifacts folder: Lift Log
- Single self-contained HTML file (plain HTML/CSS/JS, no framework), hosted as a Claude artifact
- Capabilities declared: db, user, sample, dictation

## Design philosophy
- Apple-like: make the complex simple; clean, calm, glanceable
- Voice is the main input; everything works by talking
- System font, tabular numbers, black (dark) / system grey (light), one green accent, red only for delete
- No clutter: no routines, catalogs, rest timer, social, streaks

## Screens
- Tabs: Workout · History · Lifts. Gear = Settings
- Green talk bar pinned above tabs on every screen (tap, then keyboard mic; auto-sends 3 s after pause; × cancels)
- AI reply = one small card above the talk bar with Undo and Recent (last 10 exchanges). No chat thread
- Workout (idle): Start workout, Last workout card (one line per exercise: sets · best set), tappable example phrases
- Workout (active): timer pill, auto title from muscle groups (tap → workout page with Light day switch), Finish top-right
  - Exercise cards newest first; older ones collapse to one line
  - Set chips (warm-ups small grey "W"); tap chip → edit sheet (weight ±5 lb/2.5 kg, reps ±1, sets ±1, warm-up/work, delete)
  - Under chips: Last (marks light day), Last regular, then Target or "▲ +5 lb vs last time"
- Finish → summary page: time, exercises, work sets, "Up from last time"
- History: workouts grouped by week; tap → full workout (editable, light toggle, delete)
- Lifts: search + muscle-group chips, compact rows (best set, ▲ trend); tap → lift page (best, chart, next target, last 5 sessions, progression setting, merge/rename)
- Detail views are full pages with "‹ Back"; whole app scrolls inside its own scroller (needed in the Claude iOS viewer)

## Voice behaviour
- Logs: "2 warm-up sets of bench at 45, then 3 sets of 12 at 125", "bench set 1 45 pounds, set 2 55", "100 for 10, 3 sets"
- Asks: "what did I do on bench last time?", "show my last legs workout"
- Fixes: "change that to 105", "that was 6 reps", "that was a warm-up", "delete that", "undo"; earlier sets: "the first set was a warm-up", "change my second curl set to 12 reps", "delete the last 75 by 12"; or tap an exercise, then just say the change
- Summaries: "summary of my last chest workout" (or arms, back, legs, shoulders, core)
- New exercises: "a new exercise, cable kickbacks, 2 sets of 15 at 20"
- Workout: "start", "finish", "this is a light day"
- Progression: "for curls I only want to add reps"
- Synonyms map to one name (bench / flat bench / chest → Bench press); new names checked by Claude and remembered; merge/rename on lift page
- Weight vs reps: number with lb/kg or after at/with = weight; after of/for or before reps = reps; asks if ambiguous

## Progression rules
- Styles: Auto (default: add reps up to 12, then add weight and drop to 8), Add weight, Add reps; default in Settings, per-lift override
- Increments: +5 lb upper body, +10 lb lower body (kg: 2.5 / 5)
- Based on work sets only (warm-ups ignored)
- Light days: kept in history, tagged "Light", ignored for targets (targets use last regular session)
- Workouts auto-start on first set; auto-finish after 3 h idle; empty workouts discarded

## Data
- Stored in the artifact's private per-user database under the user's Claude account, plus a local copy in Safari storage (offline)
- Docs: settings (profile, unit, aliases, groups, progression, active workout), workouts {id, start, end, light, auto}, entries {id, ts, wid, ex, type warmup|work, sets, reps, w, unit, setNo}
- Settings → Copy backup / Restore (JSON)
- Claude (sample) is called only to interpret speech and answer; it uses app tools (log_sets, edit_last, delete_last, undo_last_turn, get_last, get_workout, set_light_day, start_or_finish, set_progression). Built-in offline parser handles simple phrases

## Version history
- v09 two boxes (look up / log)
- v10 chat + reps vs weight progression
- v11 Apple-style tabs, workouts, light days, editable sets
- v12 fit fixes, full-page details, green talk bar
- v13 scrolling fixed in Claude iOS viewer
- v14 tappable examples, numbers never truncated
- v15 opens straight on Workout; height/weight optional (gear)
- v16 edit or delete ANY set by voice (list_sets, edit_set, delete_set; set_index 1 = first, -1 = last); "delete that" falls back to the newest set
- v17 new exercise names respected (exact_name); Tricep extension separate from Tricep pushdown; sets can be moved to a new exercise
- v18 folded rows: name shortens, numbers always show
- v19 tap an exercise card ("Tap to edit by voice") → green outline, "Talking about this"; then "the second set was 10 reps" applies to it; tap again to stop
- v20 "summary of my last chest workout": one line per exercise with warm-ups, work sets and today's target
- v21 exercise library: 176 standard exercises, 533 nicknames (tools/catalog.py → exercises.json, same data in both versions). Strict matching: equipment, angle, grip and position are different exercises; the person's own names win; anything not in the library is kept exactly as said; search_exercises tool for unsure names (live)

## App Store version (built, not yet submitted)
- Code: liftlog-app.zip (ios/, worker/, docs/, .github/workflows/)
- Native SwiftUI iPhone app, iOS 17+; SwiftData synced through the user's iCloud (CloudKit); no sign-up
- Voice: big mic button (Apple speech recognition, auto-stops on pause, music ducks) plus a type option
- Understanding: Claude Haiku 5.5 through a free Cloudflare Worker (key stays on the server, fixed prompt/tools, 150 turns per install per day, global daily cap); offline reader when no signal
- No iCloud or iCloud full: keeps working on the phone, syncs later
- Import from the Claude version: Copy backup → Settings → Import
- Built without a Mac: GitHub Actions (macos runner) generates the project with XcodeGen, runs tests, signs with an App Store Connect API key, uploads to TestFlight
- First TestFlight builds use iCloud Development; deploy schema to Production in CloudKit Console, then build with Production
- Price: free download + Lift Log Pro one-time unlock $4.99 (StoreKit non-consumable <bundle>.pro); Apple Small Business Program (15%)

### Free vs Pro
| | Free | Pro ($4.99 once) |
|---|---|---|
| Voice logging (offline reader) | Unlimited | Unlimited |
| Smart AI messages (Claude) | 15 per day, then offline reader | Unlimited (150/day fair use) |
| Next-time targets, warm-up/work sets, light days | Yes | Yes |
| Edit/delete any set by voice, tap-to-focus | Yes | Yes |
| Exercise library (176 + your own names) | Yes | Yes |
| iCloud sync, backup/import | Yes | Yes |
| History | Last 30 days | Everything |
| Progress charts per lift | — | Yes |
- Upgrade prompts: "Unlock Pro" button in the reply card when the 15 messages run out; teasers on History (older workouts) and on each lift (chart); Settings → Unlock Pro / Restore Purchase
- No subscription, no ads, no account; one purchase per Apple ID (Family Sharing optional)

- Est. Claude cost: ~$0.05–$0.30 per user per month (Haiku: $0.10 / $0.50 per million input/output tokens)
- Owner uses a Windows PC and an iPhone 13 (no Apple Intelligence, so no on-device Apple AI)
- Claude version stays in use while building (stores in Claude account + Safari)
- App Store version matches Claude version v21 (checked Dec 9 against the live iPhone version: same tools, same 176-exercise library) (incl. exercise library): opens on Workout (no setup screen), edit/delete any set by voice, exact new names, tap-to-focus voice editing, summaries with targets
- Not in 1.0: Siri/App Shortcuts, Apple Watch, App Attest
- Growth idea: short TikTok/Reels clips of hands-free voice logging (Liftoff grew mainly through organic TikTok)

## Future (not started)
- Optional: Apple on-device AI (Foundation Models) for iPhone 15 Pro+ to cut Claude costs
- Possible later: hide examples after first week, PR badges
