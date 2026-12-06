#!/usr/bin/env python3
"""Estimated one-rep max that knows about fatigue, fitted to his own sets.

    python3 server/estimate.py tally.json          # fit, backtest, print estimates

WHY NOT EPLEY (GitHub #24)

    Epley reads every set as if he walked up to it fresh. He does not: the third
    set of a lift comes after two others, the dips come after the incline press,
    and a push day two days after the last one starts with something left in the
    tank. A rep formula alone calls each of those a weaker day.

THE MODEL, in the order a set goes through it

    1. Reps to failure = reps + reps in reserve, read off the feel. The offsets
       are FITTED: the hand backtest on Oct 6 found the guessed +3 / +1.5 made
       predictions worse.
    2. Fatigue, per MUSCLE, from every hard set before this one:
       - a FAST tank that refills with rest, exp(-rest/tau);
       - a SLOW tank that does not refill within the session;
       - a CARRY from earlier days, fading over two days.
       Each exercise drains its primary muscle fully and its helpers by their
       weight (`MUSCLES`), so incline press tires the dips after it.
    3. Fresh reps to failure = observed / (1 - fatigue).
    4. One-rep max from fresh reps, by the Fitbod preprint's formula (arXiv
       2603.17495, 303k near-failure sets): 1RM = w * (1 + (r-1)^0.85 / D),
       D = -6.17 + 4.58 ln(w_lb). It credits a rep less at heavier weights.

    A long layoff is NOT corrected for. Detraining is real, so the estimate
    should show it.

HOW IT IS FITTED

    Every later set of an exercise in a session is PREDICTED from the earlier
    ones: their fresh capacity, pushed back through the fatigue at that moment,
    gives the reps he should have got at that weight and feel. Parameters are
    grid searched to minimise the mean miss in reps. The last sessions are held
    out and reported separately, so the numbers are not the fit grading itself.

Bodyweight lifts use the session's bodyweight, else BODYWEIGHT_LB, times the
share of it the movement actually lifts (`BODY_SHARE`); core and isometric work
has no max to estimate and is left out. Plates per side are a count, not a
load, and are left out too.
"""

from __future__ import annotations

import itertools
import json
import math
import sys
from dataclasses import dataclass

BODYWEIGHT_LB = 174.0          # his Oct 6 weigh-in, until sessions carry one
DAY_TAU_H = 48.0               # residual fatigue between days, his notes' guess
# THE SHARE OF BODYWEIGHT EACH BODYWEIGHT MOVEMENT LIFTS. A pushup moves about
# two thirds of him, a dip or a pull up nearly all. Anything not here has no
# meaningful max (knee raises, hangs, holds) and gets no estimate.
BODY_SHARE = {
    "dips": 0.95, "wide grip pull ups": 0.95, "semi-sup pull ups": 0.95,
    "close grip pull ups": 0.95, "pushups": 0.64, "bodyweight squat": 0.7,
    "deficit single leg squat": 0.8,
}
QUALITY = {"failure": 1.0, "heavy": 1.0, "medium": 0.8, "easy": 0.4}
HALF_LIFE_DAYS = 21.0
# Fatigue is capped here: at 0.6, fresh reps are at most 2.5x the observed, and
# past that a correction is a guess wearing a number.
FATIGUE_CAP = 0.6
COST = {"failure": 1.0, "heavy": 1.0, "medium": 0.8, "easy": 0.4, "too easy": 0.0}

