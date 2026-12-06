#!/usr/bin/env python3
"""The MCP's shaping, tested. Run with `python3 server/test_tally_mcp.py`.

Everything here runs against a document built in memory, with no fastmcp, no
network and no auth - which is the whole reason the shaping lives in plain
functions and only the tool wiring is behind `main()`.

The tests worth having are the ones where being wrong would be quiet: a removed
day coming back, a hand-typed set reading like a measured one, and the clock,
which has taken the sync endpoint down once already.
"""
import importlib.util
import sys
from datetime import UTC, datetime
from pathlib import Path

spec = importlib.util.spec_from_file_location(
    "tally_mcp", Path(__file__).with_name("tally_mcp.py"))
tally = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tally)


def swift(iso: str) -> float:
    """An ISO instant as the float the app would have written."""
    return datetime.fromisoformat(iso).timestamp() - tally.SWIFT_EPOCH


def session(id, split="legs", start="2026-09-08T23:00:00+00:00",
            end="2026-09-09T00:10:00+00:00", **rest):
    out = dict(id=id, split=split, gym="Main Gym", startTs=swift(start), **rest)
    if end:
        out["endTs"] = swift(end)
    return out


def lift(session_id, seq, machine="squat", weight=155.0, reps=8,
         at="2026-09-08T23:20:00+00:00", unit="lb", **rest):
    return dict(id=f"{session_id}-{seq}", sessionId=session_id, seq=seq,
                exercise={"machine": machine, "gym": "Main Gym"},
                weight=weight, unit=unit, reps=reps, partials=0,
                at=swift(at), **rest)


def doc(sessions=(), sets=()):
    return {"sessions": list(sessions), "sets": list(sets), "runs": [], "version": 1}


def test_skips_and_set_ids_reach_the_reader():
    """Planned-not-done rows come out bare, and every set carries its id (#20, #21)."""
    at = swift("2026-10-06T23:40:00+00:00")
    d = doc([session("20261006f", split="push", bodyweight=174.0, skips=[
        {"machine": "incline barbell", "at": at, "slot": 0, "replacedBy": "incline dumbbell"},
        {"machine": "shoulder press machine", "at": at, "slot": 4},
    ])], [lift("20261006f", 1, machine="incline dumbbell")])
    day = tally.days(d)[0]
    assert day["skipped"][0]["replaced_by"] == "incline dumbbell", day["skipped"]
    assert "replaced_by" not in day["skipped"][1], day["skipped"]
    assert day["skipped"][1]["at"].startswith("2026-10-06T"), day["skipped"]
    assert day["as_run"][0]["id"] == "20261006f-1"
    assert day["bodyweight_lb"] == 174.0


def test_no_estimated_max_without_pounds():
    """Bodyweight and plates per side get no e1RM rather than a fake one (#21)."""
    d = doc([session("20261005")], [
        lift("20261005", 1, machine="dips", weight=0, unit="bodyweight", reps=13),
        lift("20261005", 2, machine="leg press", weight=3, unit="platesPerSide", reps=8),
        lift("20261005", 3, machine="squat", weight=185.0, reps=8),
    ])
    best = {row["exercise"]: row["e1rm"] for row in tally.current_best(d)}
    assert best["dips"] is None and best["leg press"] is None, best
    assert best["squat"] == tally.epley(185.0, 8), best
    assert tally.exercise(d, "dips")["history"][0]["capability"] is None


def test_plans_are_only_the_three_slots():
    """A, B or Custom, any case; anything else would be invisible on the phone."""
    d = doc()
    assert tally.save_plan(d, "legs", "b", ["squat"])["id"] == "legs-b"
    assert tally.save_plan(d, "legs", "CUSTOM", ["squat"])["name"] == "Custom"
    try:
        tally.save_plan(d, "legs", "heavy day", ["squat"])
        raise AssertionError("an unnamed slot was accepted")
    except ValueError:
        pass


