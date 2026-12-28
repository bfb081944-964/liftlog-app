"""Lift Log exercise library: one source of truth for both app versions.

Each entry: (standard name, muscle group, [other ways people say it]).
Rules: equipment, angle, grip and position make a DIFFERENT exercise
(incline vs flat, dumbbell vs barbell vs cable vs machine, overhead vs pushdown).
Run:  python3 tools/catalog.py  -> writes ios/LiftLog/Resources/exercises.json and prints stats.
"""
import json
import pathlib

C = [
    # ---------------- CHEST ----------------
    ("Bench press", "chest", ["bench", "flat bench", "barbell bench", "barbell bench press", "flat bench press", "flat barbell bench", "chest", "bench pres"]),
    ("Incline bench press", "chest", ["incline bench", "incline barbell bench", "incline barbell press", "incline press", "incline"]),
    ("Decline bench press", "chest", ["decline bench", "decline barbell bench", "decline press", "decline"]),
    ("Close-grip bench press", "arms", ["close grip bench", "close grip bench press", "cgbp", "narrow grip bench"]),
    ("Dumbbell bench press", "chest", ["dumbbell bench", "db bench", "flat dumbbell press", "dumbbell chest press", "flat dumbbell bench"]),
    ("Incline dumbbell press", "chest", ["incline dumbbell", "incline db press", "incline dumbbell bench", "incline dumbbell bench press"]),
    ("Decline dumbbell press", "chest", ["decline dumbbell", "decline dumbbell bench"]),
    ("Smith machine bench press", "chest", ["smith bench", "smith machine bench", "smith bench press"]),
    ("Incline Smith machine press", "chest", ["incline smith", "incline smith press", "smith incline press"]),
    ("Machine chest press", "chest", ["chest press", "chest press machine", "seated chest press", "machine press"]),
    ("Incline machine chest press", "chest", ["incline chest press", "incline machine press"]),
    ("Hammer Strength chest press", "chest", ["hammer strength press", "plate loaded chest press", "hammer chest press"]),
    ("Dumbbell fly", "chest", ["dumbbell flye", "db fly", "flat fly", "flat dumbbell fly", "dumbbell flies", "chest fly", "chest flies", "chest flys"]),
    ("Incline dumbbell fly", "chest", ["incline fly", "incline flye", "incline db fly"]),
    ("Cable fly", "chest", ["cable flye", "cable crossover", "crossover", "cable crossovers", "standing cable fly", "cable flight", "cable flights", "cable flies", "cable flys"]),
    ("Low-to-high cable fly", "chest", ["low to high fly", "low cable fly", "upward cable fly"]),
    ("High-to-low cable fly", "chest", ["high to low fly", "high cable fly", "downward cable fly"]),
    ("Pec deck", "chest", ["pec deck fly", "machine fly", "chest fly machine", "butterfly", "pec fly", "peck deck", "peck deck fly", "pec dec", "peck deck machine"]),
    ("Push-ups", "chest", ["pushup", "push up", "press up"]),
    ("Incline push-ups", "chest", ["incline pushup", "incline push up"]),
    ("Decline push-ups", "chest", ["decline pushup", "decline push up"]),
    ("Dips", "chest", ["dip", "chest dip", "parallel bar dip", "bar dip"]),
    ("Assisted dips", "chest", ["assisted dip", "dip machine", "machine dip"]),
    ("Dumbbell pullover", "chest", ["pullover", "db pullover"]),
    ("Svend press", "chest", ["plate press", "plate squeeze press"]),
    ("Landmine press", "chest", ["landmine chest press"]),
    # ---------------- BACK ----------------
    ("Deadlift", "back", ["deadlifts", "conventional deadlift", "barbell deadlift", "deads"]),
    ("Sumo deadlift", "back", ["sumo dead", "sumo"]),
    ("Trap bar deadlift", "back", ["hex bar deadlift", "trap bar", "hex bar"]),
    ("Rack pull", "back", ["rack pulls", "block pull"]),
    ("Pull-ups", "back", ["pullup", "pull up", "wide grip pull up", "wide pullup"]),
    ("Chin-ups", "back", ["chinup", "chin up", "chins", "chin"]),
    ("Neutral-grip pull-ups", "back", ["neutral grip pull up", "hammer grip pull up", "parallel grip pull up"]),
    ("Assisted pull-ups", "back", ["assisted pullup", "assisted pull up", "assisted chin up", "pull up machine"]),
    ("Lat pulldown", "back", ["pulldown", "lat pull down", "lats", "lat", "wide grip pulldown", "lat pulldown wide grip", "lap pull down", "lap pulldown", "lat pool down", "lap pool down"]),
    ("Close-grip lat pulldown", "back", ["close grip pulldown", "v bar pulldown", "narrow grip pulldown", "close grip lat pulldown"]),
    ("Reverse-grip lat pulldown", "back", ["reverse grip pulldown", "underhand pulldown", "supinated pulldown"]),
    ("Single-arm lat pulldown", "back", ["single arm pulldown", "one arm pulldown"]),
    ("Straight-arm pulldown", "back", ["straight arm pulldown", "straight arm pushdown", "lat pushdown", "cable pullover"]),
    ("Seated cable row", "back", ["cable row", "seated row", "low row", "seated cable rows", "row machine cable"]),
    ("Wide-grip cable row", "back", ["wide grip row", "wide cable row"]),
    ("Barbell row", "back", ["bent over row", "bent over barbell row", "bb row", "barbell bent over row", "bent row"]),
    ("Pendlay row", "back", ["pendlay"]),
    ("Dumbbell row", "back", ["db row", "one arm row", "single arm row", "one arm dumbbell row", "single arm dumbbell row", "dumbbell rows"]),
    ("Chest-supported row", "back", ["chest supported row", "incline dumbbell row", "chest supported dumbbell row"]),
    ("T-bar row", "back", ["t bar row", "tbar row", "landmine row"]),
    ("Machine row", "back", ["row machine", "seated machine row", "hammer strength row", "plate loaded row"]),
    ("Seal row", "back", ["seal rows"]),
    ("Inverted row", "back", ["bodyweight row", "australian pull up", "ring row"]),
    ("Rows", "back", ["row"]),
    ("Back extension", "back", ["hyperextension", "hyper extension", "back hyper", "45 degree back extension", "roman chair"]),
    ("Good morning", "legs", ["good mornings"]),
    ("Shrugs", "back", ["shrug", "barbell shrug", "trap shrug"]),
    ("Dumbbell shrugs", "back", ["dumbbell shrug", "db shrug"]),
    ("Face pulls", "shoulders", ["face pull", "rope face pull", "cable face pull"]),
    # ---------------- SHOULDERS ----------------
    ("Shoulder press", "shoulders", ["shoulders", "shoulder press machine", "machine shoulder press", "seated shoulder press"]),
    ("Overhead press", "shoulders", ["ohp", "military press", "barbell overhead press", "standing press", "barbell shoulder press", "standing overhead press"]),
    ("Dumbbell shoulder press", "shoulders", ["dumbbell press overhead", "db shoulder press", "seated dumbbell press", "dumbbell overhead press", "seated dumbbell shoulder press"]),
    ("Arnold press", "shoulders", ["arnolds", "arnold dumbbell press"]),
    ("Push press", "shoulders", ["push presses"]),
    ("Smith machine shoulder press", "shoulders", ["smith shoulder press", "smith overhead press"]),
    ("Lateral raises", "shoulders", ["lateral raise", "side raise", "side raises", "laterals", "lat raise", "dumbbell lateral raise", "side lateral raise"]),
    ("Cable lateral raises", "shoulders", ["cable lateral raise", "cable side raise", "single arm cable lateral"]),
    ("Machine lateral raises", "shoulders", ["machine lateral raise", "lateral raise machine"]),
    ("Front raises", "shoulders", ["front raise", "dumbbell front raise", "plate front raise", "plate raise"]),
    ("Rear delt fly", "shoulders", ["rear delt flye", "reverse fly", "reverse flye", "bent over reverse fly", "rear delt raise", "rear fly"]),
    ("Reverse pec deck", "shoulders", ["rear delt machine", "reverse pec deck fly", "rear delt pec deck"]),
    ("Cable rear delt fly", "shoulders", ["cable reverse fly", "cable rear delt"]),
    ("Upright row", "shoulders", ["upright rows", "barbell upright row", "cable upright row"]),
    ("Landmine shoulder press", "shoulders", ["landmine overhead press"]),
    # ---------------- ARMS: BICEPS ----------------
    ("Bicep curls", "arms", ["curl", "curls", "bicep curl", "biceps curl", "dumbbell curl", "dumbbell bicep curl", "bis", "biceps"]),
    ("Barbell curl", "arms", ["barbell bicep curl", "bb curl", "straight bar curl", "standing barbell curl"]),
    ("EZ-bar curl", "arms", ["ez bar curl", "ez curl", "e z bar curl"]),
    ("Hammer curls", "arms", ["hammer curl", "dumbbell hammer curl", "neutral grip curl"]),
    ("Rope hammer curl", "arms", ["cable hammer curl", "rope curl"]),
    ("Incline dumbbell curl", "arms", ["incline curl", "incline bicep curl"]),
    ("Preacher curl", "arms", ["preacher curls", "ez bar preacher curl", "dumbbell preacher curl"]),
    ("Machine preacher curl", "arms", ["preacher curl machine", "machine curl", "bicep curl machine"]),
    ("Concentration curl", "arms", ["concentration curls", "bicep concentration curl", "seated concentration curl"]),
    ("Cable curl", "arms", ["cable curls", "bicep cable curl", "cable bicep curl", "straight bar cable curl"]),
    ("Bayesian curl", "arms", ["bayesian cable curl", "behind the body cable curl"]),
    ("Spider curl", "arms", ["spider curls"]),
    ("Reverse curl", "arms", ["reverse curls", "reverse grip curl", "reverse barbell curl"]),
    ("Drag curl", "arms", ["drag curls"]),
    ("Zottman curl", "arms", ["zottman curls"]),
    ("Wrist curl", "arms", ["wrist curls", "forearm curl"]),
    ("Reverse wrist curl", "arms", ["reverse wrist curls", "wrist extension"]),
    ("Farmer's carry", "other", ["farmers carry", "farmers walk", "farmer walk", "farmers walks"]),
    # ---------------- ARMS: TRICEPS ----------------
    ("Tricep pushdown", "arms", ["pushdown", "tricep push down", "triceps pushdown", "cable pushdown", "tricep cable pushdown", "straight bar pushdown", "bar pushdown", "v bar pushdown"]),
    ("Rope pushdown", "arms", ["rope tricep pushdown", "tricep rope pushdown", "rope push down", "tricep rope", "rope extension"]),
    ("Reverse-grip pushdown", "arms", ["reverse grip pushdown", "underhand pushdown", "reverse grip tricep pushdown"]),
    ("Single-arm pushdown", "arms", ["single arm pushdown", "one arm pushdown", "single arm tricep pushdown"]),
    ("Tricep extension", "arms", ["triceps extension", "tri extension", "tricep extensions"]),
    ("Overhead tricep extension", "arms", ["overhead extension", "overhead triceps extension", "dumbbell overhead extension", "seated overhead extension", "dumbbell tricep extension", "french press"]),
    ("Cable overhead tricep extension", "arms", ["cable overhead extension", "rope overhead extension", "overhead rope extension", "overhead cable extension", "cable tricep extension"]),
    ("Single-arm overhead extension", "arms", ["single arm overhead extension", "one arm overhead extension", "one arm tricep extension"]),
    ("Machine tricep extension", "arms", ["tricep extension machine", "triceps machine", "tricep machine"]),
    ("Skull crushers", "arms", ["skull crusher", "skullcrusher", "lying tricep extension", "lying triceps extension", "ez bar skull crusher", "nose breakers"]),
    ("Dumbbell skull crushers", "arms", ["dumbbell skull crusher", "dumbbell lying extension"]),
    ("JM press", "arms", ["jm presses"]),
    ("Tricep kickback", "arms", ["kickback", "kickbacks", "dumbbell kickback", "tricep kickbacks", "triceps kickback"]),
    ("Cable kickback", "arms", ["cable tricep kickback", "cable kickbacks"]),
    ("Bench dips", "arms", ["bench dip", "tricep dips", "tricep dip"]),
    ("Diamond push-ups", "arms", ["diamond pushup", "diamond push up", "close grip push up"]),
    # ---------------- LEGS ----------------
    ("Squat", "legs", ["squats", "back squat", "barbell squat", "back squats", "high bar squat", "low bar squat"]),
    ("Front squat", "legs", ["front squats", "barbell front squat"]),
    ("Goblet squat", "legs", ["goblet squats", "dumbbell goblet squat", "kettlebell goblet squat"]),
    ("Smith machine squat", "legs", ["smith squat", "smith squats"]),
    ("Hack squat", "legs", ["hack squats", "hack squat machine", "machine hack squat"]),
    ("Pendulum squat", "legs", ["pendulum squats"]),
    ("Belt squat", "legs", ["belt squats"]),
    ("Box squat", "legs", ["box squats"]),
    ("Leg press", "legs", ["leg presses", "45 degree leg press", "leg press machine", "sled press"]),
    ("Single-leg leg press", "legs", ["single leg press", "one leg press"]),
    ("Bulgarian split squat", "legs", ["bulgarian split squats", "bulgarians", "rear foot elevated split squat", "bss", "split squat bulgarian"]),
    ("Split squat", "legs", ["split squats", "static lunge"]),
    ("Lunges", "legs", ["lunge", "dumbbell lunge", "forward lunge", "dumbbell lunges"]),
    ("Walking lunges", "legs", ["walking lunge"]),
    ("Reverse lunges", "legs", ["reverse lunge"]),
    ("Step-ups", "legs", ["step up", "stepup", "box step up", "dumbbell step up"]),
    ("Leg extension", "legs", ["leg extensions", "quad extension", "quad extensions", "knee extension"]),
    ("Leg curl", "legs", ["leg curls", "hamstring curl", "hamstring curls", "ham curl"]),
    ("Lying leg curl", "legs", ["lying hamstring curl", "prone leg curl"]),
    ("Seated leg curl", "legs", ["seated hamstring curl"]),
    ("Standing leg curl", "legs", ["single leg curl", "standing hamstring curl"]),
    ("Nordic curl", "legs", ["nordic hamstring curl", "nordics"]),
    ("Romanian deadlift", "legs", ["rdl", "rdls", "romanian deadlifts", "barbell rdl", "romanian", "r dl", "r d l", "our dl", "are dl", "rdls"]),
    ("Dumbbell Romanian deadlift", "legs", ["dumbbell rdl", "db rdl"]),
    ("Stiff-leg deadlift", "legs", ["stiff leg deadlift", "stiff legged deadlift", "sldl"]),
    ("Single-leg Romanian deadlift", "legs", ["single leg rdl", "single leg deadlift", "one leg rdl"]),
    ("Hip thrust", "legs", ["hip thrusts", "barbell hip thrust", "glute thrust"]),
    ("Machine hip thrust", "legs", ["hip thrust machine"]),
    ("Glute bridge", "legs", ["glute bridges", "bridge", "hip bridge"]),
    ("Cable glute kickback", "legs", ["glute kickback", "glute kickbacks", "cable kickback glute", "donkey kick"]),
    ("Hip abduction", "legs", ["abduction", "hip abductor", "abductor machine", "outer thigh machine", "abductors"]),
    ("Hip adduction", "legs", ["adduction", "hip adductor", "adductor machine", "inner thigh machine", "adductors"]),
    ("Calf raises", "legs", ["calf raise", "calves", "calf", "standing calf raise", "standing calf raises"]),
    ("Seated calf raises", "legs", ["seated calf raise", "seated calf", "seated calf extension", "seated calf machine"]),
    ("Leg press calf raises", "legs", ["calf press", "leg press calf raise", "calf press on leg press"]),
    ("Smith machine calf raises", "legs", ["smith calf raise"]),
    ("Kettlebell swing", "legs", ["kettlebell swings", "kb swing", "swings"]),
    ("Sled push", "legs", ["prowler push", "sled", "prowler"]),
    ("Box jumps", "legs", ["box jump"]),
    # ---------------- CORE ----------------
    ("Plank", "core", ["planks", "front plank"]),
    ("Side plank", "core", ["side planks"]),
    ("Crunches", "core", ["crunch", "ab crunch", "ab crunches"]),
    ("Cable crunch", "core", ["cable crunches", "kneeling cable crunch", "rope crunch"]),
    ("Machine crunch", "core", ["ab machine", "crunch machine", "abdominal machine"]),
    ("Sit-ups", "core", ["situp", "sit up", "sit ups"]),
    ("Decline sit-ups", "core", ["decline situp", "decline sit up"]),
    ("Hanging leg raises", "core", ["hanging leg raise", "leg raises hanging", "toes to bar"]),
    ("Hanging knee raises", "core", ["hanging knee raise", "knee raises"]),
    ("Captain's chair leg raise", "core", ["captains chair", "vertical knee raise", "roman chair leg raise"]),
    ("Lying leg raises", "core", ["leg raises", "leg raise", "lying leg raise"]),
    ("Russian twists", "core", ["russian twist"]),
    ("Ab wheel rollout", "core", ["ab wheel", "ab rollout", "rollouts", "ab roller"]),
    ("Pallof press", "core", ["pallof"]),
    ("Woodchopper", "core", ["wood chop", "cable woodchop", "woodchoppers", "cable chop"]),
    ("Dead bug", "core", ["dead bugs"]),
    ("Bicycle crunches", "core", ["bicycle crunch", "bicycles"]),
    ("Mountain climbers", "core", ["mountain climber"]),
    ("Oblique crunch", "core", ["side crunch", "oblique crunches"]),
    ("Dumbbell side bend", "core", ["side bend", "side bends"]),
    # ---------------- FULL BODY / OTHER ----------------
    ("Power clean", "other", ["power cleans", "clean"]),
    ("Hang clean", "other", ["hang cleans"]),
    ("Clean and jerk", "other", ["clean and jerks", "clean jerk"]),
    ("Snatch", "other", ["snatches", "power snatch"]),
    ("Thruster", "other", ["thrusters"]),
    ("Burpees", "other", ["burpee"]),
    ("Battle ropes", "other", ["battle rope", "ropes"]),
    ("Rowing machine", "other", ["rower", "erg", "rowing", "row erg"]),
    ("Treadmill", "other", ["running", "run", "jog", "treadmill run"]),
    ("Stationary bike", "other", ["bike", "spin bike", "spin", "spin class", "exercise bike", "upright bike", "recumbent bike", "peloton"]),
    ("Assault bike", "other", ["air bike", "airdyne", "echo bike", "fan bike", "airbike"]),
    ("Cycling", "other", ["outdoor bike", "road bike", "bike ride", "outdoor cycling", "biking"]),
    ("Elliptical", "other", ["cross trainer", "elliptical trainer", "elliptical machine"]),
    ("Arc trainer", "other", ["arc"]),
    ("Stair climber", "other", ["stairmaster", "stair master", "stairs", "stepmill", "step mill", "stepper", "stair machine"]),
    ("Incline walk", "other", ["incline treadmill walk", "treadmill walk", "incline walking", "12 3 30", "twelve three thirty"]),
    ("Walking", "other", ["walk", "outdoor walk", "brisk walk"]),
    ("Outdoor run", "other", ["outdoor running", "road run", "trail run", "5k run", "10k run"]),
    ("Ski erg", "other", ["skierg", "ski machine", "ski erg machine"]),
    ("Swimming", "other", ["swim", "laps", "pool laps", "swimming laps"]),
    ("Jump rope", "other", ["skipping", "skipping rope", "jumping rope"]),
    ("Sled pull", "legs", ["sled drag", "sled pulls"]),
]

