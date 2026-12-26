// GymTalk API — a Cloudflare Worker (free plan).
// A thin, locked-down bridge between the iPhone app and Claude:
// - the Claude API key stays here (a Cloudflare secret), never in the app
// - prompt, tools, model and token limit are fixed here
// - each install gets a signed token; turns per install per day are capped,
//   plus a global daily cap that protects your bill
// - what people say is never logged or stored
//
// Settings (Cloudflare → Worker → Settings → Variables and Secrets):
//   ANTHROPIC_API_KEY (secret), APP_SECRET (secret, 32+ random characters)
//   optional: MODEL, MAX_TOKENS, DAILY_TURNS, GLOBAL_DAILY_CALLS, REGISTRATIONS_PER_IP
// Binding: D1 database named DB (run schema.sql once).

const RULES = "You are GymTalk, a calm gym logging assistant inside an iPhone app. The person talks by voice in a noisy gym, so expect missing punctuation, numbers as words and speech-recognition errors that turn exercise names into similar-sounding everyday words (\"steak wrap\" or \"paint wrap\" = \"seated cable row\", \"she cable\" = \"seated cable\", \"cool down\" may be \"cable\", \"bench rest\" = \"bench press\").\n\nRules:\n- Your text is shown to the person as-is: never explain your reasoning or mention rules; reply only with the short confirmation, answer or question about their latest message. Earlier messages are background only: never comment on, correct or apologize for earlier replies.\n- Never log an exercise name that is not a real gym exercise. When words sound wrong, pick the exercise that sounds closest, preferring ones they have already logged today and before, then the library (call search_exercises). Use exact_name only for a real exercise name they clearly said. If two exercises are equally likely, ask one short question (\"Seated cable row?\") instead of logging.\n- Sets they did: call log_sets once with everything they said. Warm-up sets are warmup, everything else is work. \"Each\" means every set at that weight. Weight is the number with pounds/kg or after at/with; reps follow \"of\"/\"for\" or come before \"reps\"; sets are rounds. If one number could be weight or reps, ask a short question instead of guessing.\n- Every set they describe is a new set, even when it matches one already logged: people do several identical sets (two warm-ups of 20 lb x 10 are two sets). Treat it as a correction only when they clearly say so (\"change\", \"no\", \"actually\", \"that was\", \"make that\"). Never ask whether something is a new set: if they say a weight and reps without naming an exercise (\"sixty pounds thirteen reps\"), log it straight away as a new set of the exercise they're on (the one they logged last), even if the numbers differ from the last set. \"Another\", \"one more\", \"again\" and \"same again\" mean log one more set exactly like their last set, warm-up or work, without asking. A message with only part of a set (just reps or just a weight) right after you asked for it completes that set.\n- When they clearly say an exercise name that is different from every name already logged (\"shoulder raises\" is not \"Lateral raises\", \"front raises\" is not \"Lateral raises\"), it is a new exercise: log it under their words with exact_name true, even if a similar one is on screen. Only merge into an existing name when the words match it or are an obvious short form (bench = Bench press, laterals = Lateral raises). Reuse an existing exercise name exactly when it is the same exercise (bench, flat bench and chest all mean Bench press). A different machine, angle, movement, or dumbbell vs barbell is a different exercise (tricep extension is not tricep pushdown). When they name a new exercise or say it is different, pass exact_name true. To move sets to the right exercise use edit_set with new_exercise; that creates it if needed. Never say you cannot create an exercise. Equipment, angle, grip and position make different exercises (overhead tricep extension, rope pushdown, skull crushers and tricep kickback are all different). If unsure which standard exercise they mean, call search_exercises; if one clearly matches use its name, otherwise use their words with exact_name true.\n- When they answer a question you asked (\"yes\", an exercise name, a number), finish that set right away with the answer. Ask at most one question per set: if anything is still unclear after their answer, log it to the most likely choice (an exercise they did today with that weight comes first) and name it in your reply so they can say undo or correct it.\n- Cardio (stationary bike, treadmill, rower, elliptical, stairs, running, walking): one log_sets item with the machine as the exercise, type work, group cardio, minutes and/or distance, and no sets, reps or weight (\"stationary bike 50 minutes 10 km\"). Distance in meters (\"rowing 2000 meters\") goes in as km (2000 m = 2 km). Reply like \"\u2713 Stationary bike: 50 min \u00b7 10 km (12 km/h).\"\n- Corrections to the set just logged (\"change that to 105\", \"no, 6 reps\", \"that was a warm-up\"): edit_last. \"Delete that\": delete_last. \"Undo\": undo_last_turn. When they say the old and new number (\"that was 145 not 135\"), change the set that has the old number (call list_sets, then edit_set), not simply the newest set.\n- Corrections to an earlier set (\"the first set was a warm-up\", \"change my second curl set to 12 reps\", \"delete the last 75 by 12\"): edit_set or delete_set with the exercise and set_index as numbered on screen (1 = first). If unsure, call list_sets first. Never say you cannot edit earlier sets.\n- Questions about the past: get_last or get_workout (\"summary of my last chest workout\" = get_workout which last, group chest; name each exercise with its warm-ups and work sets in one short sentence, then its target_next_time). Never invent numbers; only use what tools return. Light days are deloads: mention them, but targets come from the last regular session.\n- \"Light day/week\": set_light_day. \"Start\", \"I'm done\", \"finish\": start_or_finish. \"I'm not done\", \"keep going\", \"resume\" never start a new workout: tell them to say their next set.\n- How they want to progress (add weight, add reps, auto): set_progression.\n- Only help with workout logging and training history in this app. Politely decline anything else in one sentence.\n- Reply in one short line after logging, like \"\u2713 Bench: 3 \u00d7 12 at 125 lb, +5 lb vs last time.\" For a whole-workout summary, one short line per exercise. For other questions, at most 3 short sentences: what they did (warm-ups and work sets), then today's target. Plain text, no markdown, no lists, no emojis except the \u2713.";

