#!/usr/bin/env python3
"""The merge, tested. Run with `python3 server/test_tally_sync.py`.

SPEC.md claims idempotence and two-way soft delete are tested, and until now
they were only ever checked by hand. The fourth test is the one that earned this
file: a single hand-written record with an ISO `startTs` took the whole endpoint
down, because the sort compared a float to a str.
"""
import importlib.util
import sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("tally_sync", Path(__file__).with_name("tally-sync.py"))
tally = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tally)
merge = tally.merge


def doc(sessions=(), sets=(), runs=()):
    return {"sessions": list(sessions), "sets": list(sets), "runs": list(runs), "version": 1}


def session(id, start=0.0, **rest):
    return dict(id=id, split="pull", gym="Main Gym", startTs=start, **rest)


def test_idempotent():
    """Sending the same document twice changes nothing."""
    a = doc([session("20260907", 100.0, endTs=200.0)], [{"id": "u1", "at": 150.0}])
    once = merge(doc(), a)
    twice = merge(once, a)
    assert once == twice, "merge is not idempotent"


def test_union_keeps_both_sides():
    """Sets are a pure union: neither side loses a row the other did not have."""
    mine = doc(sets=[{"id": "u1", "at": 1.0}])
    theirs = doc(sets=[{"id": "u2", "at": 2.0}])
    out = merge(mine, theirs)
    assert {s["id"] for s in out["sets"]} == {"u1", "u2"}


def test_corrected_set_travels():
    """A set edited on the phone replaces the copy already here."""
    server = doc(sets=[{"id": "u1", "at": 1.0, "reps": 8}])
    phone = doc(sets=[{"id": "u1", "at": 1.0, "reps": 10,
                       "edited": ["reps"], "updatedAt": 50.0}])
    out = merge(server, phone)
    assert len(out["sets"]) == 1
    assert out["sets"][0]["reps"] == 10, "the correction did not travel"
    assert out["sets"][0]["edited"] == ["reps"]
    # And the other way round, so it does not depend on who spoke first.
    back = merge(phone, server)
    assert back["sets"][0]["reps"] == 10, "an unstamped copy overwrote a correction"


def test_later_correction_wins():
    """Two edits of one set: the later one stands."""
    early = doc(sets=[{"id": "u1", "at": 1.0, "reps": 9, "updatedAt": 10.0}])
    late = doc(sets=[{"id": "u1", "at": 1.0, "reps": 11, "updatedAt": 20.0}])
    assert merge(early, late)["sets"][0]["reps"] == 11
    assert merge(late, early)["sets"][0]["reps"] == 11


def test_added_exercises_travel_and_the_later_edit_wins():
    """The catalog he builds on the phone reaches the server, and back."""
    phone = doc()
    phone["catalog"] = [{"id": "reverse pec dec", "machine": "reverse pec dec",
                         "split": "pull", "weight": 70.0, "unit": "lb",
                         "glyph": "armchair", "updatedAt": 10.0}]
    out = merge(doc(), phone)
    assert [e["id"] for e in out["catalog"]] == ["reverse pec dec"]

    heavier = doc()
    heavier["catalog"] = [dict(phone["catalog"][0], weight=80.0, updatedAt=20.0)]
    assert merge(out, heavier)["catalog"][0]["weight"] == 80.0
    assert merge(heavier, out)["catalog"][0]["weight"] == 80.0


def test_targets_and_plans_survive_a_phone_sync():
    """A list merge() does not name is deleted on both sides by one sync,
    because the phone adopts the reply. Targets and plans must ride through."""
    server = doc()
    server["targets"] = [{"id": "squat@main gym", "weight": 170.0, "updatedAt": 10.0}]
    server["plans"] = [{"id": "legs-b", "split": "legs", "exercises": ["RDL"],
                        "updatedAt": 10.0, "pushedAt": 10.0}]
    out = merge(server, doc())             # a phone that has never seen them
    assert [t["id"] for t in out["targets"]] == ["squat@main gym"]
    assert [p["id"] for p in out["plans"]] == ["legs-b"]
    newer = doc()
    newer["targets"] = [dict(server["targets"][0], weight=175.0, updatedAt=20.0)]
    assert merge(server, newer)["targets"][0]["weight"] == 175.0


