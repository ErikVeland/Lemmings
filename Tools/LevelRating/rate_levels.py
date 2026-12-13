"""Community annoyance rating for Classic and NeoLemmix levels.

Signals come from the Lemmings Forums thread "Immediate turn-offs"
(topic 3926, 87 posts, 2018-2026). Each weight follows the number of
distinct posters who raised the gripe. The rating is separate from the
difficulty score: a hard puzzle can rate well.

Inputs
  levels.json        decoded levels from ExportClassicLevels
  audit.json         Classic profiles (precision probes, initial state hash)
  fan-evidence.json  newer fan profiles with probes
  candidate-solutions.json  winning replays keyed by initial state hash
  Content/NeoLemmix  NeoLemmix levels and styles (level data only: their
                     replays are not in the repository)
  levels.csv         difficulty ledger, for NeoLemmix difficulty scores

Output: .build/level-rating/ratings.csv and summary.json
"""

import bisect
import csv
import json
import statistics
import sys
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
AUDIT = ROOT / "Artifacts/ClassicProgression/audit.json"
FAN_EVIDENCE = ROOT / "Artifacts/LearningJourney/fan-evidence.json"
SOLUTIONS = ROOT / "Artifacts/LearningJourney/candidate-solutions.json"
NEOLEMMIX = ROOT / "Content/NeoLemmix"
LEDGER = ROOT / "Artifacts/DifficultyEvaluation/levels.csv"

TICKS_PER_SECOND = 17
LEVEL_WIDTH = 1600
SCREEN_WIDTH = 320
SCREEN_AREA = 320 * 160
EXIT_ID, HATCH_ID = 0, 1

# Weight = share of distinct thread posters behind each gripe.
# "contested" signals split the thread and are player preferences.
WEIGHTS = {
    "precision":   0.24,  # ~13 posters
    "sprawl":      0.14,  # ~9, one conditional defender
    "repetition":  0.14,  # ~7
    "readability": 0.12,  # ~9 split: clutter ~6, bare ~4
    "sacrifice":   0.10,  # ~6
    "hidden":      0.10,  # ~6
    "tricks":      0.05,  # ~4
    "gimmicks":    0.04,  # ~3: trajectory skills, teleporter mazes, zombies/neutrals, RR 99, >4 hatches, >100 lemmings
    "timer":       0.05,  # 5 against, 3 for  (contested)
    "filler":      0.05,  # 4 against, 3 for  (contested)
}
CONTESTED = {"timer", "filler"}
BONUS_WEIGHT = 0.10      # "looks simple, one skill short": ~5 posters


def key(pack_id, level_id):
    return f"{pack_id}|{level_id}"


def load_profiles():
    """Merge profiles; prefer one that was analysed against a replay."""
    profiles = {}
    for path in (AUDIT, FAN_EVIDENCE):
        for row in json.load(open(path)):
            ident = row["entry"]["identity"]
            k = key(ident["packID"], ident["levelID"])
            has_replay = row["profile"]["key"].get("replayRevision", "none") != "none"
            old = profiles.get(k)
            if old is None or (has_replay and not old["_replay"]):
                row["_replay"] = has_replay
                profiles[k] = row
            elif old.get("initialHash") is None and row.get("initialHash"):
                old["initialHash"] = row["initialHash"]
    return profiles


# ---------------------------------------------------------------- replay signals