def test_a_pushed_day_is_the_custom_slot():
    """push_day writes `<split>-custom`, pushes it, and leaves A and B alone."""
    d = doc()
    tally.save_plan(d, "push", "A", ["incline barbell", "dips"])
    plan = tally.push_day(d, "push", ["flat dumbbell", "dips", "pushdown V bar"])
    assert plan["id"] == "push-custom" and plan["pushedAt"], plan
    assert [p["id"] for p in d["plans"]] == ["push-a", "push-custom"], d["plans"]
    assert d["plans"][0]["exercises"] == ["incline barbell", "dips"]
    again = tally.push_day(d, "push", ["dips"])
    assert again["exercises"] == ["dips"] and len(d["plans"]) == 2


def test_the_model_reads_fatigue():
    """With feels on the sets, e1RM is the fatigue model's, and a third set
    done tired is not read as a weaker lifter (#24)."""
    sets = [lift("20261005", i, weight=185.0, reps=r, feel=f, restS=150,
                 at=f"2026-10-05T23:{10 + 4 * i}:00+00:00")
            for i, (r, f) in enumerate([(8, "medium"), (8, "heavy"), (6, "heavy")], start=1)]
    d = doc([session("20261005", start="2026-10-05T23:00:00+00:00", end="2026-10-06T00:00:00+00:00")], sets)
    best = {row["exercise"]: row for row in tally.current_best(d)}["squat"]
    assert best["e1rm"] > best["e1rm_epley"], best
    per, _ = tally.estimate.model(d)
    assert per[("20261005", "squat")] > tally.epley(185.0, 8)


def test_dates_come_out_iso():
    """A float on the wire is an ISO string on the way out, and never back."""
    d = doc([session("20260908")], [lift("20260908", 1)])
    day = tally.days(d)[0]
    assert day["started"].startswith("2026-09-08T"), day["started"]
    assert day["as_run"][0]["at"].startswith("2026-09-08T")


def test_a_removed_day_stays_removed():
    """A tombstoned session is gone here too, and takes its sets with it."""
    d = doc([session("20260908"), session("20260906", deletedAt=swift("2026-09-07T00:00:00+00:00"))],
            [lift("20260908", 1), lift("20260906", 1)])
    assert [day["id"] for day in tally.days(d)] == ["20260908"]
    assert tally.overview(d)["sessions"] == 1
    # And its sets go with it: the document still carries them until a sync
    # takes the tombstone to the server.
    assert tally.overview(d)["sets"] == 1
    assert [row["exercise"] for row in tally.current_best(d)] == ["squat"]


def test_typed_sets_say_so():
    """Provenance survives the shaping: hand-entered data is marked as such."""
    d = doc([session("20260908")],
            [lift("20260908", 1, edited=["added"]),
             lift("20260908", 2, edited=["reps", "weight"])])
    run = tally.days(d)[0]["as_run"]
    assert run[0]["typed"] is True and run[0]["corrected"] == []
    assert run[1]["typed"] is False and run[1]["corrected"] == ["reps", "weight"]


def test_best_is_by_estimated_max_not_by_weight():
    """Eight at 145 beats three at 155, and the table has to agree."""
    d = doc([session("20260908")],
            [lift("20260908", 1, weight=155.0, reps=3),
             lift("20260908", 2, weight=145.0, reps=8)])
    best = tally.current_best(d)[0]
    assert best["weight"] == 145.0 and best["reps"] == 8, best


def test_gap_is_days_since_the_same_split():
    """Legs to legs, not session to session."""
    d = doc([
        session("20260904", split="legs", start="2026-09-04T23:00:00+00:00",
                end="2026-09-05T00:00:00+00:00"),
        session("20260906", split="push", start="2026-09-06T23:00:00+00:00",
                end="2026-09-07T00:00:00+00:00"),
        session("20260908", split="legs"),
    ])
    assert tally.gap_days(d, d["sessions"][2]) == 4