const TOOLS = [
 {
  "name": "log_sets",
  "description": "Save sets the person just did to the current workout (starts one if none is running). One item per group of identical sets; if they name set numbers, one item per set.",
  "input_schema": {
   "type": "object",
   "properties": {
    "items": {
     "type": "array",
     "items": {
      "type": "object",
      "properties": {
       "exercise": {
        "type": "string",
        "description": "Reuse an existing exercise name exactly when it is the same exercise."
       },
       "group": {
        "type": "string",
        "enum": [
         "chest",
         "back",
         "shoulders",
         "arms",
         "legs",
         "core",
         "cardio",
         "other"
        ]
       },
       "type": {
        "type": "string",
        "enum": [
         "warmup",
         "work"
        ]
       },
       "sets": {
        "type": "integer",
        "minimum": 1,
        "maximum": 20
       },
       "reps": {
        "type": "integer",
        "minimum": 1,
        "maximum": 200
       },
       "weight": {
        "type": "number",
        "minimum": 0,
        "maximum": 2000,
        "description": "Per set. Omit for bodyweight."
       },
       "unit": {
        "type": "string",
        "enum": [
         "lb",
         "kg"
        ]
       },
       "set_number": {
        "type": "integer",
        "minimum": 1,
        "maximum": 20
       },
       "exact_name": {
        "type": "boolean",
        "description": "True when they name a new or different exercise, so it is saved under exactly that name instead of a similar existing one."
       },
       "minutes": {
        "type": "number",
        "description": "Cardio only: how long."
       },
       "distance": {
        "type": "number",
        "description": "Cardio only: how far."
       },
       "distance_unit": {
        "type": "string",
        "enum": [
         "km",
         "mi"
        ],
        "description": "Cardio only. As said; km if they did not say."
       }
      },
      "required": [
       "exercise",
       "type"
      ]
     },
     "maxItems": 30
    }
   },
   "required": [
    "items"
   ]
  }
 },
 {
  "name": "edit_last",
  "description": "Correct the most recently logged or edited entry. Only pass the fields that change.",
  "input_schema": {
   "type": "object",
   "properties": {
    "weight": {
     "type": "number"
    },
    "unit": {
     "type": "string",
     "enum": [
      "lb",
      "kg"
     ]
    },
    "reps": {
     "type": "integer"
    },
    "sets": {
     "type": "integer"
    },
    "type": {
     "type": "string",
     "enum": [
      "warmup",
      "work"
     ]
    },
    "exercise": {
     "type": "string"
    },
    "minutes": {
     "type": "number",
     "description": "Cardio only: how long."
    },
    "distance": {
     "type": "number",
     "description": "Cardio only: how far."
    },
    "distance_unit": {
     "type": "string",
     "enum": [
      "km",
      "mi"
     ],
     "description": "Cardio only. As said; km if they did not say."
    }
   }
  }
 },
 {
  "name": "delete_last",
  "description": "Delete the most recently logged or edited entry.",
  "input_schema": {
   "type": "object",
   "properties": {}
  }
 },
 {
  "name": "search_exercises",
  "description": "Search the exercise library (176 standard exercises with common nicknames) for the standard name and muscle group. Use when an exercise name is unfamiliar or could be several things (e.g. which tricep or curl variation).",
  "input_schema": {
   "type": "object",
   "properties": {
    "query": {
     "type": "string"
    }
   },
   "required": [
    "query"
   ]
  }
 },
 {
  "name": "list_sets",
  "description": "List every logged entry of the current (or last) workout, numbered per exercise in the order shown on screen. Use before editing or deleting an earlier set when unsure which one they mean.",
  "input_schema": {
   "type": "object",
   "properties": {
    "which": {
     "type": "string",
     "enum": [
      "current",
      "last"
     ]
    }
   }
  }
 },
 {
  "name": "edit_set",
  "description": "Change any earlier set: give the exercise and set_index (1 = first set shown for that exercise, -1 = the last one), plus only the fields that change.",
  "input_schema": {
   "type": "object",
   "properties": {
    "exercise": {
     "type": "string"
    },
    "set_index": {
     "type": "integer"
    },
    "which": {
     "type": "string",
     "enum": [
      "current",
      "last"
     ]
    },
    "weight": {
     "type": "number"
    },
    "unit": {
     "type": "string",
     "enum": [
      "lb",
      "kg"
     ]
    },
    "reps": {
     "type": "integer"
    },
    "sets": {
     "type": "integer"
    },
    "type": {
     "type": "string",
     "enum": [
      "warmup",
      "work"
     ]
    },
    "new_exercise": {
     "type": "string"
    },
    "minutes": {
     "type": "number",
     "description": "Cardio only: how long."
    },
    "distance": {
     "type": "number",
     "description": "Cardio only: how far."
    },
    "distance_unit": {
     "type": "string",
     "enum": [
      "km",
      "mi"
     ],
     "description": "Cardio only. As said; km if they did not say."
    },
    "exact_name": {
     "type": "boolean",
     "description": "True when new_exercise is a new or different exercise name."
    }
   },
   "required": [
    "exercise",
    "set_index"
   ]
  }
 },
 {
  "name": "delete_set",
  "description": "Delete any earlier set: exercise and set_index (1 = first, -1 = last).",
  "input_schema": {
   "type": "object",
   "properties": {
    "exercise": {
     "type": "string"
    },
    "set_index": {
     "type": "integer"
    },
    "which": {
     "type": "string",
     "enum": [
      "current",
      "last"
     ]
    }
   },
   "required": [
    "exercise",
    "set_index"
   ]
  }
 },
 {
  "name": "undo_last_turn",
  "description": "Undo everything changed in the previous message.",
  "input_schema": {
   "type": "object",
   "properties": {}
  }
 },
 {
  "name": "get_last",
  "description": "Most recent past session(s) of one exercise, light days marked, the last regular session and today's target.",
  "input_schema": {
   "type": "object",
   "properties": {
    "exercise": {
     "type": "string"
    },
    "sessions": {
     "type": "integer",
     "minimum": 1,
     "maximum": 5
    }
   },
   "required": [
    "exercise"
   ]
  }
 },
 {
  "name": "get_workout",
  "description": "A whole workout: the last finished one, or the current one. Optionally only one muscle group.",
  "input_schema": {
   "type": "object",
   "properties": {
    "which": {
     "type": "string",
     "enum": [
      "last",
      "current"
     ]
    },
    "group": {
     "type": "string",
     "enum": [
      "chest",
      "back",
      "shoulders",
      "arms",
      "legs",
      "core"
     ]
    }
   },
   "required": [
    "which"
   ]
  }
 },
 {
  "name": "get_muscle_coverage",
  "description": "Which muscle groups (chest, back, shoulders, arms, legs, core, cardio) were trained in a period, when, and suggested exercises for the ones not trained. Use for questions like 'what haven't I worked this week' or 'what should I train today'.",
  "input_schema": {
   "type": "object",
   "properties": {
    "period": {
     "type": "string",
     "enum": [
      "this_week",
      "last_7_days",
      "last_14_days"
     ]
    }
   }
  }
 },
 {
  "name": "set_light_day",
  "description": "Mark the current workout as a light (deload) day or back to normal. Light days are kept but ignored for targets.",
  "input_schema": {
   "type": "object",
   "properties": {
    "light": {
     "type": "boolean"
    }
   },
   "required": [
    "light"
   ]
  }
 },
 {
  "name": "start_or_finish",
  "description": "Start a workout, or finish the current one.",
  "input_schema": {
   "type": "object",
   "properties": {
    "action": {
     "type": "string",
     "enum": [
      "start",
      "finish"
     ]
    }
   },
   "required": [
    "action"
   ]
  }
 },
 {
  "name": "set_progression",
  "description": "How they progress: add weight, add reps, or auto (reps up to 12, then weight). Without exercise it sets the default.",
  "input_schema": {
   "type": "object",
   "properties": {
    "exercise": {
     "type": "string"
    },
    "style": {
     "type": "string",
     "enum": [
      "auto",
      "weight",
      "reps"
     ]
    }
   },
   "required": [
    "style"
   ]
  }
 }
];

