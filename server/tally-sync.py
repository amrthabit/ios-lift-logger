#!/usr/bin/env python3
"""tally-sync - the other half of the phone, on the LAN.

SELF CONTAINED ON PURPOSE. stdlib only, one file, its own state directory. It
lives in the app's repo rather than in `mono` because tally is not homelab
infrastructure, and it should be possible to read the whole server in one sitting.

LAN AND VPN ONLY, and that is the security model. It binds a plain port on the server
rather than sitting behind the public Caddy, and the server's tunnel to the VPS carries
only 443 - so nothing here is reachable from the internet, by construction rather
than by a rule someone has to maintain. WireGuard clients route to the LAN, so
the phone reaches it from anywhere the tunnel is up.

The cost is deliberate and was chosen: a gym session does NOT sync while he is at
the gym. The app is local-first, so nothing is lost - it syncs when he gets home,
or whenever the VPN is up. That keeps TM-120's surface-reduction plan intact
rather than adding a public hostname to it.

ONE ENDPOINT, AND IT MERGES.

    POST /sync   {"doc": <document>}  ->  {"doc": <merged>, "counts": {...}}

Send everything, get everything back. Last-writer-wins on the whole document
would have been simpler and wrong: backfilled history written here and sets
logged on the phone would clobber each other depending on who spoke last.

So the merge is RECORD LEVEL, keyed by id:

  sets      union by id, preferring the LATER `updatedAt`. Sets were strictly
            append-only once, which made a plain union complete; now a set can
            be corrected after the fact - a mistyped rep count, the wrong feel -
            and an unstamped union would keep whichever copy this server saw
            first, so the correction would never arrive. Sets that were never
            edited carry no stamp and behave exactly as before.
  sessions  union by id, preferring the LATER `updatedAt` - which is what lets
            a soft delete AND a restore both travel. Falls back to "a finished
            day beats the same day still open" for records with no stamp.
  runs      union by id.
  targets,  union by id, preferring the LATER `updatedAt`. Written by the MCP
  plans     (GitHub #17); tombstoned like the catalog.
  gyms      union by id, preferring the LATER `updatedAt`, tombstoned. The
            name for each gym id that records carry (2026-10-11).
  catalog   union by id (the lowercased name), preferring the LATER
            `updatedAt`. These are the exercises he added himself, and they
            carry a tombstone the same way a session does, so removing one
            travels instead of being undone by the next sync.

That makes backfill safe in both directions and makes the endpoint idempotent:
sending the same document twice changes nothing.

RUN IT

    python3 server/tally-sync.py --db /var/lib/tally/tally.json --port 8123

Token, if set, is read from TALLY_TOKEN and required as `Authorization: Bearer`.
On a LAN-only service the network is already the boundary; the token is cheap
insurance against anything else on the LAN writing to his training log.
"""
from __future__ import annotations

import argparse
import fcntl
import json
import os
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

LOCK = threading.Lock()
MAX_BODY = 8 * 1024 * 1024


def load(path: Path) -> dict:
    try:
        return json.loads(path.read_text())
    except (OSError, ValueError):
        return {"sessions": [], "sets": [], "runs": [], "version": 1}


