#!/usr/bin/env python3
"""tally.example.com - the training log, served to a Claude session (MCP).

WHY THIS EXISTS

    `ctx` already serves ~/health to a phone session, and it is the right shape
    for what it holds: prose the desktop wrote, read-only, fetched whole. The
    set data is not that. It is 240 records and rising, it changes while he is
    standing in the gym, and the questions asked of it - what did the last three
    legs days look like, is squat still flat, what should today be - are
    computed answers, not files.

    So this serves the DOCUMENT, computed. It reads the same
    /var/lib/tally/tally.json that tally-sync merges into, holds nothing of its
    own, and every number it returns is derived from the records the phone
    wrote rather than transcribed anywhere.

WHAT IT IS

    A FastMCP server over Streamable HTTP with four read tools:

        overview()          where he is, in one call
        days(...)           whole sessions, as run
        exercise(machine)   one lift across its whole history
        live()              the session in progress, mid-day

    `overview` exists because the alternative is four round trips to answer
    "what should today be", and a phone session that has to ask four times will
    be asked to do it once and guess the rest.

THE SEP 15 DESIGN (GitHub #14), added 2026-10-06

    Five more reads - exercises, session, history, trend, runs - each answering
    inside an ENVELOPE: the clock, how fresh the document is and whether that
    is too stale to advise on mid-session, days since each split, the open
    session, and the changes since the last read (the server holds the cursor).

    Two writes, log and amend, both typed-not-measured and marked so, both under
    an flock on `<db>.lock` that tally-sync takes too. Then target, tag, plans,
    save_plan and push (GitHub #17), each riding on a field the app decodes.

THE CLOCK ON THE WIRE

    Dates in the document are FLOATS, seconds since 2001-01-01, because that is
    what Swift's JSONEncoder writes by default and nothing in the app overrides
    it. Hand-writing an ISO string into that file once took the sync endpoint
    down. Everything here converts on the way OUT and never back: what this
    server returns is ISO, because it is being read by a model, and what it
    reads is float, because that is what the phone writes.

REST AND DURATION ARE CONTEXT, NOT METRICS

    His standing rule, and it is carried here rather than left to whoever is
    reading: rest and time under load are recorded with every set and explain a
    bad set after the fact. They do not predict one, and nothing in this file
    aggregates them into a trend.

AUTH

    Identical in shape to ctx, for the reason ctx documents: Anthropic's
    infrastructure makes the request, not the phone, so a bearer token this
    server issued is the only account-specific signal. OIDCProxy faces Anthropic
    and is an ordinary confidential OIDC client against Authelia. Both connector
    fields are left blank; Anthropic self-registers.

RUN

    python3 server/tally_mcp.py     (env in /etc/tally-mcp/env on the server)
"""

from __future__ import annotations

import fcntl
import json
import os
import sys
import uuid
from contextlib import contextmanager
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Any

DB = Path(os.environ.get("TALLY_DB", "/var/lib/tally/tally.json"))

# Swift's reference date. A `Date` on the wire is seconds since 2001-01-01.
SWIFT_EPOCH = 978307200.0

# How many days back "recent" means when nothing says otherwise. Three weeks is
# about nine sessions, which is two or three of each split - enough to see a
# trend in any one of them and short enough that it is still this training
# block.
DEFAULT_SINCE_DAYS = 21


# --------------------------------------------------------------------------
# the document
# --------------------------------------------------------------------------


# THE FATIGUE-AWARE ESTIMATE (#24), in its own file beside this one. Every
# e1RM this server reports is the model's where it has one, Epley where not.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import estimate  # noqa: E402

def load(path: Path | None = None) -> dict:
    """The document as it stands, or an empty one.

    Never raises on a missing or unreadable file: this server is read-only and
    the phone is the source of truth, so an unreachable document is a reason to
    say "nothing here" rather than to fail a session mid-question.
    """
    path = path or DB
    try:
        return json.loads(path.read_text())
    except (OSError, json.JSONDecodeError):
        return {"sessions": [], "sets": [], "runs": [], "version": 1}


def moment(value: Any) -> str | None:
    """A Swift date as ISO, or None for anything that is not one."""
    if not isinstance(value, (int, float)):
        return None
    return datetime.fromtimestamp(value + SWIFT_EPOCH, UTC).isoformat()


def _seconds(value: Any) -> float | None:
    return float(value) + SWIFT_EPOCH if isinstance(value, (int, float)) else None


def live_sessions(doc: dict) -> list[dict]:
    """Every session that has not been removed, oldest first.

    A DELETED DAY IS GONE, not hidden: removal is final on the phone and the
    server holds the tombstone so the phone can forget it. Serving one here
    would hand back a day he deleted, which is the one thing the tombstone
    exists to prevent.
    """
    return sorted(
        (s for s in doc.get("sessions", []) if not s.get("deletedAt")),
        key=lambda s: _seconds(s.get("startTs")) or 0.0,
    )


def sets_of(doc: dict, session_id: str) -> list[dict]:
    return sorted(
        (s for s in doc.get("sets", []) if s.get("sessionId") == session_id),
        key=lambda s: s.get("seq", 0),
    )


# --------------------------------------------------------------------------
# shaping
# --------------------------------------------------------------------------

def set_view(record: dict) -> dict:
    """One set, as a reader needs it.

    PROVENANCE IS PART OF THE READING. `edited` names the fields he went back
    and corrected, and `added` means the whole row was typed after the day
    closed rather than measured while it ran. A number that was typed is worth
    less than one the machine watched happen, and hiding which is which would
    make every number worth the lesser of the two.
    """
    marks = record.get("edited") or []
    return {
        # What tally_amend and tally_tag take. Missing until #21, which left
        # both writes with nothing to point at.
        "id": record.get("id"),
        "seq": record.get("seq"),
        "exercise": (record.get("exercise") or {}).get("machine"),
        "gym": (record.get("exercise") or {}).get("gym"),
        "weight": record.get("weight"),
        "unit": record.get("unit"),
        "reps": record.get("reps"),
        "partials": record.get("partials") or 0,
        "feel": record.get("feel"),
        # Context, not metrics. See the module docstring.
        "rest_s": record.get("restS"),
        "duration_s": record.get("durationS"),
        "at": moment(record.get("at")),
        "typed": "added" in marks,
        "corrected": [m for m in marks if m != "added"],
    }


def day_view(doc: dict, session: dict, full: bool = True) -> dict:
    """One session: what it was, and every set in it."""
    records = sets_of(doc, session.get("id", ""))
    view = {
        "id": session.get("id"),
        "split": session.get("split"),
        "gym": gym_name(doc, session.get("gym")),
        "lead": (session.get("lead") or {}).get("machine"),
        "started": moment(session.get("startTs")),
        "ended": moment(session.get("endTs")),
        "open": session.get("endTs") is None,
        "sets": len(records),
        "exercises": _in_order(records),
        "tags": session.get("tags") or [],
        # Typed on the phone's idle screen, stamped on the day (2026-10-07).
        "bodyweight_lb": session.get("bodyweight"),
        # Planned and not done (#20). Bare rows, no reasons: `replaced_by` is
        # set when the machine was taken, absent for a plain skip.
        "skipped": [
            {k: v for k, v in {
                "exercise": s.get("machine"),
                "at": moment(s.get("at")),
                "slot": s.get("slot"),
                "replaced_by": s.get("replacedBy"),
            }.items() if v is not None}
            for s in session.get("skips") or []
        ],
    }
    if full:
        view["as_run"] = [set_view(r) for r in records]
    return view