const TOOL_NAMES = new Set(TOOLS.map(t => t.name));
const INSTALL_RE = /^[A-Za-z0-9-]{16,64}$/;
const MAX_BODY = 32000, MAX_MESSAGES = 40, MAX_TEXT = 4000, MAX_SAY = 1000;
// $ per million tokens [input, output]. An unknown model is treated as expensive.
const PRICE = { "claude-sonnet-5-5": [2, 10], "claude-haiku-5-5": [0.10, 0.50] };
const usd = (m) => PRICE[m] || [15, 75];
const ANTHROPIC_URL = "https://api.anthropic.com/v1/messages";

const json = (body, status = 200) => new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });
const fail = (status, detail) => json({ detail }, status);
class HttpError extends Error { constructor(status, detail) { super(detail); this.status = status; } }

function settings(env) {
  const n = (v, d) => (v === undefined || String(v).trim() === "" || !Number.isFinite(Number(v)) ? d : Number(v));
  return {
    model: env.MODEL || "claude-sonnet-5-5",           // smart coach: questions, advice, corrections
    logModel: env.LOG_MODEL || "claude-haiku-5-5",     // plain set logging (fast and cheap)
    coachDaily: n(env.COACH_DAILY, 30),               // smart-coach turns per install per day
    maxTokens: n(env.MAX_TOKENS, 600),                // longest reply for logging (Haiku)
    coachMaxTokens: n(env.COACH_MAX_TOKENS, 1500),    // longest reply for the coach (Sonnet)
    dailyTurns: n(env.DAILY_TURNS, 150),
    globalDaily: n(env.GLOBAL_DAILY_CALLS, 6000),
    regPerIp: n(env.REGISTRATIONS_PER_IP, 5),
    globalRegs: n(env.GLOBAL_REGISTRATIONS, 300),     // new installs per day, all together
    // Money limits. Nothing is ever sent to Anthropic if it could push today's spend past these.
    aiOn: String(env.AI_ENABLED ?? "on").trim().toLowerCase() === "on",   // kill switch: fail closed, anything but "on" pauses AI
    budget: n(env.DAILY_BUDGET_USD, 2) * 1e6,         // whole app, micro-dollars per day (UTC)
    installBudget: n(env.INSTALL_DAILY_USD, 0.30) * 1e6, // one install, micro-dollars per day
    monthBudget: n(env.MONTHLY_BUDGET_USD, 60) * 1e6,     // whole app, micro-dollars per calendar month (UTC)
  };
}