WORDMAP = {
    "tris": "tricep", "triceps": "tricep", "tri": "tricep", "tricept": "tricep", "bis": "bicep", "biceps": "bicep", "bi": "bicep",
    "db": "dumbbell", "dbs": "dumbbell", "dumbbells": "dumbbell", "dumbell": "dumbbell", "bb": "barbell", "kb": "kettlebell",
    "flyes": "fly", "flye": "fly", "flys": "fly", "flies": "fly", "extention": "extension", "extentions": "extension",
    "calves": "calf", "lats": "lat", "delts": "delt", "abs": "ab", "glutes": "glute", "hammies": "hamstring", "quads": "quad",
}
JOIN = [  # (regex, replacement) applied before word mapping
    (r"push ?downs?", "pushdown"), (r"pull ?downs?", "pulldown"), (r"pull ?ups?", "pullup"), (r"chin ?ups?", "chinup"),
    (r"push ?ups?", "pushup"), (r"sit ?ups?", "situp"), (r"step ?ups?", "stepup"), (r"skull ?crushers?", "skullcrusher"),
    (r"dead ?lifts?", "deadlift"), (r"e ?z ?bar", "ezbar"), (r"\bez\b", "ezbar"), (r"t ?bar", "tbar"), (r"kick ?backs?", "kickback"),
    (r"wood ?chop(per)?s?", "woodchop"), (r"stair ?master", "stairmaster"),
]
STOP = {"the", "a", "an", "my", "on", "of", "with", "using", "some", "exercise", "exercises", "set", "sets", "machine's"}