def test_live_is_the_open_day_and_what_is_left_of_it():
    """Mid-session: what is done, and what the plan still has in it."""
    open_day = session("20260914", split="pull", end=None,
                       plan=[{"machine": "wide grip pull ups", "gym": "Main Gym"},
                             {"machine": "barbell row", "gym": "Main Gym"},
                             {"machine": "ez curl", "gym": "Main Gym"}])
    d = doc([open_day], [lift("20260914", 1, machine="wide grip pull ups",
                              at="2026-09-14T23:10:00+00:00")])
    now = tally.live(d)
    assert now["id"] == "20260914"
    assert now["done"] == ["wide grip pull ups"]
    assert now["to_come"] == ["barbell row", "ez curl"]
    assert tally.overview(d)["live"]["sets"] == 1


def test_live_is_nothing_when_no_day_is_open():
    assert tally.live(doc([session("20260908")], [lift("20260908", 1)])) is None


def test_exercise_carries_both_lines():
    """Capability and stimulus are different questions and come apart."""
    d = doc([
        session("20260904", start="2026-09-04T23:00:00+00:00",
                end="2026-09-05T00:00:00+00:00"),
        session("20260908"),
    ], [
        lift("20260904", 1, weight=150.0, reps=8, at="2026-09-04T23:20:00+00:00"),
        lift("20260904", 2, weight=150.0, reps=8, at="2026-09-04T23:30:00+00:00"),
        lift("20260908", 1, weight=155.0, reps=8),
    ])
    out = tally.exercise(d, "SQUAT")          # and case does not matter
    assert out["sessions"] == 2
    newest = out["history"][0]
    assert newest["session"] == "20260908"
    assert newest["capability"] == tally.epley(155.0, 8)
    # One set of 155x8 is less work than two of 150x8, while capability rose.
    assert newest["stimulus"] == 1240.0
    assert out["history"][1]["stimulus"] == 2400.0


def test_a_missing_document_is_empty_not_an_error():
    """The phone is the source of truth; an unreadable file is not a crash."""
    empty = tally.load(Path("/nonexistent/tally.json"))
    assert empty["sessions"] == [] and tally.live(empty) is None
    assert tally.overview(empty)["sets"] == 0


# ---- the Sep 15 design (GitHub #14) ----------------------------------------

import json as _json
import tempfile as _tempfile


def test_envelope_flags_a_stale_open_day_and_tracks_changes():
    """Stale means an open day the phone has not synced; the cursor advances."""
    with _tempfile.TemporaryDirectory() as tmp:
        db, cursor = Path(tmp) / "tally.json", Path(tmp) / "cursor.json"
        d = doc([session("20260914", end=None)],
                [lift("20260914", 1, at="2026-09-14T23:10:00+00:00")])
        db.write_text(_json.dumps(d))
        old = datetime.fromtimestamp(db.stat().st_mtime, UTC)
        first = tally.envelope(d, db, cursor, now=old)
        assert first["stale"] is False and first["open_session"] == "20260914"
        assert first["changes"]["count"] == 1 and first["changes"]["first_read"]
        assert first["current_exercise"] == "squat"
        later = datetime.fromtimestamp(old.timestamp() + 3600, UTC)
        second = tally.envelope(d, db, cursor, now=later)
        assert second["stale"] is True
        assert second["changes"]["count"] == 0, "cursor did not advance"


def test_envelope_is_not_stale_without_an_open_day():
    with _tempfile.TemporaryDirectory() as tmp:
        db = Path(tmp) / "tally.json"
        d = doc([session("20260908")], [lift("20260908", 1)])
        db.write_text(_json.dumps(d))
        far = datetime.fromtimestamp(db.stat().st_mtime + 86400 * 30, UTC)
        assert tally.envelope(d, db, Path(tmp) / "c.json", now=far)["stale"] is False


def test_history_never_mixes_gyms():
    """The same name at two gyms is two machines."""
    other = lift("20260908", 2, weight=90.0, at="2026-09-08T23:40:00+00:00")
    other["exercise"] = {"machine": "squat", "gym": "Second Gym"}
    d = doc([session("20260908")], [lift("20260908", 1), other])
    assert {r["gym"] for r in tally.history(d, "squat")["sets"]} == {"Second Gym"}
    assert [r["weight"] for r in tally.history(d, "squat", gym="Main Gym")["sets"]] == [155.0]
    gyms = {(r["exercise"], r["gym"]) for r in tally.exercises(d)}
    assert gyms == {("squat", "Main Gym"), ("squat", "Second Gym")}