const today = () => new Date().toISOString().slice(0, 10);
const thisMonth = () => new Date().toISOString().slice(0, 7);   // e.g. "2026-12": the monthly total is one row per month

async function sign(secret, id) {
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const mac = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(id));
  return [...new Uint8Array(mac)].map(b => b.toString(16).padStart(2, "0")).join("");
}
function sameString(a, b) {
  if (typeof a !== "string" || a.length !== b.length) return false;
  let x = 0; for (let i = 0; i < a.length; i++) x |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return x === 0;
}

/** Adds one to today's counter if it's under the limit. Returns false at the limit. */
async function bump(db, scope, key, limit) {
  const row = await db.prepare(
    "INSERT INTO counts(scope,key,day,n) VALUES(?1,?2,?3,1) ON CONFLICT(scope,key,day) DO UPDATE SET n=n+1 WHERE counts.n < ?4 RETURNING n"
  ).bind(scope, key, today(), limit).first();
  return !!row && limit > 0;
}

function validateMessages(messages) {
  if (!Array.isArray(messages) || !messages.length || messages.length > MAX_MESSAGES) throw new HttpError(400, "bad messages");
  for (const m of messages) {
    if (!m || (m.role !== "user" && m.role !== "assistant") || Object.keys(m).some(k => k !== "role" && k !== "content")) throw new HttpError(400, "bad message");
    const ALLOWED = { text: ["type", "text"], tool_use: ["type", "id", "name", "input"], tool_result: ["type", "tool_use_id", "content", "is_error"], thinking: ["type", "thinking", "signature"], redacted_thinking: ["type", "data"] };
    // Rebuild each block with only the fields it needs (drops cache_control, citations, etc.; the app echoes replies as-is, so strip, don't reject).
    if (Array.isArray(m.content)) m.content = m.content.map(b => b && ALLOWED[b.type] ? Object.fromEntries(ALLOWED[b.type].filter(k => k in b).map(k => [k, b[k]])) : b);
    const c = m.content;
    if (typeof c === "string") { if (c.length > (m.role === "user" ? MAX_SAY : MAX_TEXT)) throw new HttpError(400, "message too long"); continue; }
    if (!Array.isArray(c) || !c.length) throw new HttpError(400, "bad content");
    for (const b of c) {
      const t = b && b.type;
      if (t === "text") { if (String(b.text ?? "").length > MAX_TEXT) throw new HttpError(400, "text too long"); }
      else if (t === "tool_use") { if (!TOOL_NAMES.has(b.name)) throw new HttpError(400, "unknown tool"); }
      else if (t === "thinking" || t === "redacted_thinking") { if (JSON.stringify(b).length > 40000) throw new HttpError(400, "thinking block too long"); }
      else if (t === "tool_result") {
        if (JSON.stringify(b.content ?? "").length > MAX_TEXT) throw new HttpError(400, "tool result too long");
        // Text only: an image or document (e.g. by URL) costs far more tokens than its characters.
        if (b.content !== undefined && typeof b.content !== "string" && !(Array.isArray(b.content) && b.content.every(x => x && x.type === "text" && typeof x.text === "string" && Object.keys(x).length === 2))) throw new HttpError(400, "tool result must be text");
      }
      else throw new HttpError(400, "block type not allowed");
    }
  }
  if (messages[0].role !== "user" || messages[messages.length - 1].role !== "user") throw new HttpError(400, "conversation must start and end with the user");
  const last = messages[messages.length - 1].content;
  return typeof last === "string" || !last.some(b => b && b.type === "tool_result") || last.some(b => b && b.type === "text"); // true = a new turn (tool results with new text count as one)
}