# PRIMARY MUSCLE (Sources/TallyKit/Anatomy.swift, by hand) and HELPERS. The
# helpers exist only here: they are what makes fatigue cross from one lift to
# the next, and the app's muscle table deliberately has none (#10).
MUSCLES: dict[str, dict[str, float]] = {
    "incline barbell": {"chest": 1, "shoulders": .5, "triceps": .5},
    "flat dumbbell": {"chest": 1, "shoulders": .5, "triceps": .5},
    "flat barbell bench": {"chest": 1, "shoulders": .5, "triceps": .5},
    "incline dumbbell": {"chest": 1, "shoulders": .5, "triceps": .5},
    "machine fly": {"chest": 1, "shoulders": .3},
    "dips": {"chest": 1, "triceps": .5, "shoulders": .5},
    "pushups": {"chest": 1, "triceps": .5, "shoulders": .3},
    "overhead dumbbell": {"shoulders": 1, "triceps": .5},
    "shoulder press machine": {"shoulders": 1, "triceps": .5},
    "overhead press machine": {"shoulders": 1, "triceps": .5},
    "lateral raise seated DB": {"shoulders": 1},
    "lateral raise machine": {"shoulders": 1},
    "overhead ext EZ": {"triceps": 1},
    "pushdown V bar": {"triceps": 1},
    "captains chair knee raise": {"core": 1},
    "wrist curl": {"forearms": 1},
    "wrist extension": {"forearms": 1},
    "dead hang": {"forearms": 1, "lats": .3},
    "wide grip pull ups": {"lats": 1, "biceps": .5, "upperBack": .5},
    "semi-sup pull ups": {"lats": 1, "biceps": .5, "upperBack": .5},
    "close grip pull ups": {"lats": 1, "biceps": .5, "upperBack": .5},
    "lat pulldown": {"lats": 1, "biceps": .5},
    "barbell row": {"upperBack": 1, "lats": .5, "biceps": .5, "lowerBack": .3},
    "single arm DB row": {"upperBack": 1, "lats": .5, "biceps": .5},
    "rear delt flye": {"rearDelts": 1, "upperBack": .3},
    "face pulls": {"rearDelts": 1, "upperBack": .5},
    "back extension": {"lowerBack": 1, "glutes": .5, "hamstrings": .5},
    "EZ curl": {"biceps": 1, "forearms": .5},
    "hammer curls": {"biceps": 1, "forearms": .5},
    "reverse curl EZ": {"forearms": 1, "biceps": .5},
    "shrugs": {"upperBack": 1, "forearms": .3},
    "farmer hold": {"forearms": 1, "upperBack": .3},
    "neck isometrics": {"neck": 1},
    "squat": {"quads": 1, "glutes": .5, "adductors": .3, "lowerBack": .3},
    "leg press": {"quads": 1, "glutes": .5},
    "leg extension": {"quads": 1},
    "bodyweight squat": {"quads": 1, "glutes": .5},
    "deficit single leg squat": {"quads": 1, "glutes": .5},
    "RDL": {"hamstrings": 1, "glutes": .5, "lowerBack": .5},
    "seated leg curl": {"hamstrings": 1},
    "lying leg curl": {"hamstrings": 1},
    "hip thrust": {"glutes": 1, "hamstrings": .3},
    "standing calf": {"calves": 1},
    "horizontal calf": {"calves": 1},
    "seated calf bent knee": {"calves": 1},
    "hip abduction": {"abductors": 1},
    "adductor machine": {"adductors": 1},
}


@dataclass(frozen=True)
class Params:
    """THE VALUES IN USE, chosen 2026-10-07 by held-out error, not by the fit.

    With 16 sessions a free six-parameter fit overfits (held-out miss 2.50
    reps, worse than no model at 2.55). His hand values from Oct 6 with medium
    read as ONE rep in reserve - his own words for medium, "one more clean rep,
    no more" - did best: 2.08 on the last three sessions held out, 2.19 on the
    last five, against 2.55 and 2.47 with no fatigue at all. Carry from earlier
    days is in the model and OFF: the data cannot see it yet. Re-run `main` as
    the log grows and move these when the held-out numbers say to.
    """
    rir_easy: float = 3.0
    rir_medium: float = 1.0
    fast: float = 0.36         # fast tank drained per hard set
    tau: float = 195.0         # fast tank refill, seconds
    slow: float = 0.03         # slow tank drained per hard set, no refill in session
    carry: float = 0.0         # earlier days' drain, per hard set, fading over DAY_TAU_H

    def rir(self, feel: str | None) -> float | None:
        return {"easy": self.rir_easy, "medium": self.rir_medium,
                "heavy": 0.0, "failure": 0.0}.get(feel or "")