def _in_order(records: list[dict]) -> list[str]:
    """The exercises of a day, in the order he actually did them."""
    seen: list[str] = []
    for record in records:
        machine = (record.get("exercise") or {}).get("machine")
        if machine and machine not in seen:
            seen.append(machine)
    return seen


def epley(weight: float, reps: int) -> float:
    """One-rep max, Epley. The app draws its capability line off this."""
    return round(weight * (1 + reps / 30), 1)


def e1rm(record: dict) -> float | None:
    """Epley for a set in POUNDS, and None for anything else (#21).

    A bodyweight set is stored at weight 0, so Epley called it 0 - a number
    that reads as a measurement and is not one. Plates per side is a count, not
    a load, and the sled's own weight is unknown, so 3 plates x8 came out as
    3.8. Absent is the honest answer for both.
    """
    if record.get("unit") != "lb":
        return None
    return epley(record.get("weight") or 0, record.get("reps") or 0)


def best_of(records: list[dict], maxes: dict | None = None) -> dict | None:
    """The set a day is remembered for: heaviest, ties broken by reps."""
    if not records:
        return None
    top = max(records, key=lambda r: (r.get("weight") or 0, r.get("reps") or 0))
    return {
        "weight": top.get("weight"),
        "unit": top.get("unit"),
        "reps": top.get("reps"),
        "feel": top.get("feel"),
        "e1rm": (maxes or {}).get((top.get("sessionId"), (top.get("exercise") or {}).get("machine")))
                or e1rm(top),
    }