def save(path: Path, doc: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    # Write and rename, so a crash mid-write cannot leave a truncated log.
    temporary = path.with_suffix(".tmp")
    temporary.write_text(json.dumps(doc, indent=2, sort_keys=True))
    temporary.replace(path)


def merge(mine: dict, theirs: dict) -> dict:
    """Union by id. See the module docstring for why this is not last-writer-wins."""

    def moment(value) -> float:
        """A timestamp as a number, and NEVER a raise.

        A Date on the wire is a float, seconds since 2001, because that is what
        Swift's default JSONEncoder writes. Anything else - a missing field, an
        ISO string typed in by hand - sorts to the front rather than taking the
        endpoint down. One hand-written record with an ISO `startTs` did exactly
        that: `'<' not supported between float and str`, and every sync failed
        until it was removed. A merge server holds the only copy of some of this,
        so it must survive a record it does not understand.
        """
        return value if isinstance(value, (int, float)) else float("-inf")

    def union(a: list, b: list, key: str, prefer=None) -> list:
        out: dict = {}
        for item in list(a) + list(b):
            identifier = item.get(key)
            if identifier is None:
                continue
            existing = out.get(identifier)
            if existing is None or (prefer and prefer(item, existing)):
                out[identifier] = item
        return list(out.values())

    def stamped_wins(new: dict, old: dict) -> bool:
        # Plain last-edit-wins, for records that always carry a stamp. Used by
        # the exercise catalog, where a rename, a weight change and a removal
        # are all just edits and the newest is the truth.
        return moment(new.get("updatedAt")) > moment(old.get("updatedAt"))

    def set_wins(new: dict, old: dict) -> bool:
        # A CORRECTED SET BEATS THE ORIGINAL, and nothing else beats anything.
        # Only an edited set carries `updatedAt`, so the common case - two
        # copies of a set that was written once and never touched - takes this
        # path and answers False, which is the union it always was.
        new_at, old_at = new.get("updatedAt"), old.get("updatedAt")
        if new_at and old_at:
            return moment(new_at) > moment(old_at)
        return bool(new_at) and not old_at

    def session_wins(new: dict, old: dict) -> bool:
        # LATER EDIT WINS, when both sides say when they were edited. This is
        # what makes RESTORE propagate: a rule like "a deleted copy wins" is
        # one-way by construction, so undeleting could never travel.
        new_at, old_at = new.get("updatedAt"), old.get("updatedAt")
        if new_at and old_at:
            return moment(new_at) > moment(old_at)
        if new_at and not old_at:
            return True
        if old_at and not new_at:
            return False
        # Neither is stamped: a finished day beats the same day still open.
        return bool(new.get("endTs")) and not old.get("endTs")

    # Session ids that have been used and thrown away, so one is never handed
    # out twice. A UNION AND NEVER A SUBTRACTION: the phone forgets a removed
    # day entirely, so if this shrank, an id would come back around and the next
    # session on that date would inherit the old one's sets by id. That is not
    # hypothetical - it happened to the 2026-09-08 leg day.
    retired = sorted(set(mine.get("retired") or []) | set(theirs.get("retired") or []))

    return {
        "version": max(mine.get("version", 1), theirs.get("version", 1)),
        "retired": retired,
        "sessions": sorted(
            union(mine.get("sessions", []), theirs.get("sessions", []), "id", session_wins),
            key=lambda s: moment(s.get("startTs"))),
        "sets": sorted(
            union(mine.get("sets", []), theirs.get("sets", []), "id", set_wins),
            key=lambda s: moment(s.get("at"))),
        "runs": sorted(
            union(mine.get("runs", []), theirs.get("runs", []), "id"),
            key=lambda r: moment(r.get("date"))),
        "catalog": sorted(
            union(mine.get("catalog", []) or [], theirs.get("catalog", []) or [],
                  "id", stamped_wins),
            key=lambda e: e.get("id") or ""),
        # Written by the MCP (GitHub #17), stamped and tombstoned like the
        # catalog. LEAVING A KEY OUT HERE DELETES IT: the phone adopts what
        # this returns, so a list this function does not name is gone from
        # both sides after one sync.
        "targets": sorted(
            union(mine.get("targets", []) or [], theirs.get("targets", []) or [],
                  "id", stamped_wins),
            key=lambda e: e.get("id") or ""),
        "plans": sorted(
            union(mine.get("plans", []) or [], theirs.get("plans", []) or [],
                  "id", stamped_wins),
            key=lambda e: e.get("id") or ""),
        # THE GYMS (2026-10-11): id -> name. Every record's `gym` is an id; a
        # gym from before ids has its name as its id and may have no entry
        # here at all. Stamped and tombstoned like the catalog, so a rename and
        # a removal both travel.
        "gyms": sorted(
            union(mine.get("gyms", []) or [], theirs.get("gyms", []) or [],
                  "id", stamped_wins),
            key=lambda e: e.get("id") or ""),
    }


class Handler(BaseHTTPRequestHandler):
    db: Path
    token: str

    def _send(self, code: int, payload: dict) -> None:
        body = json.dumps(payload).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _authorised(self) -> bool:
        if not self.token:
            return True
        return self.headers.get("Authorization", "") == f"Bearer {self.token}"

    def do_GET(self) -> None:  # noqa: N802
        if self.path == "/health":
            with LOCK:
                doc = load(self.db)
            self._send(200, {"ok": True, "sets": len(doc.get("sets", [])),
                             "sessions": len(doc.get("sessions", []))})
            return
        self._send(404, {"error": "no_such_path"})

    def do_POST(self) -> None:  # noqa: N802
        if self.path != "/sync":
            self._send(404, {"error": "no_such_path"})
            return
        if not self._authorised():
            self._send(401, {"error": "unauthorised"})
            return

        length = int(self.headers.get("Content-Length") or 0)
        if length > MAX_BODY:
            self._send(413, {"error": "too_large"})
            return
        try:
            incoming = json.loads(self.rfile.read(length) or b"{}").get("doc") or {}
        except ValueError:
            self._send(400, {"error": "bad_json"})
            return

        # THE FILE LOCK AS WELL AS THE THREAD LOCK. The MCP writes this
        # document too, from another process; both take an exclusive flock on
        # `<db>.lock` around read-modify-write, or one silently undoes the other.
        with LOCK, open(self.db.with_suffix(".lock"), "a") as handle:
            fcntl.flock(handle, fcntl.LOCK_EX)
            merged = merge(load(self.db), incoming)
            save(self.db, merged)

        self._send(200, {"doc": merged, "counts": {
            "sessions": len(merged["sessions"]),
            "sets": len(merged["sets"]),
            "runs": len(merged["runs"]),
        }})

    def log_message(self, fmt: str, *args) -> None:
        # journald already stamps the time.
        print("tally-sync: " + fmt % args, flush=True)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--db", default="/var/lib/tally/tally.json")
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=8123)
    args = parser.parse_args()

    Handler.db = Path(args.db)
    Handler.token = os.environ.get("TALLY_TOKEN", "")
    if not Handler.token:
        print("tally-sync: no TALLY_TOKEN, so the LAN is the only boundary",
              flush=True)

    doc = load(Handler.db)
    print(f"tally-sync: {len(doc.get('sets', []))} sets on disk, "
          f"listening on {args.host}:{args.port}", flush=True)
    ThreadingHTTPServer((args.host, args.port), Handler).serve_forever()


if __name__ == "__main__":
    main()