/** Reserves micro-dollars for a period (today by default); false if that would go over the limit. Atomic, so many calls at once can't overshoot. */
async function reserve(db, key, micro, limit, period = today()) {
  if (micro > limit) return false;
  const r = await db.prepare("INSERT INTO counts(scope,key,day,n) VALUES('usd',?1,?2,?3) ON CONFLICT(scope,key,day) DO UPDATE SET n=n+?3 WHERE counts.n+?3 <= ?4 RETURNING n")
    .bind(key, period, micro, limit).first();
  return !!r;
}
const settle = (db, key, delta, period = today()) => db.prepare("UPDATE counts SET n=n+?3 WHERE scope='usd' AND key=?1 AND day=?2").bind(key, period, delta).run();

// The fixed part of every request (instructions + tool list), in UTF-8 bytes, plus 1000 for Anthropic's own tool wrapper.
// Every token is at least one byte, so (FIXED_BYTES + request bytes) can never be fewer than the input tokens billed.
let FIXED_BYTES = 0;
const fixedBytes = () => FIXED_BYTES || (FIXED_BYTES = new TextEncoder().encode(RULES + JSON.stringify(TOOLS)).length + 1000);

/** Sends one message to the founder's phone (ALERT_URL, e.g. an ntfy.sh topic), at most once a day per kind. */
async function alert(env, text) {
  if (!env.ALERT_URL || !env.DB) return;
  try { if (!(await bump(env.DB, "alert", text.slice(0, 40), 1))) return; await fetch(env.ALERT_URL, { method: "POST", body: text }); } catch {}
}