def gap_days(doc: dict, session: dict) -> int | None:
    """Days since the last session of the SAME split before this one.

    The number the program is actually run on - a squat day four days after the
    last one is a different session from the same day two days after it.
    """
    start = _seconds(session.get("startTs"))
    if start is None:
        return None
    previous = [
        s for s in live_sessions(doc)
        if s.get("split") == session.get("split")
        and (_seconds(s.get("startTs")) or 0) < start
    ]
    if not previous:
        return None
    last = _seconds(previous[-1].get("startTs")) or 0
    return int((start - last) // 86400)


# --------------------------------------------------------------------------
# the four answers
# --------------------------------------------------------------------------

def overview(doc: dict, days_back: int = DEFAULT_SINCE_DAYS) -> dict:
    """WHERE HE IS, IN ONE CALL.

    Everything a session needs before it can say anything useful: what he has
    done lately, how long since each split, what each lift is currently good
    for, and whether he is in the middle of a day right now.

    One call rather than four, because a phone session that has to ask four
    times will be asked to ask once and guess the rest.
    """
    sessions = live_sessions(doc)
    cutoff = datetime.now(UTC) - timedelta(days=days_back)
    recent = [
        s for s in sessions
        if (_seconds(s.get("startTs")) or 0) >= cutoff.timestamp()
    ]

    since: dict[str, Any] = {}
    for split in ("push", "pull", "legs"):
        of_split = [s for s in sessions if s.get("split") == split]
        if not of_split:
            since[split] = None
            continue
        last = _seconds(of_split[-1].get("startTs")) or 0
        since[split] = {
            "id": of_split[-1].get("id"),
            "days_ago": int((datetime.now(UTC).timestamp() - last) // 86400),
        }

    alive = {s.get("id") for s in sessions}
    return {
        "generated": datetime.now(UTC).isoformat(),
        "sessions": len(sessions),
        # Sets of LIVE days only. The document still holds the sets of every
        # removed day until a sync carries the tombstone, and counting those
        # made the log look four times the size it is.
        "sets": len([s for s in doc.get("sets", []) if s.get("sessionId") in alive]),
        "window_days": days_back,
        "recent": [day_view(doc, s, full=False) for s in reversed(recent)],
        "last_of_each_split": since,
        "current_best": current_best(doc),
        "live": live(doc),
    }


def current_best(doc: dict) -> list[dict]:
    """The top set of every exercise he has ever done, newest first.

    BY e1RM, not by weight, because eight at 145 is a better set than three at
    155 and a table sorted by the number on the bar would say otherwise.
    """
    alive = {s.get("id") for s in live_sessions(doc)}
    by_machine: dict[str, list[dict]] = {}
    for record in doc.get("sets", []):
        if record.get("sessionId") not in alive:
            continue
        machine = (record.get("exercise") or {}).get("machine")
        if machine:
            by_machine.setdefault(machine, []).append(record)

    out = []
    current = estimate.model(doc)[1]
    for machine, records in by_machine.items():
        top = max(records, key=lambda r: (e1rm(r) or 0, r.get("weight") or 0, r.get("reps") or 0))
        out.append({
            "exercise": machine,
            "weight": top.get("weight"),
            "unit": top.get("unit"),
            "reps": top.get("reps"),
            "e1rm": (current.get(machine) or {}).get("e1rm") or e1rm(top),
            "e1rm_epley": e1rm(top),
            "on": moment(top.get("at")),
            "sets_logged": len(records),
        })
    return sorted(out, key=lambda row: row["on"] or "", reverse=True)


def days(doc: dict, since: str | None = None, split: str | None = None,
         limit: int = 8) -> list[dict]:
    """Whole sessions, newest first, as they were actually run."""
    sessions = live_sessions(doc)
    if split:
        sessions = [s for s in sessions if s.get("split") == split]
    if since:
        try:
            floor = datetime.fromisoformat(since).timestamp()
            sessions = [s for s in sessions if (_seconds(s.get("startTs")) or 0) >= floor]
        except ValueError:
            pass
    out = []
    for session in reversed(sessions[-limit:] if limit else sessions):
        view = day_view(doc, session)
        view["gap_days"] = gap_days(doc, session)
        view["best"] = best_of(sets_of(doc, session.get("id", "")), estimate.model(doc)[0])
        out.append(view)
    return out


def exercise(doc: dict, machine: str, limit: int = 40) -> dict:
    """ONE LIFT, ACROSS ITS WHOLE HISTORY.

    Two series, which are the two the app draws between sets and the two that
    answer different questions:

      capability - the best e1RM of the day. Whether he is getting stronger.
      stimulus   - the total weight moved that day. Whether he is doing enough
                   work to expect to.

    They come apart, and that is the point: his squat capability was flat from
    Aug 18 while stimulus fell by nearly half over the same weeks.
    """
    alive = {s.get("id"): s for s in live_sessions(doc)}
    records = [
        r for r in doc.get("sets", [])
        if r.get("sessionId") in alive
        and (r.get("exercise") or {}).get("machine", "").lower() == machine.lower()
    ]
    by_session: dict[str, list[dict]] = {}
    for record in records:
        by_session.setdefault(record["sessionId"], []).append(record)

    per_session = estimate.model(doc)[0]
    series = []
    for session_id, group in by_session.items():
        session = alive[session_id]
        series.append({
            "session": session_id,
            "on": moment(session.get("startTs")),
            "split": session.get("split"),
            "sets": len(group),
            "capability": per_session.get((session_id, (group[0].get("exercise") or {}).get("machine")))
                or max((e1rm(r) for r in group if e1rm(r) is not None), default=None),
            "stimulus": round(sum(
                (r.get("weight") or 0) * (r.get("reps") or 0) for r in group), 1),
            "as_run": [set_view(r) for r in sorted(group, key=lambda r: r.get("seq", 0))],
        })
    series.sort(key=lambda row: row["on"] or "", reverse=True)
    return {
        "exercise": machine,
        "sessions": len(series),
        "history": series[:limit],
    }


def live(doc: dict) -> dict | None:
    """THE DAY IN PROGRESS, or nothing.

    The reason sync moved from twice a day to once a set: mid-session is when
    the server is most stale and when a question about the day is most worth
    asking. What is here is what the phone last sent, and it says when that was
    so a stale answer can be recognised as one.
    """
    open_days = [s for s in live_sessions(doc) if s.get("endTs") is None]
    if not open_days:
        return None
    session = open_days[-1]
    records = sets_of(doc, session.get("id", ""))
    plan = [e.get("machine") for e in (session.get("plan") or []) if e.get("machine")]
    done = _in_order(records)
    return {
        "id": session.get("id"),
        "split": session.get("split"),
        "gym": gym_name(doc, session.get("gym")),
        "started": moment(session.get("startTs")),
        "last_set_at": moment(records[-1].get("at")) if records else None,
        "sets": len(records),
        "done": done,
        "to_come": [machine for machine in plan if machine not in done],
        "as_run": [set_view(r) for r in records],
    }


# --------------------------------------------------------------------------
# the Sep 15 design (GitHub #14): envelope, more reads, two writes
# --------------------------------------------------------------------------

# The schema of what this server RETURNS, not of the document. Bumped when a
# reader would have to change.
SCHEMA = 2

# The phone syncs once a set. Mid-session, a document older than this is
# answering about a gym floor that has moved on, and Claude is told so.
STALE_AFTER_S = 15 * 60

# Where the "changes since your last read" cursor lives. The SERVER holds it,
# because the model on the other end has no memory between chats.
CURSOR = Path(os.environ.get("TALLY_MCP_CURSOR", "/var/lib/tally/mcp-cursor.json"))

# At most this many changes in one envelope. A cursor a month old would
# otherwise hand back the whole log as a "diff".
MAX_CHANGES = 10


def _stamp(record: dict) -> float:
    """When a record last changed: its edit stamp, or when it happened."""
    return max(_seconds(record.get("updatedAt")) or 0.0, _seconds(record.get("at")) or 0.0)


def envelope(doc: dict, path: Path | None = None, cursor: Path | None = None,
             now: datetime | None = None, advance: bool = True) -> dict:
    """WHAT EVERY ANSWER CARRIES, so no answer is read without its context.

    The clock and timezone (he trains across midnight and a model guessing the
    date is how a day gets misfiled), how fresh the document is and whether
    that is too old to advise on, the days since each split, the open session
    and what he is on, and the changes since the last read.
    """
    now = now or datetime.now(UTC)
    path = path or DB
    cursor = cursor or CURSOR
    try:
        synced = path.stat().st_mtime
    except OSError:
        synced = None
    open_day = live(doc)
    age = None if synced is None else now.timestamp() - synced
    current = open_day["as_run"][-1]["exercise"] if open_day and open_day["as_run"] else None

    try:
        since = float(json.loads(cursor.read_text()).get("since", 0))
    except (OSError, ValueError, AttributeError):
        since = 0.0
    alive = {s.get("id") for s in live_sessions(doc)}
    changed = sorted(
        (r for r in doc.get("sets", [])
         if r.get("sessionId") in alive and _stamp(r) > since),
        key=_stamp)
    if advance:
        try:
            cursor.parent.mkdir(parents=True, exist_ok=True)
            cursor.write_text(json.dumps({"since": now.timestamp()}))
        except OSError:
            pass

    gaps = {}
    for split in ("push", "pull", "legs"):
        of_split = [x for x in live_sessions(doc) if x.get("split") == split]
        last = _seconds(of_split[-1].get("startTs")) if of_split else None
        gaps[split] = None if last is None else int((now.timestamp() - last) // 86400)

    return {
        "now": now.astimezone().isoformat(),
        "tz": str(now.astimezone().tzinfo),
        "synced_at": None if synced is None else datetime.fromtimestamp(synced, UTC).isoformat(),
        # Stale only matters while a day is open: a week-old file with no
        # session in progress is simply the log.
        "stale": bool(open_day) and (age is None or age > STALE_AFTER_S),
        "days_since": gaps,
        "open_session": open_day["id"] if open_day else None,
        "current_exercise": current,
        "changes": {
            "count": len(changed),
            "shown": [set_view(r) for r in changed[-MAX_CHANGES:]],
            "first_read": since == 0.0,
        },
        "schema": SCHEMA,
    }


def exercises(doc: dict) -> list[dict]:
    """EVERY EXERCISE HE HAS LOGGED, per gym, with its last numbers.

    The canonical names are the ones on the sets, because that is the key a set
    records under - a model inventing "Squat (barbell)" would log to nothing.
    Per gym, because numbers from one never compare to the other. Call once per
    chat.
    """
    alive = {s.get("id") for s in live_sessions(doc)}
    last: dict[tuple, dict] = {}
    for record in sorted(doc.get("sets", []), key=lambda r: _seconds(r.get("at")) or 0):
        if record.get("sessionId") not in alive:
            continue
        ex = record.get("exercise") or {}
        last[(ex.get("machine"), ex.get("gym"))] = record
    for added in doc.get("catalog") or []:
        key = (added.get("machine"), None)
        if not added.get("deletedAt") and not any(k[0] == key[0] for k in last):
            last[key] = {"weight": added.get("weight"), "unit": added.get("unit")}
    return sorted(({
        "exercise": machine,
        "gym": gym_name(doc, gym),
        "unit": record.get("unit"),
        "last_weight": record.get("weight"),
        "last_reps": record.get("reps"),
        "last_on": moment(record.get("at")),
    } for (machine, gym), record in last.items()), key=lambda r: (r["exercise"] or "", r["gym"] or ""))


def session(doc: dict, which: str | None = None) -> dict | None:
    """One day as run: by id, by split (the latest of it), or the open one."""
    sessions = live_sessions(doc)
    if not which:
        open_days = [x for x in sessions if x.get("endTs") is None]
        chosen = open_days[-1] if open_days else None
    elif which in ("push", "pull", "legs"):
        of_split = [x for x in sessions if x.get("split") == which]
        chosen = of_split[-1] if of_split else None
    else:
        chosen = next((x for x in sessions if x.get("id") == which), None)
    if chosen is None:
        return None
    view = day_view(doc, chosen)
    view["gap_days"] = gap_days(doc, chosen)
    return view


def history(doc: dict, machine: str, gym: str | None = None, limit: int = 30) -> dict:
    """EVERY SET OF ONE EXERCISE, newest first, at ONE gym.

    Never mixes gyms by default: the gym is the one he last did it at unless
    named, because the same name at two gyms is two different machines.
    """
    alive = {s.get("id") for s in live_sessions(doc)}
    records = [
        r for r in doc.get("sets", [])
        if r.get("sessionId") in alive
        and (r.get("exercise") or {}).get("machine", "").lower() == machine.lower()
    ]
    records.sort(key=lambda r: _seconds(r.get("at")) or 0)
    gym = gym_id(doc, gym)
    if gym is None and records:
        gym = (records[-1].get("exercise") or {}).get("gym")
    if gym is not None:
        records = [r for r in records if (r.get("exercise") or {}).get("gym") == gym]
    return {
        "exercise": machine,
        "gym": gym_name(doc, gym),
        "sets": [dict(set_view(r), session=r.get("sessionId"))
                 for r in reversed(records[-limit:] if limit else records)],
    }


def trend(doc: dict, machine: str, points: int = 10) -> dict:
    """THE TWO LINES, last `points` days, with the rest each day was run at.

    Capability (best e1RM) and stimulus (weight moved). The rest per point is
    the median rest of that day, and it is CONTEXT for reading the point - a
    flat capability on short rests is not the same flat - never a third line.
    """
    full = exercise(doc, machine, limit=points)
    out = []
    for row in reversed(full["history"]):
        rests = sorted(r["rest_s"] for r in row["as_run"] if r.get("rest_s"))
        out.append({
            "on": row["on"],
            "session": row["session"],
            "capability": row["capability"],
            "stimulus": row["stimulus"],
            "sets": row["sets"],
            "median_rest_s": rests[len(rests) // 2] if rests else None,
        })
    return {"exercise": machine, "points": out}


def runs(doc: dict, limit: int = 10) -> list[dict]:
    """Runs, newest first: date, distance, pace, duration. No splits or HR."""
    out = []
    for run in sorted(doc.get("runs", []), key=lambda r: _seconds(r.get("date")) or 0,
                      reverse=True)[:limit]:
        km = (run.get("distanceM") or 0) / 1000
        pace = run.get("paceSPerKm")
        out.append({
            "id": run.get("id"),
            "on": moment(run.get("date")),
            "distance_km": round(km, 2),
            "pace_s_per_km": pace,
            "duration_s": round(km * pace) if pace else None,
        })
    return out


# ---- writes ---------------------------------------------------------------
#
# THE DOCUMENT HAS TWO WRITERS NOW, this and tally-sync, in two processes. Both
# take an exclusive flock on `<db>.lock` around read-modify-write, and both
# write through a temp file and a rename. Without the lock, a sync landing
# between this server's read and its write would be silently undone.
#
# EVERY DATE WRITTEN IS A FLOAT, seconds since 2001. An ISO string in that file
# makes the whole document undecodable by the phone (see CLAUDE.md).

FEELS = ("too easy", "easy", "medium", "heavy", "failure")
UNITS = ("lb", "bw", "plates_per_side")


@contextmanager
def locked(path: Path | None = None):
    path = path or DB
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path.with_suffix(".lock"), "a") as handle:
        fcntl.flock(handle, fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(handle, fcntl.LOCK_UN)


def _save(doc: dict, path: Path) -> None:
    temporary = path.with_suffix(".mcp.tmp")
    temporary.write_text(json.dumps(doc, indent=2, sort_keys=True))
    temporary.replace(path)


def _swift_now(now: datetime | None = None) -> float:
    return (now or datetime.now(UTC)).timestamp() - SWIFT_EPOCH


def log_set(doc: dict, exercise_name: str, weight: float, reps: int,
            feel: str | None = None, note: str | None = None,
            session_id: str | None = None, split: str | None = None,
            unit: str = "lb", gym: str | None = None,
            now: datetime | None = None) -> dict:
    """APPEND ONE SET, typed rather than measured. Mutates `doc`; returns the set.

    Into `session_id`, or the open session, or a NEW one when there is
    neither - which needs `split`. Rest and duration are left ABSENT, never
    zero: nothing timed this set, and a zero would read as a measurement. It is
    marked `added`, the app's own word for a row typed after the fact.
    """
    if feel is not None and feel not in FEELS:
        raise ValueError(f"feel must be one of {FEELS}")
    if unit not in UNITS:
        raise ValueError(f"unit must be one of {UNITS}")
    if reps < 0 or weight < 0:
        raise ValueError("weight and reps cannot be negative")
    stamp = _swift_now(now)
    sessions = live_sessions(doc)
    target = None
    if session_id:
        target = next((x for x in sessions if x.get("id") == session_id), None)
        if target is None:
            raise ValueError(f"no live session {session_id}")
    else:
        open_days = [x for x in sessions if x.get("endTs") is None]
        target = open_days[-1] if open_days else None
    if target is None:
        if split not in ("push", "pull", "legs"):
            raise ValueError("no open session: pass split to start one")
        day = (now or datetime.now(UTC)).astimezone().strftime("%Y%m%d")
        taken = {x.get("id") for x in doc.get("sessions", [])} | set(doc.get("retired") or [])
        new_id, suffix = day, iter("bcdefghijklmnopqrstuvwxyz")
        while new_id in taken:
            new_id = day + next(suffix)
        gym = gym_id(doc, gym) or (sessions[-1].get("gym") if sessions else "Main Gym")
        target = {"id": new_id, "split": split, "gym": gym, "startTs": stamp,
                  "updatedAt": stamp}
        doc.setdefault("sessions", []).append(target)
    record = {
        "id": str(uuid.uuid4()).upper(),
        "sessionId": target["id"],
        "seq": len(sets_of(doc, target["id"])) + 1,
        "exercise": {"machine": exercise_name, "gym": gym_id(doc, gym) or target.get("gym")},
        "weight": float(weight),
        "unit": unit,
        "reps": int(reps),
        "partials": 0,
        "at": stamp,
        "edited": ["added"],
        "updatedAt": stamp,
    }
    if feel:
        record["feel"] = feel
    if note:
        record["note"] = note
    doc.setdefault("sets", []).append(record)
    return record


def amend_set(doc: dict, set_id: str, field: str, value: Any,
              now: datetime | None = None) -> dict:
    """CORRECT ONE FIELD OF ONE SET, and say so on the record.

    The field goes into `edited` exactly as the phone's own corrections do, so
    the asterisk shows on the phone and the merge prefers this copy by its
    `updatedAt`. Only the fields a person can be wrong about: weight, reps,
    partials, feel.
    """
    record = next((r for r in doc.get("sets", []) if str(r.get("id")).upper() == set_id.upper()),
                  None)
    if record is None:
        raise ValueError(f"no set {set_id}")
    if field == "weight":
        value = float(value)
    elif field in ("reps", "partials"):
        value = int(value)
    elif field == "feel":
        if value not in FEELS:
            raise ValueError(f"feel must be one of {FEELS}")
    else:
        raise ValueError("field must be weight, reps, partials or feel")
    if record.get(field) == value:
        return record
    record[field] = value
    record["edited"] = sorted(set(record.get("edited") or []) | {field})
    record["updatedAt"] = _swift_now(now)
    return record


# ---- targets, tags, plans (GitHub #17) -----------------------------------
#
# Each rides on a field the app now decodes (`Document.targets`, `.plans`,
# `Session.tags`, `LiftSet.tags`), so it survives the phone's next sync.

SPLITS = ("push", "pull", "legs")


def gym_name(doc: dict, gym_id: str | None) -> str | None:
    """THE NAME HE SEES for a gym id (2026-10-11). Records carry the id; the
    name lives in `gyms`. A gym from before ids has its name as its id, and
    may have no entry, so the id is the answer then."""
    if gym_id is None:
        return None
    for gym in doc.get("gyms") or []:
        if gym.get("id") == gym_id and not gym.get("deletedAt"):
            return gym.get("name") or gym_id
    return gym_id


def gym_id(doc: dict, given: str | None) -> str | None:
    """A gym as a chat names it - by name, any case, or by id - as the id the
    records carry. Unknown names pass through: a new gym, as before ids."""
    if given is None:
        return None
    for gym in doc.get("gyms") or []:
        if gym.get("deletedAt"):
            continue
        if gym.get("id") == given or (gym.get("name") or "").lower() == given.lower():
            return gym.get("id")
    known = {s.get("gym") for s in doc.get("sessions", [])}
    for gym in known:
        if gym and gym.lower() == given.lower():
            return gym
    return given


def _gym_of(doc: dict, machine: str) -> str:
    """The gym he last did this at, or the last gym at all."""
    for record in sorted(doc.get("sets", []), key=lambda r: _seconds(r.get("at")) or 0,
                         reverse=True):
        if (record.get("exercise") or {}).get("machine") == machine:
            return record["exercise"].get("gym") or "Main Gym"
    sessions = live_sessions(doc)
    return sessions[-1].get("gym", "Main Gym") if sessions else "Main Gym"


def set_target(doc: dict, machine: str, weight: float, reps: int,
               note: str | None = None, gym: str | None = None,
               now: datetime | None = None) -> dict:
    """WHAT THE NEXT TIME SHOULD BE, shown on the phone at READY.

    One per exercise per gym: a new one replaces the old by id. It stops
    showing once that exercise has been done on a later day.
    """
    gym = gym_id(doc, gym) or _gym_of(doc, machine)
    target = {
        "id": f"{machine}@{gym}".lower(),
        "exercise": {"machine": machine, "gym": gym},
        "weight": float(weight),
        "reps": int(reps),
        "updatedAt": _swift_now(now),
    }
    if note:
        target["note"] = note
    targets = [t for t in doc.get("targets") or [] if t.get("id") != target["id"]]
    doc["targets"] = targets + [target]
    return target


def add_tag(doc: dict, kind: str, ident: str, tag: str,
            now: datetime | None = None) -> dict:
    """A short queryable mark on a session or a set. Bumps `updatedAt` so the
    merge keeps the tagged copy."""
    tag = tag.strip().lower()
    if not tag or len(tag) > 32:
        raise ValueError("a tag is a short phrase, 1 to 32 characters")
    pool = doc.get("sessions" if kind == "session" else "sets", []) if kind in ("session", "set") else None
    if pool is None:
        raise ValueError("kind must be session or set")
    record = next((r for r in pool if str(r.get("id")).upper() == ident.upper()), None)
    if record is None:
        raise ValueError(f"no {kind} {ident}")
    tags = record.get("tags") or []
    if tag not in tags:
        record["tags"] = tags + [tag]
        record["updatedAt"] = _swift_now(now)
    return record


def plans(doc: dict, split: str | None = None) -> list[dict]:
    """Saved preset days, as orders. Pushed ones say when."""
    return [{
        "id": p.get("id"), "split": p.get("split"), "name": p.get("name"),
        "exercises": p.get("exercises", []), "pushed": moment(p.get("pushedAt")),
    } for p in doc.get("plans") or []
        if not p.get("deletedAt") and (split is None or p.get("split") == split)]


def save_plan(doc: dict, split: str, name: str, exercise_names: list[str],
              now: datetime | None = None) -> dict:
    """A preset day: split, name, ORDER. Weights default to last time, always.

    THE NAME IS ONE OF THE PHONE'S THREE PILLS: A, B or Custom, ids `push-a`,
    `push-b`, `push-custom`. Any other name saved a plan the idle screen never
    shows, which looks like it worked and did nothing (2026-10-07).
    """
    if split not in SPLITS:
        raise ValueError(f"split must be one of {SPLITS}")
    if not exercise_names:
        raise ValueError("a plan needs at least one exercise")
    slot = {"a": "A", "b": "B", "custom": "Custom"}.get(name.strip().lower())
    if slot is None:
        raise ValueError("name must be A, B or Custom: the three days the phone offers per split")
    name = slot
    ident = f"{split}-{name}".lower().replace(" ", "-")
    old = next((p for p in doc.get("plans") or [] if p.get("id") == ident), {})
    plan = {"id": ident, "split": split, "name": name, "exercises": list(exercise_names),
            "updatedAt": _swift_now(now)}
    if old.get("pushedAt") is not None:
        plan["pushedAt"] = old["pushedAt"]
    doc["plans"] = [p for p in doc.get("plans") or [] if p.get("id") != ident] + [plan]
    return plan


def push_plan(doc: dict, plan_id: str, now: datetime | None = None) -> dict:
    """Send a plan to the phone: its idle screen proposes it for that split
    until a day of the split has been done."""
    plan = next((p for p in doc.get("plans") or []
                 if p.get("id") == plan_id and not p.get("deletedAt")), None)
    if plan is None:
        raise ValueError(f"no plan {plan_id}")
    stamp = _swift_now(now)
    plan["pushedAt"] = stamp
    plan["updatedAt"] = stamp
    return plan


def push_day(doc: dict, split: str, exercise_names: list[str],
             now: datetime | None = None) -> dict:
    """A DAY FOR HIM, in one call: written as that split's CUSTOM slot and
    pushed, so the phone's next idle screen for the split opens on it with the
    `custom` pill lit (2026-10-07). A and B are left alone - they are his
    presets, and a one-off day from a chat is not a new preset."""
    save_plan(doc, split, "Custom", exercise_names, now)
    return push_plan(doc, f"{split}-custom", now)


# --------------------------------------------------------------------------
# what ctx used to serve (folded in 2026-10-06, ctx retired)
# --------------------------------------------------------------------------
#
# ctx.example.com served two more things to phone sessions, and this server took
# them over so there is one connector instead of two:
#
#   - the HEALTH CONTEXT that ctxpush rsyncs from the laptop (read only), and
#   - the INBOX, an append-only log a phone session writes notes into.
#
# PATH SAFETY is ctx's, unchanged: get_context resolves a request against an
# index built by walking the published tree, and serves only paths already in
# it. Traversal, symlink escape and absolute paths are not filtered, they are
# unrepresentable. The inbox is grafted into the index under a reserved name.

CTX_ROOT = Path(os.environ.get("TALLY_CTX_ROOT", "/var/lib/ctx")).resolve()
INBOX = Path(os.environ.get("TALLY_CTX_LOG", "/var/lib/ctx-log/inbox.md")).resolve()
INBOX_REL = "inbox/log.md"
INBOX_TYPES = ("lift", "run", "food", "weight", "note")
INBOX_MAX_CHARS = 500
CTX_MAX_BYTES = 2 * 1024 * 1024
CTX_SUFFIXES = {".md", ".txt", ".json"}


def context_index() -> dict[str, dict]:
    """{relpath: metadata} for every publishable file. Rebuilt per call, so a
    read returns what was published minutes ago. Symlinks are skipped."""
    out: dict[str, dict] = {}
    if CTX_ROOT.is_dir():
        for path in sorted(CTX_ROOT.rglob("*")):
            if path.is_symlink() or not path.is_file():
                continue
            if path.suffix.lower() not in CTX_SUFFIXES:
                continue
            try:
                resolved = path.resolve(strict=True)
                resolved.relative_to(CTX_ROOT)
                stat = resolved.stat()
            except (OSError, ValueError):
                continue
            if stat.st_size > CTX_MAX_BYTES:
                continue
            rel = path.relative_to(CTX_ROOT).as_posix()
            out[rel] = {"path": rel, "namespace": rel.split("/")[0] if "/" in rel else "",
                        "bytes": stat.st_size,
                        "generated": datetime.fromtimestamp(stat.st_mtime, UTC).isoformat()}
    if INBOX.is_file():
        stat = INBOX.stat()
        out[INBOX_REL] = {"path": INBOX_REL, "namespace": "inbox", "bytes": stat.st_size,
                          "generated": datetime.fromtimestamp(stat.st_mtime, UTC).isoformat()}
    return out


def get_context(path: str) -> str:
    """One published file's text, by a path exactly as the index lists it."""
    entry = context_index().get(path)
    if entry is None:
        raise ValueError(f"no such context file: {path!r}. Call list_context() for valid paths.")
    source = INBOX if path == INBOX_REL else CTX_ROOT / path
    return source.read_text(encoding="utf-8", errors="replace")


def append_context(kind: str, text: str, now: datetime | None = None) -> str:
    """ONE server-stamped line onto the inbox. Cannot edit anything.

    One call is exactly one line: newlines and control characters collapse,
    so injected content cannot forge a second entry with its own timestamp.
    The timestamp is the server's, so nothing can be backdated. On the server the file
    also carries `chattr +a` and this service has no capability to clear it.
    """
    kind = (kind or "").strip().lower()
    if kind not in INBOX_TYPES:
        raise ValueError(f"type must be one of {', '.join(INBOX_TYPES)}, got {kind!r}")
    cleaned = " ".join(str(text).split())
    cleaned = "".join(ch for ch in cleaned if ch.isprintable())
    if not cleaned:
        raise ValueError("text is empty after normalisation")
    if len(cleaned) > INBOX_MAX_CHARS:
        raise ValueError(f"text is {len(cleaned)} chars, limit is {INBOX_MAX_CHARS}")
    stamp = (now or datetime.now(UTC)).strftime("%Y-%m-%dT%H:%MZ")
    line = f"- {stamp} [{kind}] {cleaned}\n"
    with INBOX.open("a", encoding="utf-8") as handle:
        handle.write(line)
    return line.strip()


# --------------------------------------------------------------------------
# hardening (ctx's, ported)
# --------------------------------------------------------------------------
#
# Bounds on everything a write tool accepts. The caller is the owner, through a
# token only this server issues, but the TEXT comes from a model that may have
# read something hostile; a bound is cheap and makes "write a megabyte into the
# training log" unrepresentable.

LIMITS = {"name": 64, "note": 200, "tag": 32, "plan_items": 30, "weight": 2000.0, "reps": 200}


def bounded_text(value: str | None, field: str, limit: int) -> str | None:
    if value is None:
        return None
    cleaned = "".join(ch for ch in " ".join(str(value).split()) if ch.isprintable())
    if len(cleaned) > limit:
        raise ValueError(f"{field} is {len(cleaned)} chars, limit is {limit}")
    if not cleaned:
        raise ValueError(f"{field} is empty")
    return cleaned


def bounded_numbers(weight: float, reps: int) -> None:
    if not (0 <= float(weight) <= LIMITS["weight"]):
        raise ValueError(f"weight must be 0 to {LIMITS['weight']}")
    if not (0 <= int(reps) <= LIMITS["reps"]):
        raise ValueError(f"reps must be 0 to {LIMITS['reps']}")


NOTIFYD_URL = os.environ.get("TALLY_MCP_NOTIFYD_URL", "http://127.0.0.1:8121").rstrip("/")


def notify(title: str, body: str, category: str, level: str = "chatter") -> None:
    """Fire and forget to notifyd on loopback. Never breaks a request."""
    import logging
    import urllib.request
    if not NOTIFYD_URL:
        return
    request = urllib.request.Request(
        f"{NOTIFYD_URL}/notify",
        data=json.dumps({"level": level, "category": category, "node": "the server",
                         "title": title, "body": body, "source": "tally-mcp"}).encode(),
        headers={"Content-Type": "application/json"}, method="POST")
    try:
        urllib.request.urlopen(request, timeout=5).close()
        logging.getLogger("tally-mcp").info("notify sent: %s", title)
    except Exception as exc:  # noqa: BLE001 - alerting is best effort
        logging.getLogger("tally-mcp").warning("notify failed: %s", exc)


class AlertLimiter:
    """ctx's shaping, unchanged: the first auth failure from a source pages at
    once, then a 10s dedup window that DOUBLES while traffic persists (cap 30
    min), plus a global 20 an hour so rotating sources cannot page-storm.
    Harder pushing produces quieter alerting, not louder."""

    BASE_WINDOW = 10.0
    MAX_WINDOW = 1800.0
    MAX_PER_HOUR = 20

    def __init__(self) -> None:
        import threading
        self._state: dict[str, dict] = {}
        self._bucket: list[float] = []
        self._lock = threading.Lock()

    def _bucket_ok(self, now: float) -> bool:
        self._bucket = [t for t in self._bucket if now - t < 3600]
        if len(self._bucket) >= self.MAX_PER_HOUR:
            return False
        self._bucket.append(now)
        return True

    def admit(self, key: str, now: float | None = None) -> tuple[bool, int, float]:
        import time
        now = time.monotonic() if now is None else now
        with self._lock:
            state = self._state.get(key)
            if state is None or now - state["last_event"] > state["window"] * 2:
                self._state[key] = {"window": self.BASE_WINDOW, "opened": now,
                                    "last_event": now, "suppressed": 0}
                return (self._bucket_ok(now), 0, self.BASE_WINDOW)
            state["last_event"] = now
            if now - state["opened"] < state["window"]:
                state["suppressed"] += 1
                return (False, state["suppressed"], state["window"])
            suppressed = state["suppressed"]
            state["suppressed"] = 0
            state["opened"] = now
            state["window"] = (min(state["window"] * 2, self.MAX_WINDOW)
                               if suppressed else self.BASE_WINDOW)
            return (self._bucket_ok(now), suppressed, state["window"])


class Coalescer:
    """One notification per minute for successful tool calls, not one per call."""

    WINDOW = 60.0

    def __init__(self) -> None:
        import threading
        self._events: list[str] = []
        self._timer = None
        self._lock = threading.Lock()

    def add(self, event: str) -> None:
        import threading
        with self._lock:
            self._events.append(event)
            if self._timer is None:
                self._timer = threading.Timer(self.WINDOW, self._flush)
                self._timer.daemon = True
                self._timer.start()

    def _flush(self) -> None:
        with self._lock:
            events, self._events, self._timer = self._events, [], None
        if events:
            notify(f"tally accessed ({len(events)})", "\n".join(events),
                   category="tally.access", level="chatter")


class AuthEventMiddleware:
    """Every auth-relevant outcome to journald prefixed AUTH; the rare ones to
    notifyd. A 401 is the intrusion signal - nothing legitimate fails auth
    here - and a new DCR client or an approved grant changes what can reach
    the server, so both page. Refreshes are logged, never pushed."""

    def __init__(self, app, limiter: AlertLimiter | None = None) -> None:
        self.app = app
        self.limiter = limiter or AlertLimiter()

    async def __call__(self, scope, receive, send):
        import logging
        log = logging.getLogger("tally-mcp")
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        async def send_wrapper(message):
            if message["type"] == "http.response.start":
                status = message["status"]
                path = scope.get("path", "")
                method = scope.get("method", "")
                headers = dict(scope.get("headers") or {})
                client = (scope.get("client") or ("?", 0))[0]
                real = headers.get(b"x-real-ip", b"").decode(errors="replace") or client
                agent = headers.get(b"user-agent", b"?").decode(errors="replace")[:120]
                if status in (401, 403):
                    log.warning("AUTH deny %s %s %s from=%s ua=%s", status, method, path, real, agent)
                    alert, suppressed, window = self.limiter.admit(real)
                    if alert:
                        extra = (f"\n(+{suppressed} more in the last {window / 2:.0f}s; "
                                 f"now reporting every {window:.0f}s)") if suppressed else ""
                        notify(f"tally-mcp: AUTH FAILURE {status}",
                               f"{method} {path}\nfrom {real}\nUA: {agent}{extra}",
                               category="security.auth_failure", level="warning")
                elif status < 400 and path in ("/register", "/token", "/consent", "/auth/callback"):
                    log.info("AUTH ok %s %s %s from=%s ua=%s", status, method, path, real, agent)
                    if path == "/register" and method == "POST":
                        notify("tally-mcp: new MCP client registered",
                               f"A client completed dynamic registration.\nfrom {real}\n"
                               f"UA: {agent}\nExpected only when you add the connector.",
                               category="tally.grant", level="problem")
                    elif path == "/consent" and method == "POST":
                        notify("tally-mcp: grant approved",
                               f"A connector authorisation was approved.\nfrom {real}\nUA: {agent}",
                               category="tally.grant", level="problem")
            await send(message)

        await self.app(scope, receive, send_wrapper)


# --------------------------------------------------------------------------
# the server
# --------------------------------------------------------------------------

UPSTREAM_SCOPES = ["openid", "profile", "email", "offline_access"]


def build_app():
    """The ASGI app. Reads its config from the environment (/etc/tally-mcp/env
    on the server). Imports live here so the shaping above tests with no fastmcp.

    AUTH is ctx's arrangement, and ctx's server.py comments are the reference
    for every awkward parameter: OIDCProxy faces Anthropic (DCR, its own JWTs)
    and is an ordinary confidential OIDC client against Authelia, which
    authenticates the owner under two_factor. Both connector fields in
    claude.ai are left blank."""
    from fastmcp import FastMCP
    from fastmcp.server.auth.oidc_proxy import OIDCProxy
    from starlette.middleware import Middleware

    base_url = os.environ["TALLY_MCP_BASE_URL"]
    host = base_url.split("://", 1)[-1].split("/")[0]

    class ScopedOIDCProxy(OIDCProxy):
        def _prepare_scopes_for_token_exchange(self, scopes: list[str]) -> list[str]:
            return sorted(set(scopes) | set(UPSTREAM_SCOPES))

        def _prepare_scopes_for_upstream_refresh(self, scopes: list[str]) -> list[str]:
            return sorted(set(scopes) | set(UPSTREAM_SCOPES))

    auth = ScopedOIDCProxy(
        config_url=os.environ["TALLY_MCP_OIDC_CONFIG_URL"],
        client_id=os.environ["TALLY_MCP_CLIENT_ID"],
        client_secret=os.environ["TALLY_MCP_CLIENT_SECRET"],
        base_url=base_url,
        jwt_signing_key=os.environ["TALLY_MCP_JWT_SIGNING_KEY"],
        verify_id_token=True,
        extra_authorize_params={"scope": " ".join(UPSTREAM_SCOPES)},
        allowed_client_redirect_uris=["https://claude.ai/*", "https://*.claude.ai/*",
                                      "https://claude.com/*", "https://*.claude.com/*"],
        require_authorization_consent=True,
        forward_resource=False,
    )
    auth.update_default_scopes(UPSTREAM_SCOPES)

    mcp = FastMCP("tally", auth=auth, instructions=(
        "The owner's training log, live from the phone, plus his health context "
        "and an inbox for notes. Call tally_overview() first for training; "
        "list_context() for health files and the inbox. Rest and time under load "
        "are CONTEXT, never a trend. A set marked typed or corrected was entered "
        "by hand; weigh it accordingly. Newer tools answer inside an envelope: if "
        "envelope.stale is true while a session is open, do not give mid-session "
        "advice. Log with names exactly as tally_exercises gives them. "
        "append_context records a note for the desktop; it cannot edit anything."))

    coalescer = Coalescer()

    def wrapped(result: Any) -> dict:
        return {"envelope": envelope(load()), "result": result}

    def write(what: str, change) -> dict:
        with locked():
            doc = load()
            result = change(doc)
            _save(doc, DB)
        notify("tally: write", what, category="tally.write", level="chatter")
        return wrapped(result)

    def seen(event: str):
        coalescer.add(event)

    @mcp.tool
    def tally_overview(days_back: int = DEFAULT_SINCE_DAYS) -> dict:
        """Where he is, in one call. Start here."""
        seen("overview")
        return overview(load(), max(1, min(int(days_back), 365)))

    @mcp.tool
    def tally_days(since: str | None = None, split: str | None = None, limit: int = 8) -> list[dict]:
        """Whole sessions, newest first, as they were actually run."""
        seen("days")
        return days(load(), since, split, max(1, min(int(limit), 60)))

    @mcp.tool
    def tally_exercise(machine: str, limit: int = 40) -> dict:
        """One lift across its history, with its capability and stimulus lines."""
        seen("exercise")
        return exercise(load(), bounded_text(machine, "machine", LIMITS["name"]),
                        max(1, min(int(limit), 200)))

    @mcp.tool
    def tally_live() -> dict | None:
        """The session in progress, or nothing. For mid-day questions."""
        seen("live")
        return live(load())

    @mcp.tool
    def tally_exercises() -> dict:
        """Every exercise's canonical name, unit, gym and last numbers. Once per chat."""
        seen("exercises")
        return wrapped(exercises(load()))

    @mcp.tool
    def tally_session(which: str | None = None) -> dict:
        """A day as run: an id, a split (its latest day), or nothing for the open one."""
        seen("session")
        return wrapped(session(load(), bounded_text(which, "which", 16) if which else None))

    @mcp.tool
    def tally_history(exercise: str, gym: str | None = None, limit: int = 30) -> dict:
        """Every set of one exercise at one gym, newest first. Never mixes gyms."""
        seen("history")
        return wrapped(history(load(), bounded_text(exercise, "exercise", LIMITS["name"]),
                               bounded_text(gym, "gym", LIMITS["name"]) if gym else None,
                               max(1, min(int(limit), 200))))

    @mcp.tool
    def tally_trend(exercise: str) -> dict:
        """Capability and stimulus, last 10 days, with each day's median rest as context."""
        seen("trend")
        return wrapped(trend(load(), bounded_text(exercise, "exercise", LIMITS["name"])))

    @mcp.tool
    def tally_runs(limit: int = 10) -> dict:
        """Runs, newest first: date, distance, pace, duration."""
        seen("runs")
        return wrapped(runs(load(), max(1, min(int(limit), 100))))

    @mcp.tool
    def tally_plans(split: str | None = None) -> dict:
        """Saved preset days (orders only)."""
        seen("plans")
        return wrapped(plans(load(), split if split in SPLITS else None))

    @mcp.tool
    def tally_log(exercise: str, weight: float, reps: int, feel: str | None = None,
                  note: str | None = None, session_id: str | None = None,
                  split: str | None = None, unit: str = "lb") -> dict:
        """Append a TYPED set (marked added; no rest or duration). Use the exact
        name from tally_exercises. Starts a session when none is open, which
        needs split. Refuse if the envelope says stale mid-session."""
        name = bounded_text(exercise, "exercise", LIMITS["name"])
        bounded_numbers(weight, reps)
        text = bounded_text(note, "note", LIMITS["note"]) if note else None
        return write(f"log {name} {weight}x{reps}",
                     lambda d: set_view(log_set(d, name, weight, reps, feel, text,
                                                session_id, split, unit)))

    @mcp.tool
    def tally_amend(set_id: str, field: str, value: str) -> dict:
        """Correct weight, reps, partials or feel on one set. Marked as edited."""
        ident = bounded_text(set_id, "set_id", 64)
        if field == "weight":
            bounded_numbers(float(value), 0)
        elif field in ("reps", "partials"):
            bounded_numbers(0, int(value))
        return write(f"amend {ident} {field}={value}",
                     lambda d: set_view(amend_set(d, ident, field, value)))

    @mcp.tool
    def tally_target(exercise: str, weight: float, reps: int, note: str | None = None,
                     gym: str | None = None) -> dict:
        """Set what the NEXT time of an exercise should be. The phone shows it at READY."""
        name = bounded_text(exercise, "exercise", LIMITS["name"])
        bounded_numbers(weight, reps)
        text = bounded_text(note, "note", LIMITS["note"]) if note else None
        where = bounded_text(gym, "gym", LIMITS["name"]) if gym else None
        return write(f"target {name} {weight}x{reps}",
                     lambda d: set_target(d, name, weight, reps, text, where))

    @mcp.tool
    def tally_tag(kind: str, id: str, tag: str) -> dict:
        """Mark a session or set with a short queryable tag (kind: session|set)."""
        ident = bounded_text(id, "id", 64)
        return write(f"tag {kind} {ident} {tag}", lambda d: add_tag(d, kind, ident, tag))

    @mcp.tool
    def tally_save_plan(split: str, name: str, exercises: list[str]) -> dict:
        """Write one of the phone's three days for a split: name A, B or Custom,
        and the exercise ORDER (exact names from tally_exercises). The idle screen
        shows it at once; A and B are his presets, Custom is a one-off. To make
        it the NEXT proposal too, use tally_push (or tally_push_day for Custom)."""
        title = bounded_text(name, "name", LIMITS["name"])
        if len(exercises) > LIMITS["plan_items"]:
            raise ValueError(f"a plan holds at most {LIMITS['plan_items']} exercises")
        names = [bounded_text(e, "exercise", LIMITS["name"]) for e in exercises]
        return write(f"save plan {split} {title}", lambda d: save_plan(d, split, title, names))

    @mcp.tool
    def tally_push(plan_id: str) -> dict:
        """Send a saved plan to the phone as its next proposal for that split."""
        ident = bounded_text(plan_id, "plan_id", 100)
        return write(f"push {ident}", lambda d: push_plan(d, ident))

    @mcp.tool
    def tally_push_day(split: str, exercises: list[str]) -> dict:
        """Push a day to the phone for that split: the exercise ORDER (exact names
        from tally_exercises). It becomes the split's Custom slot and the next
        proposal, leaving presets A and B untouched. Weights default to last time."""
        if len(exercises) > LIMITS["plan_items"]:
            raise ValueError(f"a plan holds at most {LIMITS['plan_items']} exercises")
        names = [bounded_text(e, "exercise", LIMITS["name"]) for e in exercises]
        return write(f"push day {split}", lambda d: push_day(d, split, names))

    @mcp.tool
    def list_context() -> dict:
        """List the published health files and the inbox, with size and age. Call first."""
        files = context_index()
        seen(f"list_context ({len(files)} files)")
        return {"root": base_url, "generated": datetime.now(UTC).isoformat(),
                "count": len(files), "files": list(files.values())}

    @mcp.tool
    def get_context(path: str) -> str:
        """One published file's text, by a path exactly as list_context gives it."""
        try:
            text = globals()["get_context"](path)
        except ValueError:
            notify("tally-mcp: unknown context path", f"get_context({path!r})",
                   category="tally.access", level="warning")
            raise
        seen(f"get_context {path}")
        return text

    @mcp.tool
    def append_context(type: str, text: str) -> str:
        """Append one timestamped line to the owner's inbox. Cannot edit anything.

        `type` is one of lift, run, food, weight, note. One short line. To
        correct something, append a new entry saying so."""
        line = globals()["append_context"](type, text)
        notify("tally: inbox entry", line, category="tally.log", level="chatter")
        return f"logged: {line}"

    return mcp.http_app(
        middleware=[Middleware(AuthEventMiddleware)],
        # DNS-rebinding protection: answer only to the name we are served as.
        allowed_hosts=[host, "127.0.0.1", "localhost"],
        allowed_origins=["https://claude.ai", "https://claude.com"],
    )


def main() -> None:
    import logging
    import uvicorn
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    port = int(os.environ.get("TALLY_MCP_PORT", "8095"))
    logging.getLogger("tally-mcp").info("tally-mcp on 127.0.0.1:%s, db %s, ctx %s",
                                        port, DB, CTX_ROOT)
    uvicorn.run(build_app(), host="127.0.0.1", port=port, log_level="info",
                proxy_headers=True, forwarded_allow_ips="127.0.0.1")


if __name__ == "__main__":
    main()