def test_logged_sets_are_floats_typed_and_untimed():
    """A write must decode on the phone: float dates, no fake rest, marked typed."""
    d = doc([session("20260908")], [lift("20260908", 1)])
    record = tally.log_set(d, "RDL", 145, 8, feel="easy", split="legs")
    assert isinstance(record["at"], float) and isinstance(record["updatedAt"], float)
    assert "restS" not in record and "durationS" not in record
    assert record["edited"] == ["added"]
    new_day = d["sessions"][-1]
    assert new_day["id"] != "20260908" and isinstance(new_day["startTs"], float)
    assert record["sessionId"] == new_day["id"] and record["seq"] == 1
    assert tally.set_view(record)["typed"] is True


def test_logging_into_the_open_day_and_refusals():
    d = doc([session("20260914", end=None)], [lift("20260914", 1)])
    record = tally.log_set(d, "squat", 155, 7)
    assert record["sessionId"] == "20260914" and record["seq"] == 2
    for bad in (dict(feel="great"), dict(unit="kg")):
        try:
            tally.log_set(d, "squat", 155, 7, **bad)
            raise AssertionError(f"accepted {bad}")
        except ValueError:
            pass
    try:
        tally.log_set(doc(), "squat", 155, 7)
        raise AssertionError("started a day with no split")
    except ValueError:
        pass


def test_amend_marks_the_field_like_the_phone_does():
    d = doc([session("20260908")], [lift("20260908", 1)])
    record = tally.amend_set(d, "20260908-1", "reps", "9")
    assert record["reps"] == 9 and record["edited"] == ["reps"]
    assert isinstance(record["updatedAt"], float)
    assert tally.set_view(record)["corrected"] == ["reps"]