# --------------------------------------------------------------------------
# the rep formula
# --------------------------------------------------------------------------

def _divisor(weight_lb: float) -> float:
    # Goes to zero at about 3.85lb. Nothing he lifts is that light, but a
    # wrist curl at 5 must not divide by almost nothing.
    return max(1.0, -6.17 + 4.58 * math.log(max(weight_lb, 1.0)))


def one_rep_max(weight_lb: float, reps_to_failure: float) -> float:
    r = max(1.0, reps_to_failure)
    return weight_lb * (1 + (r - 1) ** 0.85 / _divisor(weight_lb))


def reps_at(weight_lb: float, one_rm: float) -> float:
    """The inverse: reps to failure at a weight, fresh, for a given max."""
    ratio = one_rm / weight_lb - 1
    return 1.0 if ratio <= 0 else 1 + (ratio * _divisor(weight_lb)) ** (1 / 0.85)


# --------------------------------------------------------------------------
# reading the document
# --------------------------------------------------------------------------

@dataclass
class Set:
    session: str
    start: float               # session start, seconds
    at: float                  # when the set ended, seconds
    seq: int
    machine: str
    load: float                # pounds on the body, bodyweight included
    reps: int
    feel: str | None
    rest: float | None


def load_sets(doc: dict) -> list[Set]:
    live = {s["id"]: s for s in doc.get("sessions", []) if not s.get("deletedAt")}
    out = []
    for r in doc.get("sets", []):
        session = live.get(r.get("sessionId"))
        if session is None or r.get("unit") == "plates_per_side":
            continue
        machine = (r.get("exercise") or {}).get("machine", "")
        if r.get("unit") == "bw":
            if machine not in BODY_SHARE:
                continue
            # ADDED WEIGHT (2026-10-11): a bw set's `weight` is what he hung
            # on himself - a belt, a vest, a dumbbell - and 0 when nothing.
            load = ((session.get("bodyweight") or BODYWEIGHT_LB) * BODY_SHARE[machine]
                    + (r.get("weight") or 0))
        else:
            load = r.get("weight") or 0
        if load <= 0 or (r.get("reps") or 0) <= 0:
            continue
        # GHOSTS: a single rep marked too easy (or not marked) is a mistap -
        # the Oct 3 lateral raise 15x1, the Sep 13 RDL 65x1. NOT every single
        # rep: a hold is logged as one (farmer hold 45x1, medium), and a real
        # heavy single says heavy. Tested 2026-10-07: dropping them changes no
        # prediction today (too easy already carries no capacity), so this is
        # correctness for the day one arrives with a real-looking feel.
        # Unusual-but-possible sets are NOT filtered: a robust median in place
        # of the mean was tried and was no better (2.10 vs 2.08 held out).
        if r["reps"] <= 1 and r.get("feel") in (None, "too easy"):
            continue
        out.append(Set(session["id"], session["startTs"], r["at"], r.get("seq", 0), machine,
                       float(load), int(r["reps"]), r.get("feel"), r.get("restS")))
    out.sort(key=lambda s: (s.start, s.seq))
    return out


# --------------------------------------------------------------------------
# fatigue
# --------------------------------------------------------------------------

def _muscles(machine: str) -> dict[str, float]:
    return MUSCLES.get(machine, {machine: 1.0})


