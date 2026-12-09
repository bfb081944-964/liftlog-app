# Lift Log: from zero to the App Store (Windows PC, no Mac)

Everything happens in a web browser on your PC, plus your iPhone for testing. GitHub's Macs build the app for you.

## What it costs

| Item | Cost |
|---|---|
| Apple Developer Program | $99 USD / year |
| GitHub (private repo + Mac builds) | Free |
| Server (Cloudflare Workers + D1) | Free |
| Claude API (Haiku) | About $0.05–$0.30 per user per month. Set a monthly limit. |
| What you charge | Free download + **Lift Log Pro** one-time unlock, $4.99 (change any time) |

## 1. Create the accounts

1. **Apple Developer Program**: https://developer.apple.com/programs/enroll — enroll as an individual (fastest) or a company (needs a D-U-N-S number).
2. **GitHub**: https://github.com/signup
3. **Claude Console**: https://console.anthropic.com → add billing → **Limits**: set a monthly spend limit (e.g. $10) → **API Keys → Create key**. Copy the key somewhere safe.
4. **Cloudflare**: https://dash.cloudflare.com/sign-up (free plan, no card needed).

## 2. Put the code on GitHub

1. GitHub → **New repository** → name `liftlog` → **Private** → Create.
2. On your PC, right-click `liftlog-app.zip` → **Extract All**.
3. On the new repo page click **uploading an existing file**, open the extracted `liftlog-app` folder, select **everything inside it** (including the `.github` folder) and drag it into the browser → **Commit changes**.
   - Windows hides folders starting with a dot in some views. If `.github` didn't upload: **Add file → Create new file**, type `.github/workflows/ios-testflight.yml` as the name, paste that file's contents (open it with Notepad), commit. Repeat for `worker-tests.yml`.

## 3. Start the server on Cloudflare (free; holds your Claude key)