def test_writes_hold_the_file_lock():
    """The lock is a real flock another process would block on."""
    import fcntl
    with _tempfile.TemporaryDirectory() as tmp:
        db = Path(tmp) / "tally.json"
        with tally.locked(db):
            with open(db.with_suffix(".lock"), "a") as other:
                try:
                    fcntl.flock(other, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    raise AssertionError("lock was not held")
                except BlockingIOError:
                    pass


def test_a_target_replaces_the_last_one_for_that_exercise():
    d = doc([session("20260908")], [lift("20260908", 1)])
    tally.set_target(d, "squat", 165, 8)
    tally.set_target(d, "squat", 170, 8, note="if 165 moved fast")
    assert len(d["targets"]) == 1
    target = d["targets"][0]
    assert target["weight"] == 170.0 and target["id"] == "squat@main gym"
    assert isinstance(target["updatedAt"], float)


def test_tags_stamp_the_record_and_do_not_repeat():
    d = doc([session("20260908")], [lift("20260908", 1)])
    tally.add_tag(d, "session", "20260908", "New Gym")
    tally.add_tag(d, "session", "20260908", "new gym")
    assert d["sessions"][0]["tags"] == ["new gym"]
    assert isinstance(d["sessions"][0]["updatedAt"], float)
    tally.add_tag(d, "set", "20260908-1", "shoulder click")
    assert d["sets"][0]["tags"] == ["shoulder click"]


def test_a_plan_is_saved_then_pushed():
    d = doc()
    plan = tally.save_plan(d, "legs", "B", ["RDL", "squat"])
    assert plan["id"] == "legs-b" and "pushedAt" not in plan
    tally.push_plan(d, "legs-b")
    assert isinstance(d["plans"][0]["pushedAt"], float)
    # Saving it again keeps it pushed.
    tally.save_plan(d, "legs", "B", ["squat", "RDL"])
    assert d["plans"][0]["exercises"] == ["squat", "RDL"]
    assert "pushedAt" in d["plans"][0]
    assert tally.plans(d, "legs")[0]["pushed"].startswith("20")


# ---- what ctx used to serve, and its hardening ----------------------------

def _context_tree(tmp):
    root = Path(tmp) / "ctx"
    (root / "health").mkdir(parents=True)
    (root / "health" / "all.md").write_text("# health\n")
    inbox = Path(tmp) / "ctx-log" / "inbox.md"
    inbox.parent.mkdir()
    inbox.write_text("# ctx inbox\n")
    (Path(tmp) / "secret.env").write_text("TOKEN=x")
    (root / "health" / "escape.md").symlink_to(Path(tmp) / "secret.env")
    tally.CTX_ROOT, tally.INBOX = root.resolve(), inbox.resolve()
    return root, inbox


def test_context_paths_cannot_leave_the_tree():
    with _tempfile.TemporaryDirectory() as tmp:
        _context_tree(tmp)
        assert set(tally.context_index()) == {"health/all.md", "inbox/log.md"}
        assert tally.get_context("health/all.md") == "# health\n"
        for hostile in ["../../../../etc/passwd", "/etc/passwd", "health/../../secret.env",
                        "health/escape.md", "health/all.md\x00.txt", "%2e%2e%2fsecret.env",
                        "health//all.md", "./health/all.md", "~/health/all.md",
                        "/etc/tally-mcp/env", str(Path(tmp) / "secret.env")]:
            try:
                tally.get_context(hostile)
                raise AssertionError(f"served {hostile!r}")
            except ValueError:
                pass


def test_inbox_is_one_stamped_line_per_call():
    with _tempfile.TemporaryDirectory() as tmp:
        _, inbox = _context_tree(tmp)
        before = inbox.read_text()
        for kind, text in [("rm -rf", "x"), ("", "x"), ("note", "   "),
                           ("note", "A" * (tally.INBOX_MAX_CHARS + 1))]:
            try:
                tally.append_context(kind, text)
                raise AssertionError(f"accepted {kind!r} {text[:10]!r}")
            except ValueError:
                pass
        tally.append_context("note", "real\n- 2020-01-01T00:00Z [lift] FORGED")
        after = inbox.read_text()
        assert after.startswith(before), "history was rewritten"
        added = after[len(before):].splitlines()
        assert len(added) == 1 and "FORGED" in added[0], added
        assert added[0].startswith("- " + datetime.now(UTC).strftime("%Y-%m-%dT"))


def test_write_inputs_are_bounded():
    for bad in [("x" * 65, "name", 64), ("", "name", 64)]:
        try:
            tally.bounded_text(*bad)
            raise AssertionError(f"accepted {bad[0][:10]!r}")
        except ValueError:
            pass
    assert tally.bounded_text("  RDL\n", "name", 64) == "RDL"
    for weight, reps in [(-1, 5), (2001, 5), (100, -1), (100, 201)]:
        try:
            tally.bounded_numbers(weight, reps)
            raise AssertionError(f"accepted {weight}x{reps}")
        except ValueError:
            pass


def test_alerting_gets_quieter_under_a_flood():
    limiter = tally.AlertLimiter()
    sent = sum(limiter.admit("1.2.3.4", now=float(t))[0] for t in range(0, 3600, 2))
    assert 1 <= sent <= 12, f"{sent} pages in an hour of failures"
    rotating = tally.AlertLimiter()
    sent = sum(rotating.admit(f"10.0.0.{i}", now=float(i))[0] for i in range(200))
    assert sent == rotating.MAX_PER_HOUR, sent



def test_gyms_show_by_name_and_resolve_from_one():
    # Records carry the gym id; `gyms` names it. A renamed gym shows its new
    # name, and a chat may name it by either, any case.
    d = {"sessions": [{"id": "20261001", "split": "push", "gym": "Main Gym",
                       "startTs": 0.0}],
         "gyms": [{"id": "Main Gym", "name": "Main Gym East", "updatedAt": 1.0}]}
    assert tally.gym_name(d, "Main Gym") == "Main Gym East"
    assert tally.gym_id(d, "main gym east") == "Main Gym"
    assert tally.gym_id(d, "Main Gym") == "Main Gym"
    # A gym from before ids, with no entry: its name is its id.
    assert tally.gym_name({}, "Second Gym") == "Second Gym"
    assert tally.gym_id({"sessions": [{"gym": "Second Gym"}]}, "second gym") == "Second Gym"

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