def test_removing_an_added_exercise_travels():
    """A tombstoned catalog entry is not undone by the copy that predates it."""
    live = doc()
    live["catalog"] = [{"id": "pec dec", "machine": "pec dec", "split": "pull",
                        "weight": 70.0, "unit": "lb", "glyph": "armchair",
                        "updatedAt": 10.0}]
    removed = doc()
    removed["catalog"] = [dict(live["catalog"][0], deletedAt=30.0, updatedAt=30.0)]
    assert merge(live, removed)["catalog"][0].get("deletedAt") == 30.0
    assert merge(removed, live)["catalog"][0].get("deletedAt") == 30.0


def test_a_document_with_no_catalog_still_merges():
    """Every document written before this field existed."""
    out = merge(doc([session("20260907", 100.0)]), doc())
    assert out["catalog"] == []


def test_delete_travels():
    """A soft delete made on the phone reaches the server."""
    server = doc([session("20260907", 100.0, updatedAt=10.0)])
    phone = doc([session("20260907", 100.0, updatedAt=20.0, deletedAt=20.0)])
    out = merge(server, phone)
    assert out["sessions"][0].get("deletedAt") == 20.0


def test_restore_travels():
    """And so does bringing it back, which "a deleted copy wins" could never do."""
    server = doc([session("20260907", 100.0, updatedAt=20.0, deletedAt=20.0)])
    phone = doc([session("20260907", 100.0, updatedAt=30.0)])
    out = merge(server, phone)
    assert out["sessions"][0].get("deletedAt") is None


def test_retired_ids_only_ever_grow():
    """A spent session id must never come back, from either side.

    The phone forgets a removed day completely, so the retired list is the only
    memory that the id was used. If a merge dropped it, `mintSessionId` would
    hand it out again and the new session would adopt the old one's sets - which
    is exactly what happened to the 2026-09-08 leg day.
    """
    phone = doc()
    phone["retired"] = ["20260908a"]
    server = doc()
    server["retired"] = ["20260908b"]
    out = merge(server, phone)
    assert out["retired"] == ["20260908a", "20260908b"]
    # And a side that has never heard of the field cannot erase it.
    assert merge(out, doc())["retired"] == ["20260908a", "20260908b"]


def test_survives_a_record_it_does_not_understand():
    """A malformed timestamp must not take the endpoint down.

    Swift writes a Date as a float. This record carries an ISO string, which is
    what a hand-written fixture looks like, and sorting the two together used to
    raise TypeError and fail every sync.
    """
    junk = doc([session("20260908", "2026-09-08T10:00:00Z")], [{"id": "X", "at": "2026-09-08T10:05:00Z"}])
    real = doc([session("20260907", 100.0, endTs=200.0)], [{"id": "u1", "at": 150.0}])
    out = merge(junk, real)
    assert len(out["sessions"]) == 2 and len(out["sets"]) == 2
    # The one it cannot read sorts to the front rather than being dropped: this
    # server holds the only copy of some records, so it discards nothing.
    assert out["sessions"][0]["id"] == "20260908"



def test_gyms_travel_and_a_rename_wins():
    # A gym's name lives in `gyms`, keyed by the id records carry; the later
    # edit wins, so a rename on one side reaches the other.
    old = {"gyms": [{"id": "Main Gym", "name": "Main Gym", "updatedAt": 10.0}]}
    new = {"gyms": [{"id": "Main Gym", "name": "Main Gym East", "updatedAt": 20.0}]}
    assert merge(old, new)["gyms"][0]["name"] == "Main Gym East"
    assert merge(new, old)["gyms"][0]["name"] == "Main Gym East"
    # A document from before gyms still merges, and keeps the other side's.
    assert merge({}, new)["gyms"] == new["gyms"]

if __name__ == "__main__":
    failures = 0
    for name, fn in sorted(globals().items()):
        if not name.startswith("test_"):
            continue
        try:
            fn()
            print(f"ok    {name}")
        except AssertionError as error:
            failures += 1
            print(f"FAIL  {name}: {error}")
    print(f"\n{failures} failed")
    sys.exit(1 if failures else 0)