1. **Database**: Cloudflare dashboard → **Storage & Databases → D1** → **Create** → name `liftlog` → Create. Open it → **Console** → paste the contents of `worker/schema.sql` → **Execute**.
2. **Worker**: **Workers & Pages → Create → Worker** (start from "Hello World") → name `liftlog-api` → **Deploy**.
3. **Code**: on the worker → **Edit code** → delete everything → paste the whole of `worker/worker.js` (open it with Notepad) → **Deploy**.
4. **Connect the database**: worker → **Settings → Bindings → Add → D1 database** → Variable name `DB` → database `liftlog` → Save.
5. **Secrets**: worker → **Settings → Variables and Secrets → Add**:
   - Type **Secret**, name `ANTHROPIC_API_KEY`, value = your Claude key
   - Type **Secret**, name `APP_SECRET`, value = any random text, 40+ characters (e.g. from https://www.random.org/strings)
   - Optional (type Text): `DAILY_TURNS` (default 150 voice messages per person per day), `GLOBAL_DAILY_CALLS` (default 20000), `MODEL` (default `claude-haiku-5-5`)
6. Open `https://liftlog-api.YOUR-NAME.workers.dev/healthz` — it should show `{"ok":true}`. That address (without `/healthz`) is your **API_BASE_URL**.

## 4. Apple setup (developer.apple.com, in the browser)

Pick a bundle ID, e.g. `com.yourname.liftlog`. Use it everywhere below.

1. **Team ID**: https://developer.apple.com/account → Membership details → **Team ID**.
2. **iCloud container**: Certificates, IDs & Profiles → **Identifiers** → **+** → **iCloud Containers** → identifier `iCloud.com.yourname.liftlog`.
3. **App ID**: Identifiers → **+** → **App IDs** → App → Explicit Bundle ID `com.yourname.liftlog` → tick **iCloud** (choose *Include CloudKit support*, then **Edit** and select the container from step 2) and **Push Notifications** → Register.
4. **App record**: https://appstoreconnect.apple.com → **Apps → + → New App** → iOS · Name "Lift Log" (if taken, "Lift Log – Voice Gym Log") · your bundle ID · SKU `liftlog`.
5. **API key for GitHub**: App Store Connect → **Users and Access → Integrations → App Store Connect API** → **Generate API Key** → name `GitHub` · Access **Admin** → download the `.p8` file (only downloadable once). Note the **Key ID** and **Issuer ID** on that page.
6. **Paid apps agreement**: App Store Connect → **Business** → accept the **Paid Apps** agreement and add your bank and tax details (needed to sell Pro).
7. **Small Business Program** (Apple keeps 15% instead of 30%): https://developer.apple.com/app-store/small-business-program/ → Enroll.

## 5. Tell GitHub your settings

Repo → **Settings → Secrets and variables → Actions**.

**Secrets** tab → **New repository secret** for each:

| Name | Value |
|---|---|
| `TEAM_ID` | Team ID from step 4.1 |
| `ASC_KEY_ID` | Key ID from step 4.5 |
| `ASC_ISSUER_ID` | Issuer ID from step 4.5 |
| `ASC_KEY_P8` | Open the `.p8` file with Notepad and paste **all** of it, including the BEGIN/END lines |

**Variables** tab → **New repository variable** for each:

| Name | Value |
|---|---|
| `BUNDLE_ID` | `com.yourname.liftlog` |
| `API_BASE_URL` | Your worker address, e.g. `https://liftlog-api.yourname.workers.dev` |
| `PRIVACY_URL` | Public link to your privacy policy (step 6) |

## 6. Publish the privacy policy

Apple requires a public link. Fill in your name and email in `docs/PRIVACY_POLICY.md`, then publish it as a public web page (a public Notion or Google Docs page works, or ask Claude to publish it). Put the link in `PRIVACY_URL`.

## 7. First build → TestFlight

1. GitHub repo → **Actions** → **iOS → TestFlight** → **Run workflow** → iCloud database **Development** → Run.
2. It takes 15–30 minutes. Green tick = uploaded. Red cross = open it and send the error to Claude.
3. App Store Connect → your app → **TestFlight**. When the build shows "Ready to Test", add yourself under **Internal Testing**.
4. On your iPhone install **TestFlight** from the App Store, accept the invite, install Lift Log.
5. Bring your history over: in the Claude version → Settings → **Copy backup**; in the new app → Settings → **Import from Lift Log (Claude version)** → paste.

## 8. Turn on iCloud sync for real users (one time)

1. In the TestFlight app, log a workout with a warm-up set and a work set, mark a light day, and set a progression style for one lift.
2. https://icloud.developer.apple.com → **CloudKit Database** → your container → **Deploy Schema Changes…** → Deploy to Production.
3. From now on run the workflow with iCloud database **Production**.

## 9. Set up Pro and submit

1. Run the workflow with **Production**.
2. App Store Connect → your app → **Pricing and Availability** → price **Free**.
3. App Store Connect → your app → **Monetization → In-App Purchases → +** → type **Non-Consumable**:
   - Reference name `Lift Log Pro` · Product ID **`com.yourname.liftlog.pro`** (your bundle ID + `.pro`, exactly)
   - Price **$4.99** · Display name "Lift Log Pro" · Description "Unlimited smart voice, full history and progress charts."
   - Review screenshot: a screenshot of the Pro screen (Settings → Unlock Pro) · Save
   - Test it first: TestFlight builds use Apple's sandbox, so buying Pro there is free.
4. On the version page, under **In-App Purchases**, add Lift Log Pro so it's reviewed with the app.
5. Fill in the listing from `docs/APP_STORE.md` (text, keywords, privacy answers, review notes).
6. **Screenshots**: on your iPhone (TestFlight build) take 3–5 screenshots (Workout with sets, the reply card, History, a lift's chart). App Store Connect asks for a large-iPhone size; send your iPhone 13 screenshots to Claude to resize them to fit.
7. **Build** → pick the newest → **Add for Review** → **Submit**. Review usually takes 1–3 days.

## Updating the app later

Change code (or ask Claude to) → commit to GitHub → **Actions → iOS → TestFlight → Run workflow** (Production).

## If something goes wrong

| Message | Fix |
|---|---|
| `Missing TEAM_ID` (or another name) | Add it in step 5 (secrets vs variables matter). |
| `No profiles for '...'` / iCloud container errors | Steps 4.2 and 4.3: the App ID needs iCloud with the container selected, and Push Notifications. |
| `ASC_KEY_P8 should be the whole .p8 file` | Re-paste the key including the `-----BEGIN PRIVATE KEY-----` lines. |
| `/healthz` works but the app says it can't reach the internet | Check `API_BASE_URL` (no `/healthz`, no trailing slash) and that `DB`, `ANTHROPIC_API_KEY` and `APP_SECRET` are set on the worker. |
| App says "Daily AI limit reached" | Raise `DAILY_TURNS` on the worker. |
| Workouts don't sync between devices | Same Apple ID on both, iCloud on, and step 8 done. |