def replay_signals(replay):
    """Measure one winning replay. Returns None for a replay with no assignments."""
    assigns = [(e["tick"], e["action"]["assign"]) for e in replay["events"] if "assign" in e["action"]]
    if not assigns:
        return None
    ticks = [t for t, _ in assigns]
    gaps = [b - a for a, b in zip(ticks, ticks[1:])]
    skills = Counter(a["skill"] for _, a in assigns)
    by_worker = defaultdict(list)
    for t, a in assigns:
        by_worker[a["lemmingID"]].append((t, a["skill"]))
    # A worker re-assigned within 2 seconds is usually a cancellation or turnaround trick.
    quick_changes = sum(
        1 for chain in by_worker.values()
        for (t0, s0), (t1, s1) in zip(chain, chain[1:])
        if s0 != s1 and t1 - t0 <= 2 * TICKS_PER_SECOND)
    expected = replay.get("expected") or {}
    end = expected.get("ticks") or ticks[-1]
    minutes = max(end / TICKS_PER_SECOND / 60, 0.25)
    return {
        "assignments": len(assigns),
        "tight_gaps": sum(1 for g in gaps if g <= 2),          # needs pause/framestep
        "same_tick": sum(1 for g in gaps if g == 0),
        "top_skill_count": skills.most_common(1)[0][1],
        "top_skill_share": skills.most_common(1)[0][1] / len(assigns),
        "per_minute": len(assigns) / minutes,
        "rate_changes": sum(1 for e in replay["events"] if "releaseRate" in e["action"]),
        "quick_changes": quick_changes,
        "end_tick": end,
        "released": expected.get("released"),
        "saved": expected.get("saved"),
        "skills_used": dict(skills),
    }


def most_forgiving(replays):
    """Several witnesses can exist; judge the level by its easiest one to execute."""
    measured = [s for s in (replay_signals(r) for r in replays) if s]
    if not measured:
        return None
    return min(measured, key=lambda s: (s["tight_gaps"], s["assignments"]))


def probe_precision(profile):
    """Share of probed actions that fail when moved one tick. None if never probed."""
    actions = (profile.get("precision") or {}).get("actions") or []
    tested = [a["outcomes"] for a in actions if a.get("outcomes")]
    if not tested:
        return None
    tight = sum(1 for o in tested if any(not ok for shift, ok in o.items() if abs(int(shift)) == 1))
    return tight / len(tested)


# ---------------------------------------------------------------- static signals

