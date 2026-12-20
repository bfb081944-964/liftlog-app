# GymTalk: security and spend safety

## Spend limits (most you can ever be charged)
| Layer | Setting |
|---|---|
| Anthropic prepaid credits | Auto-reload **off**. Credits bought: $50. When they run out, AI stops; the app keeps working in simple mode. |
| Anthropic workspace "GymTalk" | Monthly spend limit $40. Email alerts at $10 and $25. Rate limits: Sonnet 20/min, Haiku 60/min. |
| Anthropic organization | Monthly spend limit $50. |
| Server budgets | `DAILY_BUDGET_USD` = 2 (whole app per day), `MONTHLY_BUDGET_USD` = 60 (whole app per calendar month), `INSTALL_DAILY_USD` = 0.30 (one phone per day). Before every AI call the server reserves the most that call could possibly cost (every byte billed as a token, the longest reply), so spend can never pass these. |
| Kill switch | `AI_ENABLED` = off → AI stops in seconds. |
| Cloudflare | Workers **Free** plan only (limits fail, never bill). |
| GitHub | Actions budget $0 with "Stop usage" on. |

## Server variables (Cloudflare → Worker → Settings → Variables and Secrets)
| Name | Type | Value |
|---|---|---|
| ANTHROPIC_API_KEY | Secret | Key from the **GymTalk** workspace only |
| APP_SECRET | Secret | 64 random hex characters (PowerShell line below) |
| MODEL | Text | claude-sonnet-5-5 |
| LOG_MODEL | Text | claude-haiku-5-5 |
| AI_ENABLED | Text | on |
| DAILY_BUDGET_USD | Text | 2 |
| MONTHLY_BUDGET_USD | Text | 60 (keep it below the Claude Console monthly limit) |
| INSTALL_DAILY_USD | Text | 0.30 |
| COACH_DAILY | Text | 30 |
| GLOBAL_DAILY_CALLS | Text | 6000 |
| COACH_MAX_TOKENS | Text | 1500 |
| ALERT_URL | Text | Optional: an ntfy.sh topic URL; you get a phone alert when the daily budget is reached |

Make APP_SECRET on Windows (PowerShell):
```
$b=New-Object byte[] 32; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); ($b|%{$_.ToString('x2')}) -join ''
```

## Accounts
- [ ] Two-factor (passkey or authenticator app) on Apple ID, GitHub, Cloudflare, Anthropic, Google. Recovery codes saved offline.
- [ ] GitHub: secret scanning + push protection on; workflows need approval for outside contributors; protect tags `v*`.
- [ ] One key per purpose. Never paste keys in chat, email or the repo.
- [ ] Rotate the Anthropic key, APP_SECRET and the App Store Connect key every 6 months.

## Weekly
- [ ] Anthropic Console → Usage: check spend.

## If something goes wrong
**Bill climbing or Anthropic key leaked**
1. Cloudflare: `AI_ENABLED` = off → Deploy.
2. Anthropic Console → API Keys → disable the key.
3. Create a new key in the GymTalk workspace → put it in Cloudflare.
4. Check Usage to see when it started. Turn AI back on.

**APP_SECRET leaked**
1. Change it in Cloudflare. Every app re-registers by itself.
2. If needed, raise `GLOBAL_REGISTRATIONS` for that day.

**App Store Connect key leaked**
1. App Store Connect → Users and Access → Integrations → Revoke.
2. New key → update GitHub secrets ASC_KEY_P8 / ASC_KEY_ID.

**Any incident**
- Write one line in an incident log: date, what happened, what data. (Quebec Law 25 requires an incident register.)
- If there's a real risk of significant harm to users, report to the Privacy Commissioner of Canada and tell affected users.

## Built in
- The Anthropic key lives only on the server; never in the app or the repo.
- HTTPS only; the build refuses a non-https server address.
- Daily dollar budget, per-phone budget, call caps, registration caps (per network and global), kill switch.
- No user text is logged or stored on the server; network addresses are stored only as a scrambled code; counts deleted after 7 days.
- One-time consent before anything goes to the AI; simple mode without AI.
- Siri on a locked phone can log and answer, but can't edit or delete sets.
- "Delete all my data" also removes backup files and saved questions.
- Keychain token stays on this device only.
- GitHub Actions pinned to exact versions, read-only permissions.