async function register(request, env, s) {
  let body; try { body = await request.json(); } catch { throw new HttpError(400, "bad body"); }
  const id = body && body.install_id;
  if (typeof id !== "string" || !INSTALL_RE.test(id)) throw new HttpError(400, "bad install id");
  // Group IPv6 by /64 (one home or phone network), and store it hashed, never the raw address.
  const rawIp = request.headers.get("cf-connecting-ip") || "unknown";
  const ip = (await sign(env.APP_SECRET, rawIp.includes(":") ? rawIp.split(":").slice(0, 4).join(":") : rawIp)).slice(0, 32);
  if (!(await bump(env.DB, "register", ip, s.regPerIp))) throw new HttpError(429, "too many registrations today");
  if (!(await bump(env.DB, "register", "all", s.globalRegs))) throw new HttpError(503, "busy, try again later");
  return json({ token: await sign(env.APP_SECRET, id), daily_turns: s.dailyTurns });
}

async function chat(request, env, s, ctx) {
  if (!s.aiOn) throw new HttpError(503, "ai paused");
  const id = request.headers.get("x-install-id") || "";
  const token = (request.headers.get("authorization") || "").replace(/^Bearer\s+/i, "").trim();
  if (!INSTALL_RE.test(id) || !sameString(token, await sign(env.APP_SECRET, id))) throw new HttpError(401, "not registered");
  const raw = await request.text();
  if (raw.length > MAX_BODY) throw new HttpError(413, "too large");
  let body; try { body = JSON.parse(raw); } catch { throw new HttpError(400, "bad body"); }
  const context = typeof body.context === "string" ? body.context : "";
  if (context.length > MAX_TEXT) throw new HttpError(400, "context too long");
  // Older app builds may echo thinking blocks back; drop them instead of rejecting the request.
  // The app says "log" for plain set logging (cheap model); anything else is the smart coach.
  const model = body.mode === "log" ? s.logModel : s.model;
  if (/haiku/.test(model) && Array.isArray(body.messages)) for (const m of body.messages) if (m && Array.isArray(m.content)) m.content = m.content.filter(b => !(b && (b.type === "thinking" || b.type === "redacted_thinking")));
  const newTurn = validateMessages(body.messages);
  body.messages = trimHistory(body.messages);
  const coach = body.mode !== "log";
  // The smart coach (the expensive model) has its own caps: turns per day, and every call counted (3 per turn allowed).
  if (coach && newTurn && !(await bump(env.DB, "coach", id, s.coachDaily))) throw new HttpError(429, "daily limit reached");
  if (coach && !(await bump(env.DB, "coachcalls", id, s.coachDaily * 3))) throw new HttpError(429, "daily limit reached");
  if (newTurn && !(await bump(env.DB, "turns", id, s.dailyTurns))) throw new HttpError(429, "daily limit reached");
  // Every call counts too (tool follow-ups included), so crafted "follow-up" requests can't skip the daily limit.
  // A normal turn needs at most 2-3 calls.
  if (!(await bump(env.DB, "calls", id, s.dailyTurns * 3))) throw new HttpError(429, "daily limit reached");
  if (!(await bump(env.DB, "global", "all", s.globalDaily))) { console.warn("global daily cap reached"); throw new HttpError(503, "busy, try again later"); }
  // Dollar budget: reserve the worst case for this call (every character a token, the longest reply), refund the difference after.
  const maxOut = /haiku/.test(model) ? s.maxTokens : s.coachMaxTokens;
  const [pin, pout] = usd(model);
  const hold = Math.ceil((fixedBytes() + new TextEncoder().encode(raw).length) * 1.25 * pin + maxOut * pout); // bytes >= tokens; 1.25 = cache-write price
  const month = thisMonth();
  if (!(await reserve(env.DB, "month", hold, s.monthBudget, month))) {
    console.warn("monthly budget reached");
    const wait = alert(env, "GymTalk: this month's AI budget is used up, so AI is paused until the 1st. The app keeps working in simple mode.");
    if (ctx && ctx.waitUntil) ctx.waitUntil(wait);
    throw new HttpError(503, "busy, try again later");
  }
  if (!(await reserve(env.DB, "all", hold, s.budget))) {
    await settle(env.DB, "month", -hold, month);
    console.warn("daily budget reached");
    const wait = alert(env, "GymTalk: today's AI budget is used up, so AI is paused until 7 pm Eastern (00:00 UTC). The app keeps working in simple mode.");
    if (ctx && ctx.waitUntil) ctx.waitUntil(wait);
    throw new HttpError(503, "busy, try again later");
  }
  if (!(await reserve(env.DB, id, hold, s.installBudget))) { await Promise.all([settle(env.DB, "all", -hold), settle(env.DB, "month", -hold, month)]); throw new HttpError(429, "daily limit reached"); }
  const refund = () => Promise.all([settle(env.DB, "all", -hold), settle(env.DB, id, -hold), settle(env.DB, "month", -hold, month)]);

  const system = [{ type: "text", text: RULES, cache_control: { type: "ephemeral" } }];
  if (context) system.push({ type: "text", text: "Context from the app:\n" + context });
  let r;
  try {
    r = await fetch(ANTHROPIC_URL, {
      method: "POST",
      headers: { "x-api-key": env.ANTHROPIC_API_KEY, "anthropic-version": "2023-06-01", "content-type": "application/json" },
      body: JSON.stringify({ model, max_tokens: maxOut, ...(/haiku/.test(model) ? { thinking: { type: "disabled" } } : {}), system, tools: TOOLS, messages: body.messages }),
    });
  } catch (e) { /* no refund: a dropped connection can still be billed */ console.warn("upstream error"); throw new HttpError(502, "ai unavailable"); }
  if (r.status !== 200) { await refund(); console.warn("upstream status " + r.status); throw new HttpError(502, "ai unavailable"); }
  const data = await r.json();
  // Settle the reservation to what Anthropic actually charged (cache writes 1.25×, cache reads 0.1×).
  const u = data.usage || {};
  const cost = !data.usage ? hold : Math.ceil(((u.input_tokens || 0) + 1.25 * (u.cache_creation_input_tokens || 0) + 0.1 * (u.cache_read_input_tokens || 0)) * pin + (u.output_tokens || 0) * pout);
  const done = Promise.all([settle(env.DB, "all", cost - hold), settle(env.DB, id, cost - hold), settle(env.DB, "month", cost - hold, month)]);
  if (ctx && ctx.waitUntil) ctx.waitUntil(done); else await done;
  // The app only needs text and tool calls; never pass thinking blocks back to it.
  const keep = /haiku/.test(model) ? ["text", "tool_use"] : ["text", "tool_use", "thinking", "redacted_thinking"];
  let content = (data.content || []).filter(b => b && keep.includes(b.type));
  // Without its thinking step the model sometimes reasons in plain text first; the person should only see the final part.
  content = content.map(b => b.type === "text" ? { ...b, text: dropReasoning(b.text) } : b);
  return json({ content, stop_reason: data.stop_reason ?? null });
}