def static_signals(level):
    pieces = level["terrain"]
    objects = level["objects"]
    xs = [p["x"] for p in pieces] + [o["x"] for o in objects]
    span = (max(xs) - min(xs) + SCREEN_WIDTH // 4) if xs else SCREEN_WIDTH
    span = min(max(span, SCREEN_WIDTH), LEVEL_WIDTH)
    screens = span / SCREEN_WIDTH
    skills = level["skills"]
    if isinstance(skills, list):  # Swift encodes enum-keyed dictionaries as [key, value, ...]
        skills = dict(zip(skills[::2], skills[1::2]))
    total_skills = sum(skills.values())
    hatches = sum(1 for o in objects if o["id"] == HATCH_ID)
    pop = max(level["lemmingCount"], 1)
    return {
        "screens": screens,
        "pieces_per_screen": len(pieces) / screens,
        "erase_pieces": sum(1 for p in pieces if p["draw"].get("isErase")),
        "hatches": hatches,
        "population": pop,
        "rescue_ratio": level["saveRequirement"] / pop,
        "total_skills": total_skills,
        "skill_types": sum(1 for v in skills.values() if v > 0),
        "bombers": skills.get("bomber", 0),
        "time_ticks": level["timeLimitMinutes"] * 60 * TICKS_PER_SECOND,
        "hidden_traps": 0,
        "cloners": 0,
        "gimmicks": (level["releaseRate"] >= 99) + (hatches > 4) + (pop > 100),
    }


def neolemmix_items():
    """NeoLemmix levels with their static signals. Object effects come from style .nxmo files."""
    import re
    effects = {}
    for f in NEOLEMMIX.glob("styles/*/objects/*.nxmo"):
        m = re.search(r"^\s*EFFECT\s+(\S+)", f.read_text(errors="replace"), re.M)
        effects[(f.parent.parent.name.lower(), f.stem.lower())] = m.group(1) if m else None
    scores = {r["level"]: r for r in csv.DictReader(open(LEDGER)) if r["source"] == "NeoLemmix"}
    trajectory = {"glider", "swimmer", "jumper", "slider"}
    items = []
    for path in sorted(NEOLEMMIX.glob("levels/**/*.nxlv")):
        text = path.read_text(errors="replace")
        def num(name, default=0):
            m = re.search(rf"^\s*{name}\s+(-?\d+)", text, re.M)
            return int(m.group(1)) if m else default
        title = re.search(r"^\s*TITLE\s+(.*)$", text, re.M)
        skillset = re.search(r"\$SKILLSET(.*?)\$END", text, re.S)
        skills = {k.lower(): int(v) for k, v in re.findall(r"^\s*([A-Z_]+)\s+(\d+)", skillset.group(1), re.M)} if skillset else {}
        found = Counter()
        for block in re.findall(r"\$GADGET(.*?)\$END", text, re.S):
            style = re.search(r"^\s*STYLE\s+(\S+)", block, re.M)
            piece = re.search(r"^\s*PIECE\s+(\S+)", block, re.M)
            effect = effects.get(((style.group(1) if style else "").lower(), (piece.group(1) if piece else "").lower()))
            found[effect] += 1
        lemming_flags = Counter(k for blk in re.findall(r"\$LEMMING(.*?)\$END", text, re.S)
                                for k in re.findall(r"^\s*([A-Z_]+)\s*$", blk, re.M))
        pop = max(num("LEMMINGS"), 1)
        hatches = found["ENTRANCE"]
        screens = max(num("WIDTH", 320) * num("HEIGHT", 160) / SCREEN_AREA, 1.0)
        rel = path.relative_to(NEOLEMMIX / "levels").as_posix()
        gimmicks = (sum(1 for s in trajectory if skills.get(s)) + min(found["TELEPORTER"], 4) * 0.5
                    + found["SPLITTER"] * 0.5 + found["UPDRAFT"] * 0.5
                    + (lemming_flags["ZOMBIE"] > 0) + (lemming_flags["NEUTRAL"] > 0)
                    + (num("MAX_SPAWN_INTERVAL", 53) <= 4) + (hatches > 4) + (pop > 100))
        ledger = scores.get(rel)
        items.append({
            "packID": "neolemmix:" + rel.split("/")[0], "levelID": rel, "pack": rel.split("/")[0].replace("_", " "),
            "official": False, "rank": rel.split("/")[1] if rel.count("/") >= 2 else "",
            "level": {"title": title.group(1) if title else path.stem},
            "difficulty_score": float(ledger["score"]) if ledger and ledger["score"] else None,
            "st": {
                "screens": screens,
                "pieces_per_screen": len(re.findall(r"\$TERRAIN\b", text)) / screens,
                "erase_pieces": 0, "hatches": hatches, "population": pop,
                "rescue_ratio": num("SAVE_REQUIREMENT") / pop,
                "total_skills": sum(skills.values()), "skill_types": sum(1 for v in skills.values() if v),
                "bombers": skills.get("bomber", 0), "cloners": skills.get("cloner", 0),
                "time_ticks": num("TIME_LIMIT") * TICKS_PER_SECOND,
                # NO_OVERWRITE is set on exits and decorations too, so it does
                # not show that terrain covers a trap. Not measured.
                "hidden_traps": 0, "gimmicks": gimmicks,
            },
        })
    return items


# ---------------------------------------------------------------- raw penalties

def raw_penalties(st, rp, probe):
    """Raw (unscaled) penalty per gripe. None = cannot be measured for this level."""
    p = {}
    if rp:
        tight = rp["tight_gaps"] / max(rp["assignments"] - 1, 1)
        p["precision"] = (0.6 * probe + 0.4 * tight) if probe is not None else tight
        p["repetition"] = rp["top_skill_count"] * (0.5 + rp["top_skill_share"]) + 0.3 * rp["per_minute"]
        deaths = max((rp["released"] or st["population"]) - (rp["saved"] or 0), 0)
        p["sacrifice"] = deaths / st["population"]
        p["tricks"] = rp["quick_changes"]
        p["timer"] = max(0.0, 1 - (st["time_ticks"] - rp["end_tick"]) / max(st["time_ticks"], 1) * 4) \
            if st["time_ticks"] else 0.0
        unused = 1 - rp["assignments"] / max(st["total_skills"], 1)
        p["filler"] = max(unused, 0) if st["total_skills"] >= 40 else 0.0
        bombers_unused = st["bombers"] > 0 and st["rescue_ratio"] >= 1 and "bomber" not in rp["skills_used"]
        # Behind-terrain objects are mostly decoration, so traps cannot be told
        # apart without object semantics. Only unusable bombers are measured.
        p["hidden"] = (1.0 if bombers_unused else 0.0) + st["hidden_traps"]
        # Sprawl is a gripe only when the route is also tight (WillLem's exception).
        p["sprawl"] = st["screens"] * (1 - max(unused, 0)) * (1 + 0.15 * max(st["hatches"] - 1, 0))
    else:
        p["hidden"] = (1.0 if st["bombers"] > 0 and not st["cloners"] and st["rescue_ratio"] >= 1 else 0.0) \
            + st["hidden_traps"]
        p["sprawl"] = st["screens"] * (1 + 0.15 * max(st["hatches"] - 1, 0))
        p["filler"] = 1.0 if st["total_skills"] >= 64 and st["rescue_ratio"] < 0.9 else 0.0
    p["gimmicks"] = st["gimmicks"]
    # Readability is two-sided: both clutter and bareness were criticised.
    density = st["pieces_per_screen"]
    p["readability"] = density
    return p


def readability_band(percentile):
    """0 inside the comfortable middle; rises toward bare (low) and cluttered (high) ends."""
    if percentile < 0.10:
        return (0.10 - percentile) / 0.10 * 0.6       # bare: weaker voice (~4 posters)
    if percentile > 0.70:
        return (percentile - 0.70) / 0.30             # clutter: ~6 posters
    return 0.0


def one_skill_short_bonus(st, rp, difficulty_percentile):
    """Compact level, tight budget, short route: the most praised shape.

    Trivial levels are not annoying, but the thread does not love them either,
    so the bonus needs at least median difficulty.
    """
    if not rp or st["total_skills"] == 0 or difficulty_percentile < 0.5:
        return 0.0
    tight_budget = rp["assignments"] / st["total_skills"] >= 0.8
    compact = st["screens"] <= 2.0
    short = rp["assignments"] <= 12 and rp["tight_gaps"] <= 1
    return 1.0 if (tight_budget and compact and short) else 0.0


# ---------------------------------------------------------------- scaling and combining

def percentile_scaler(values):
    ordered = sorted(values)
    n = len(ordered)
    def scale(v):
        if n <= 1:
            return 0.0
        return bisect.bisect_left(ordered, v) / (n - 1) if v > ordered[0] else 0.0
    return scale


def combine(scaled, preferences):
    """Weighted annoyance in 0..1 from the signals this level could measure.

    Missing signals are left out and the remaining weights renormalised, so a
    level without a replay is judged on what it shows, not penalised for it.
    """
    used = {k: WEIGHTS[k] * preferences.get(k, 1.0) for k in scaled if k in WEIGHTS}
    total = sum(used.values())
    if total == 0:
        return 0.0, 0.0
    annoyance = sum(used[k] * scaled[k] for k in used) / total
    coverage = total / sum(WEIGHTS[k] * preferences.get(k, 1.0) for k in WEIGHTS)
    return annoyance, coverage


def main():
    paths = [Path(a) for a in sys.argv[1:]] or [ROOT / ".build/level-rating/levels.json"]
    out_dir = paths[0].parent
    # A player who likes timers or easy warm-ups sets that preference to 0.
    preferences = {"timer": 1.0, "filler": 1.0}

    levels = [item for path in paths for item in json.load(open(path))] + neolemmix_items()
    profiles = load_profiles()
    solutions = defaultdict(list)
    for replay in json.load(open(SOLUTIONS)).values():
        if (replay.get("expected") or {}).get("didWin"):
            solutions[replay["initialStateHash"]].append(replay)

    rows = []
    for item in levels:
        k = key(item["packID"], item["levelID"])
        prof = profiles.get(k)
        st = item.get("st") or static_signals(item["level"])
        rp = most_forgiving(solutions.get(prof.get("initialHash"), [])) if prof else None
        probe = probe_precision(prof["profile"]) if prof and prof["_replay"] else None
        rows.append({"item": item, "profile": prof, "st": st, "rp": rp, "probe": probe,
                     "raw": raw_penalties(st, rp, probe)})

    # Terrain piece counts and declared sizes differ between the formats,
    # so the layout signals are ranked within each engine.
    PER_ENGINE = {"sprawl", "readability"}
    def engine(r):
        return "neolemmix" if r["item"]["packID"].startswith("neolemmix:") else "classic"
    scalers = {}
    for signal in WEIGHTS:
        groups = ({e: [r for r in rows if engine(r) == e] for e in ("classic", "neolemmix")}
                  if signal in PER_ENGINE else {None: rows})
        for e, group in groups.items():
            values = [r["raw"][signal] for r in group if signal in r["raw"]]
            scalers[(signal, e)] = percentile_scaler(values) if values else None
    def scaler(signal, r):
        return scalers.get((signal, engine(r) if signal in PER_ENGINE else None))

    difficulty = percentile_scaler([r["profile"]["profile"]["overallScore"] for r in rows if r["profile"] and r["rp"]])
    out = []
    for r in rows:
        scaled = {s: scaler(s, r)(v) for s, v in r["raw"].items() if scaler(s, r)}
        if "readability" in scaled:
            scaled["readability"] = readability_band(scaled["readability"])
        annoyance, coverage = combine(scaled, preferences)
        score = r["profile"]["profile"]["overallScore"] if r["profile"] and r["rp"] else None
        bonus = one_skill_short_bonus(r["st"], r["rp"], difficulty(score) if score is not None else 0.0)
        rating = max(0.0, min(100.0, 100 * (1 - annoyance) + 100 * BONUS_WEIGHT * bonus))
        confidence = ("replay+probes" if r["probe"] is not None else "replay") if r["rp"] else "level only"
        lvl = r["item"]["level"]
        diff = r["profile"]["profile"]["overallScore"] if r["profile"] else r["item"].get("difficulty_score")
        top = sorted(((WEIGHTS[s] * v, s) for s, v in scaled.items()), reverse=True)[:2]
        out.append({
            "engine": "neolemmix" if r["item"]["packID"].startswith("neolemmix:") else "classic",
            "pack": r["item"]["pack"], "official": r["item"]["official"], "rank": r["item"].get("rank") or "",
            "title": lvl["title"].strip(), "pack_id": r["item"]["packID"], "level_id": r["item"]["levelID"],
            "rating": round(rating, 1), "confidence": confidence, "coverage": round(coverage, 2),
            "main_gripes": " + ".join(s for w, s in top if w > 0.02),
            "liked_shape": bool(bonus),
            "difficulty_score": round(diff, 1) if diff is not None else "",
            **{f"p_{s}": round(scaled.get(s, float("nan")), 2) for s in WEIGHTS},
        })

    out.sort(key=lambda o: o["rating"])
    fields = list(out[0])
    with open(out_dir / "ratings.csv", "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=fields); w.writeheader(); w.writerows(out)
    by_conf = Counter(o["confidence"] for o in out)
    summary = {
        "levels": len(out), "confidence": by_conf,
        "engines": Counter(o["engine"] for o in out), "official": sum(1 for o in out if o["official"]),
        "median_rating": statistics.median(o["rating"] for o in out),
        "weights": WEIGHTS, "preferences": preferences,
    }
    json.dump(summary, open(out_dir / "summary.json", "w"), indent=1)
    print(json.dumps(summary, indent=1))


if __name__ == "__main__":
    main()