def annotate(sets: list[Set], p: Params) -> list[tuple[Set, float]]:
    """Every set with the fatigue it was done under, 0 (fresh) to 0.9."""
    out = []
    fast: dict[str, float] = {}
    slow: dict[str, float] = {}
    history: list[tuple[float, dict[str, float], float]] = []   # (at, muscles, cost)
    session = None
    last_at = None
    for s in sets:
        if s.session != session:
            session, fast, slow, last_at = s.session, {}, {}, None
            # Carry from earlier days, by muscle.
            for at, muscles, cost in history:
                hours = (s.start - at) / 3600
                if 0 < hours < 5 * DAY_TAU_H:
                    for m, w in muscles.items():
                        slow[m] = slow.get(m, 0) + p.carry * cost * w * math.exp(-hours / DAY_TAU_H)
        if last_at is not None:
            gap = s.rest if s.rest and 0 < s.rest < 3600 else max(0.0, s.at - last_at)
            decay = math.exp(-gap / p.tau)
            fast = {m: v * decay for m, v in fast.items()}
        muscles = _muscles(s.machine)
        total = sum(muscles.values())
        f = sum(w * (fast.get(m, 0) + slow.get(m, 0)) for m, w in muscles.items()) / total
        out.append((s, min(FATIGUE_CAP, f)))
        cost = COST.get(s.feel or "", 0.6)
        for m, w in muscles.items():
            fast[m] = fast.get(m, 0) + p.fast * cost * w
            slow[m] = slow.get(m, 0) + p.slow * cost * w
        history.append((s.at, muscles, cost))
        last_at = s.at
    return out


def fresh_max(s: Set, fatigue: float, p: Params) -> float | None:
    rir = p.rir(s.feel)
    if rir is None:
        return None
    return one_rep_max(s.load, (s.reps + rir) / (1 - fatigue))


# --------------------------------------------------------------------------
# fitting
# --------------------------------------------------------------------------

def misses(sets: list[Set], p: Params, sessions: set[str] | None = None) -> list[float]:
    """How far off the model is, in reps, on two kinds of prediction:

    - WITHIN a session: each later set of an exercise from the earlier ones.
      This is what fits the fast tank and the feel offsets.
    - ACROSS sessions: each exercise's FIRST set from the sessions before it.
      This is the only test that sees time since the last session and the
      carry from earlier days; within-session prediction cannot, because a
      fatigue that lifts a whole day evenly cancels out of it.
    """
    out = []
    seen: dict[tuple[str, str], list[float]] = {}
    past: dict[str, list[tuple[float, float]]] = {}        # machine -> (at, session max)
    for s, f in annotate(sets, p):
        key = (s.session, s.machine)
        rir = p.rir(s.feel)
        earlier = seen.get(key)
        counted = rir is not None and (sessions is None or s.session in sessions)
        if earlier:
            capacity = sum(earlier) / len(earlier)
        elif past.get(s.machine):
            # Recency weighted, the way `estimates` weighs sessions.
            weights = [(m, 0.5 ** ((s.at - at) / 86_400 / HALF_LIFE_DAYS)) for at, m in past[s.machine]]
            capacity = sum(m * w for m, w in weights) / sum(w for _, w in weights)
        else:
            capacity = None
        if capacity is not None and counted:
            predicted = reps_at(s.load, capacity) * (1 - f) - rir
            out.append(abs(predicted - s.reps))
        m = fresh_max(s, f, p)
        if m is not None:
            if not earlier:
                # The session before this one is finished: file its mean.
                prev = [(k, v) for k, v in seen.items() if k[1] == s.machine and k[0] != s.session]
                for k, v in prev:
                    at = max(x.at for x in sets if x.session == k[0] and x.machine == s.machine)
                    past.setdefault(s.machine, []).append((at, sum(v) / len(v)))
                    del seen[k]
            seen.setdefault(key, []).append(m)
    return out


def mean(xs: list[float]) -> float:
    return sum(xs) / len(xs) if xs else float("nan")


GRID = {
    "rir_easy": [1.0, 3.0],
    "rir_medium": [0.0, 1.0],
    "fast": [0.1, 0.36],
    "tau": [90.0, 300.0],
    "slow": [0.0, 0.04],
    "carry": [0.0, 0.03],
}