if __name__ == "__main__":
    names = [c[0] for c in C]
    assert len(names) == len(set(names)), "duplicate names"
    out = {"version": 1, "wordmap": WORDMAP, "join": JOIN, "stop": sorted(STOP),
           "exercises": [{"name": n, "group": g, "aliases": a} for n, g, a in C]}
    root = pathlib.Path(__file__).resolve().parent.parent
    p = root / "ios/LiftLog/Resources/exercises.json"
    p.write_text(json.dumps(out, ensure_ascii=False, indent=0))
    print(len(C), "exercises,", sum(len(c[2]) for c in C), "aliases ->", p)


# ---- matcher (mirrors the app code; used for checks) ----
import re as _re

def _single(w):
    if w.endswith(("sses", "ches", "shes", "xes")): return w[:-2]
    if w.endswith("ies") and len(w) > 4: return w[:-3] + "y"
    if w.endswith("ss") or len(w) <= 3: return w
    if w.endswith("s"): return w[:-1]
    return w

def ckey(s):
    t = " " + s.lower().replace("-", " ").replace("'", "") + " "
    t = _re.sub(r"[^a-z0-9 ]", " ", t)
    for a, b in JOIN: t = _re.sub(a, b, t)
    words = [WORDMAP.get(w, w) for w in t.split()]
    words = [_single(w) for w in words if w not in STOP]
    words = [WORDMAP.get(w, w) for w in words]
    return " ".join(words)

def build():
    m = {}
    clashes = []
    for n, g, a in C:
        for s in [n] + a:
            k = ckey(s)
            if k in m and m[k] != n: clashes.append((s, m[k], n))
            m.setdefault(k, n)
    return m, clashes