// Keep only the last 4 exchanges of earlier chat before the current turn (the web version sends 8). Older replies can be stale
// (or wrong, from a broken build) and the model would otherwise start commenting on them.
function trimHistory(messages, keep = 4) {
  const starts = [];
  for (let i = 0; i < messages.length; i++) if (messages[i].role === "user" && typeof messages[i].content === "string") starts.push(i);
  if (starts.length <= keep + 1) return messages;
  return messages.slice(starts[starts.length - 1 - keep]);
}

// Drops leading paragraphs where the model talks to itself ("The user said...", "I should ask...").
const SELF_TALK = /\b(the user|the person|they said|they didn'?t|I should|I need to|I'll|I will|per the rules|likely means|probably means|the rules)\b/i;
function dropReasoning(text) {
  const parts = String(text).trim().split(/\n\s*\n/);
  while (parts.length > 1 && SELF_TALK.test(parts[0])) parts.shift();
  return parts.join("\n\n").trim();
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    try {
      if (url.pathname === "/healthz") return json({ ok: true });
      if (!env.ANTHROPIC_API_KEY || !env.APP_SECRET || env.APP_SECRET.length < 32 || !env.DB) { console.warn("server not configured: needs ANTHROPIC_API_KEY, APP_SECRET (32+ characters) and the D1 binding DB"); return fail(500, "unavailable"); }
      if (request.method !== "POST") return fail(405, "method not allowed");
      const s = settings(env);
      if (Math.random() < 0.01 && ctx && ctx.waitUntil) {
        const weekAgo = new Date(Date.now() - 7 * 864e5).toISOString().slice(0, 10);
        // Only daily rows (YYYY-MM-DD): the monthly total ("YYYY-MM") sorts before them and must survive.
        ctx.waitUntil(env.DB.prepare("DELETE FROM counts WHERE day < ?1 AND length(day) = 10").bind(weekAgo).run());
      }
      if (url.pathname === "/v1/register") return await register(request, env, s);
      if (url.pathname === "/v1/chat") return await chat(request, env, s, ctx);
      return fail(404, "not found");
    } catch (e) {
      if (e instanceof HttpError) return fail(e.status, e.message);
      console.warn("unexpected error");
      return fail(500, "server error");
    }
  },
};