def fit(sets: list[Set], train: set[str]) -> tuple[Params, float]:
    """The grid, then a walk outward from its best point one parameter at a
    time, so a best value on the grid's edge is not taken for the answer."""
    best, score = Params(), float("inf")
    for values in itertools.product(*GRID.values()):
        p = Params(**dict(zip(GRID, values)))
        m = mean(misses(sets, p, train))
        if m < score:
            best, score = p, m
    steps = {"rir_easy": .5, "rir_medium": .25, "fast": .05, "tau": 30.0, "slow": .01, "carry": .01}
    improved = True
    while improved:
        improved = False
        for name, step in steps.items():
            for sign in (-1, 1):
                value = getattr(best, name) + sign * step
                if value < 0 or (name == "tau" and value < 15):
                    continue
                p = Params(**{**best.__dict__, name: value})
                m = mean(misses(sets, p, train))
                if m < score - 1e-6:
                    best, score, improved = p, m, True
    return best, score


# --------------------------------------------------------------------------
# the estimate
# --------------------------------------------------------------------------



def estimates(sets: list[Set], p: Params, now: float | None = None) -> dict[str, dict]:
    """Per exercise: the fatigue-corrected max, recency weighted.

    Each session gives its best fresh max; the estimate is the weighted mean of
    those, weighted by how recent the session was (21 day half life) and how
    trustworthy its best set is (a heavy set of 8 says more than an easy 15).
    """
    now = now if now is not None else max(s.at for s in sets)
    per: dict[str, dict[str, tuple[float, float, float]]] = {}
    for s, f in annotate(sets, p):
        m = fresh_max(s, f, p)
        if m is None:
            continue
        trust = QUALITY.get(s.feel or "", 0) * (1.0 if s.reps <= 12 else 0.5)
        held = per.setdefault(s.machine, {}).get(s.session)
        if held is None or m * trust > held[0] * held[1]:
            per[s.machine][s.session] = (m, trust, s.at)
    out = {}
    for machine, days in per.items():
        weights = [(m, t * 0.5 ** ((now - at) / 86_400 / HALF_LIFE_DAYS)) for m, t, at in days.values()]
        total = sum(w for _, w in weights)
        if total <= 0:
            continue
        out[machine] = {"e1rm": round(sum(m * w for m, w in weights) / total, 1),
                        "sessions": len(days),
                        "latest": round(max(days.values(), key=lambda v: v[2])[0], 1)}
    return out


def main() -> None:
    doc = json.load(open(sys.argv[1]))
    sets = load_sets(doc)
    order = sorted({s.session for s in sets}, key=lambda i: min(x.start for x in sets if x.session == i))
    hold = set(order[-3:])
    train = set(order) - hold

    none = Params(fast=0, slow=0, carry=0)
    guessed = Params()
    fitted, train_score = fit(sets, train)
    print(f"sets {len(sets)}, sessions {len(order)}, held out {sorted(hold)}")
    for name, p in [("no fatigue", none), ("Oct 6 guesses", guessed), ("fitted", fitted)]:
        print(f"  {name:14} train {mean(misses(sets, p, train)):.2f}   "
              f"held out {mean(misses(sets, p, hold)):.2f} reps  ({len(misses(sets, p, hold))} sets)")
    print(f"  fitted: {fitted}")
    print()
    est = estimates(sets, fitted)
    epley = {}
    for s in sets:
        if s.feel is not None:
            epley[s.machine] = max(epley.get(s.machine, 0), s.load * (1 + s.reps / 30))
    for machine, row in sorted(est.items(), key=lambda kv: -kv[1]["sessions"]):
        print(f"  {machine:28} {row['e1rm']:7.1f}   latest {row['latest']:7.1f}   "
              f"epley best {epley.get(machine, 0):7.1f}   ({row['sessions']} sessions)")


if __name__ == "__main__":
    main()


def model(doc: dict, p: Params | None = None) -> tuple[dict[tuple[str, str], float], dict[str, dict]]:
    """What the MCP reads: each (session, exercise)'s best fatigue-corrected
    max, and the current estimate per exercise. One pass over the document."""
    p = p or Params()
    sets = load_sets(doc)
    per: dict[tuple[str, str], float] = {}
    for s, f in annotate(sets, p):
        m = fresh_max(s, f, p)
        if m is not None:
            key = (s.session, s.machine)
            per[key] = max(per.get(key, 0.0), round(m, 1))
    return per, (estimates(sets, p) if sets else {})
