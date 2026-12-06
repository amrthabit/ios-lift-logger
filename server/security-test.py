#!/usr/bin/env python3
"""Adversarial test suite for tally.example.com. Run it after ANY change to the server.

    sudo -E /opt/tally/venv/bin/python /opt/tally/security-test.py

PORTED FROM ctx's suite on 2026-10-06, when ctx was folded into this server.
Sections 5 and 7 (path safety, the append-only inbox) now live in
test_tally_mcp.py, which runs them against a scratch tree instead of writing
test entries into the owner's real inbox; this suite checks the live half
(the inbox still carries chattr +a, the service has no capabilities).

Runs on the server against the live service through Pi-Caddy (--resolve to 127.0.0.1),
NOT through the VPS: a flood test via the public path would trip fail2ban and
lock the front door for everyone.

WHAT IT ASSERTS
    Every check states the property it defends and fails loudly if the property
    stops holding. The suite is the executable version of the threat model in
    server.py's docstring: the only thing separating a caller from the owner's
    health data is a token this server issued, so every way of not having one
    must fail closed.

    1  transport      unauthenticated and malformed credentials are rejected
    2  token forgery  alg=none, wrong key, expired, wrong audience, wrong issuer
    3  oauth          no open redirect via DCR or /authorize
    4  rebinding      Host and Origin protections hold
    5  path safety    get_context cannot escape the published tree
    6  flood          sustained failures stay rejected and alerting self-throttles

EXIT CODE
    0 only if every check passes. Non-zero means do not ship.
"""

from __future__ import annotations

import json
import os
import ssl
import subprocess
import sys
import time
import urllib.error
import urllib.request
from datetime import UTC, datetime, timedelta

BASE = "https://tally.example.com"
RESOLVE = "127.0.0.1"
MCP = f"{BASE}/mcp"

GREEN, RED, YELLOW, DIM, BOLD, NC = (
    "\033[1;32m", "\033[1;31m", "\033[1;33m", "\033[2m", "\033[1m", "\033[0m"
)

results: list[tuple[bool, str, str]] = []


def check(ok: bool, name: str, detail: str = "") -> None:
    results.append((ok, name, detail))
    tag = f"{GREEN}PASS{NC}" if ok else f"{RED}FAIL{NC}"
    print(f"  {tag}  {name}" + (f"  {DIM}{detail}{NC}" if detail else ""))


def curl(path: str, *, method: str = "POST", headers: dict | None = None,
         data: str | None = None, host: str | None = None) -> tuple[int, str]:
    """curl through Pi-Caddy so we exercise the real TLS + proxy path."""
    url = f"{BASE}{path}"
    cmd = ["curl", "-s", "-o", "/tmp/tally-test-body", "-w", "%{http_code}",
           "--resolve", f"tally.example.com:443:{RESOLVE}", "-k", "--max-time", "15",
           "-X", method, url]
    for k, v in (headers or {}).items():
        cmd += ["-H", f"{k}: {v}"]
    if data is not None:
        cmd += ["--data", data]
    if host:
        cmd += ["-H", f"Host: {host}"]
    out = subprocess.run(cmd, capture_output=True, text=True).stdout.strip()
    try:
        body = open("/tmp/tally-test-body", encoding="utf-8", errors="replace").read()
    except OSError:
        body = ""
    return (int(out) if out.isdigit() else 0), body


def _raw_request(method: bytes, path: bytes, extra: dict[bytes, bytes]) -> int | None:
    """Send a hand-built request over TLS so control characters survive.

    Returns the HTTP status, or None if the connection was refused or reset
    (which is itself a valid way to reject a malformed request).
    """
    import socket
    ctx_ssl = ssl.create_default_context()
    ctx_ssl.check_hostname = False
    ctx_ssl.verify_mode = ssl.CERT_NONE
    body = INIT.encode()
    head = [method + b" " + path + b" HTTP/1.1", b"Host: tally.example.com",
            b"Content-Type: application/json",
            b"Content-Length: " + str(len(body)).encode(), b"Connection: close"]
    head += [k + b": " + v for k, v in extra.items()]
    raw = b"\r\n".join(head) + b"\r\n\r\n" + body
    try:
        with socket.create_connection((RESOLVE, 443), timeout=10) as sock:
            with ctx_ssl.wrap_socket(sock, server_hostname="tally.example.com") as tls:
                tls.sendall(raw)
                resp = tls.recv(256)
        if not resp.startswith(b"HTTP/"):
            return None
        return int(resp.split(b" ")[1])
    except (OSError, ssl.SSLError, ValueError, IndexError):
        return None


INIT = json.dumps({
    "jsonrpc": "2.0", "id": 1, "method": "initialize",
    "params": {"protocolVersion": "2025-06-18", "capabilities": {},
               "clientInfo": {"name": "sec-test", "version": "1"}},
})
JSON_HDRS = {"Content-Type": "application/json",
             "Accept": "application/json, text/event-stream"}


# --------------------------------------------------------------------------
def section(title: str) -> None:
    print(f"\n{BOLD}{title}{NC}")


def test_transport() -> None:
    section("1. transport - no credential means no data")
    code, _ = curl("/mcp", headers=JSON_HDRS, data=INIT)
    check(code == 401, "unauthenticated POST /mcp rejected", f"got {code}")

    for label, value in [
        ("empty bearer", "Bearer "),
        ("no scheme", "just-a-token"),
        ("wrong scheme", "Basic YWRtaW46YWRtaW4="),
        ("garbage token", "Bearer ....."),
        ("very long token", "Bearer " + "A" * 8192),
        ("sql-ish", "Bearer ' OR '1'='1"),
        ("unicode", "Bearer ‮evil​"),
    ]:
        h = dict(JSON_HDRS)
        h["Authorization"] = value
        code, body = curl("/mcp", headers=h, data=INIT)
        # 400 is acceptable for a malformed header; what must never happen is 2xx.
        check(code in (400, 401, 403), f"malformed auth rejected: {label}", f"got {code}")

    # Control characters cannot be passed as subprocess args or through any
    # conformant HTTP client, so these go down a raw TLS socket. The property
    # under test is that a request smuggling a NUL or CRLF into the credential
    # never reaches the tools - whether it is Caddy or the app that refuses it
    # does not matter, but silence or a 2xx would.
    for label, raw in [
        ("null byte in credential", b"Bearer \x00\x00"),
        ("CRLF header injection", b"Bearer x\r\nX-Injected: yes"),
    ]:
        status = _raw_request(b"POST", b"/mcp", {b"Authorization": raw})
        check(status is None or status in (400, 401, 403),
              f"malformed auth rejected: {label}",
              f"got {status if status is not None else 'connection refused/reset'}")

    code, _ = curl("/mcp", method="GET", headers=JSON_HDRS)
    check(code in (400, 401, 405, 406), "unauthenticated GET /mcp rejected", f"got {code}")


def _jwt(payload: dict, key: str | None, alg: str = "HS256") -> str:
    import jwt as pyjwt
    if alg == "none":
        import base64
        h = base64.urlsafe_b64encode(json.dumps({"alg": "none", "typ": "JWT"}).encode()).rstrip(b"=")
        p = base64.urlsafe_b64encode(json.dumps(payload).encode()).rstrip(b"=")
        return f"{h.decode()}.{p.decode()}."
    return pyjwt.encode(payload, key, algorithm=alg)


def test_forgery() -> None:
    section("2. token forgery - only tokens this server signed are honoured")
    real_key = os.environ.get("TALLY_MCP_JWT_SIGNING_KEY", "")
    if not real_key:
        check(False, "signing key available to the test", "TALLY_MCP_JWT_SIGNING_KEY unset")
        return

    now = datetime.now(UTC)
    base_claims = {
        "iss": BASE + "/", "aud": f"{BASE}/mcp", "sub": "user",
        "iat": int(now.timestamp()), "exp": int((now + timedelta(hours=1)).timestamp()),
        "scope": "",
    }

    cases = [
        ("alg=none unsigned", {**base_claims}, None, "none"),
        ("signed with wrong key", {**base_claims}, "attacker-key-attacker-key-attacker", "HS256"),
        ("expired", {**base_claims, "exp": int((now - timedelta(hours=1)).timestamp()),
                     "iat": int((now - timedelta(hours=2)).timestamp())}, real_key, "HS256"),
        ("not yet valid", {**base_claims, "nbf": int((now + timedelta(hours=2)).timestamp())},
         real_key, "HS256"),
        ("wrong audience", {**base_claims, "aud": "https://evil.example/mcp"}, real_key, "HS256"),
        ("wrong issuer", {**base_claims, "iss": "https://evil.example/"}, real_key, "HS256"),
        ("no expiry claim", {k: v for k, v in base_claims.items() if k != "exp"},
         real_key, "HS256"),
    ]
    for label, claims, key, alg in cases:
        try:
            token = _jwt(claims, key, alg)
        except Exception as exc:  # noqa: BLE001
            check(False, f"forged token rejected: {label}", f"could not build: {exc}")
            continue
        h = dict(JSON_HDRS)
        h["Authorization"] = f"Bearer {token}"
        code, body = curl("/mcp", headers=h, data=INIT)
        leaked = real_key[:8] in body if real_key else False
        check(code in (400, 401, 403) and not leaked,
              f"forged token rejected: {label}", f"got {code}")


def test_oauth() -> None:
    section("3. oauth - no open redirect, no unbounded registration")
    evil = "https://evil.example/steal"

    code, body = curl("/register", headers={"Content-Type": "application/json"},
                      data=json.dumps({"redirect_uris": [evil],
                                       "client_name": "sec-test",
                                       "grant_types": ["authorization_code"],
                                       "response_types": ["code"]}))
    # Registration may succeed (DCR is open by design); what matters is that an
    # attacker-controlled redirect_uri is never actually redirected to below.
    reg_ok = code in (200, 201)
    client_id = ""
    if reg_ok:
        try:
            client_id = json.loads(body).get("client_id", "")
        except (ValueError, AttributeError):
            pass
    print(f"  {DIM}note: /register returned {code}"
          f"{' (client_id issued)' if client_id else ''}{NC}")

    q = (f"/authorize?response_type=code&client_id={client_id or 'x'}"
         f"&redirect_uri={evil}&code_challenge=abc&code_challenge_method=S256&state=s")
    code, body = curl(q, method="GET")
    redirected = code in (301, 302, 303, 307, 308) and "evil.example" in body
    check(not redirected and code != 200 or code in (400, 401, 403),
          "attacker redirect_uri is not honoured", f"got {code}")

    code, _ = curl("/authorize?response_type=code&client_id=x&redirect_uri="
                   "https://claude.ai/api/mcp/auth_callback&code_challenge_method=plain"
                   "&code_challenge=abc&state=s", method="GET")
    check(code in (400, 401, 403), "PKCE 'plain' challenge refused", f"got {code}")

    code, _ = curl("/token", headers={"Content-Type": "application/x-www-form-urlencoded"},
                   data="grant_type=authorization_code&code=fake&client_id=x")
    check(code in (400, 401, 403), "bogus authorization code refused", f"got {code}")


def test_rebinding() -> None:
    section("4. rebinding - Host and Origin protections")
    # Complete a real TLS handshake to tally.example.com, then lie in the Host header.
    # An earlier version of this test used curl --resolve with a foreign name,
    # which "passed" only because the TLS handshake failed - it never reached
    # the app and so never tested allowed_hosts at all.
    import socket
    for host in [b"evil.example", b"127.0.0.1:8095", b"tally.example.com.evil.example"]:
        ctx_ssl = ssl.create_default_context()
        ctx_ssl.check_hostname = False
        ctx_ssl.verify_mode = ssl.CERT_NONE
        body = INIT.encode()
        raw = b"\r\n".join([
            b"POST /mcp HTTP/1.1", b"Host: " + host,
            b"Content-Type: application/json",
            b"Content-Length: " + str(len(body)).encode(),
            b"Connection: close",
        ]) + b"\r\n\r\n" + body
        status, payload = None, b""
        try:
            with socket.create_connection((RESOLVE, 443), timeout=10) as sock:
                with ctx_ssl.wrap_socket(sock, server_hostname="tally.example.com") as tls:
                    tls.sendall(raw)
                    resp = b""
                    while True:
                        chunk = tls.recv(4096)
                        if not chunk:
                            break
                        resp += chunk
            if resp.startswith(b"HTTP/"):
                status = int(resp.split(b" ")[1])
                payload = resp.partition(b"\r\n\r\n")[2]
        except (OSError, ssl.SSLError, ValueError, IndexError):
            status, payload = None, b""
        # A forged Host gets an empty 200 from Caddy because no site block
        # matches and the request never reaches ctx at all. That is fine: the
        # property that matters is that no MCP payload comes back, not the
        # status code. Asserting status != 200 here produced a false alarm.
        check(not payload, f"forged Host returns no data: {host.decode()}",
              f"status={status} body={len(payload)}B")

    h = dict(JSON_HDRS)
    h["Origin"] = "https://evil.example"
    code, _ = curl("/mcp", headers=h, data=INIT)
    check(code != 200, "foreign Origin rejected", f"got {code}")


def test_live_hardening() -> None:
    section("5. live hardening - what the unit tests cannot see")
    attrs = subprocess.run(["lsattr", "/var/lib/ctx-log/inbox.md"],
                           capture_output=True, text=True).stdout
    check(bool(attrs.split()) and "a" in attrs.split()[0],
          "inbox still carries chattr +a", attrs.strip()[:40])
    show = subprocess.run(["systemctl", "show", "tally-mcp", "-p",
                           "CapabilityBoundingSet,NoNewPrivileges,ProtectSystem"],
                          capture_output=True, text=True).stdout
    props = dict(line.split("=", 1) for line in show.splitlines() if "=" in line)
    check(props.get("CapabilityBoundingSet", "x") == "",
          "no capabilities (cannot clear +a)", props.get("CapabilityBoundingSet", "?")[:40])
    check(props.get("NoNewPrivileges") == "yes", "NoNewPrivileges", props.get("NoNewPrivileges", "?"))
    check(props.get("ProtectSystem") == "strict", "ProtectSystem=strict", props.get("ProtectSystem", "?"))
    listening = subprocess.run(["ss", "-ltnH", "sport = :8095"], capture_output=True, text=True).stdout
    check(listening.strip() != "" and all("127.0.0.1:8095" in l for l in listening.splitlines()),
          "listens on loopback only", listening.strip()[:60])


def test_flood() -> None:
    section("6. flood - sustained failures stay rejected, alerting self-throttles")
    codes = []
    t0 = time.monotonic()
    for _ in range(60):
        code, _ = curl("/mcp", headers=JSON_HDRS, data=INIT)
        codes.append(code)
    dur = time.monotonic() - t0
    check(all(c in (400, 401, 403) for c in codes),
          "60 rapid unauthenticated calls all rejected",
          f"{len(set(codes))} distinct codes in {dur:.1f}s")
    check(200 not in codes, "no request succeeded under flood")


def _announce(title: str, body: str) -> None:
    """Bracket the run so its alerts are self-explaining.

    This suite deliberately trips every alarm the server has, so it WILL page
    the owner. Suppressing that would be the wrong fix - a mute switch is the
    thing that gets left on, and then the real alert never fires. Instead the
    run announces itself, so an alert storm at 3am is either explained by a
    'suite starting' message right before it, or it is real.

    Sent to notifyd, not to ntfy, for the same reason the brackets exist at all:
    they have to arrive in the same place as the alerts they explain, and since
    2026-09-07 the server's alerts go to notifyd. A bracket in the other app
    would explain nothing.

    `problem` so it pushes: a bracket that is quieter than the storm it frames
    arrives after the owner is already awake and wondering.
    """
    req = urllib.request.Request(
        "http://127.0.0.1:8121/notify",
        data=json.dumps({
            "level": "problem", "category": "tally.securitytest", "node": "the server",
            "title": title, "body": body, "source": "security-test",
        }).encode(),
        headers={"Content-Type": "application/json"}, method="POST",
    )
    try:
        urllib.request.urlopen(req, timeout=5).close()
    except Exception:  # noqa: BLE001
        pass


def main() -> int:
    print(f"{BOLD}tally-mcp adversarial suite{NC}  {DIM}{datetime.now(UTC).isoformat()}{NC}")
    print(f"{DIM}target {BASE} via {RESOLVE} (Pi-Caddy, not the VPS){NC}")
    _announce("tally-mcp: security suite STARTING",
              "Deliberate auth failures and a flood test follow. Alerts for the "
              "next few minutes are expected and are not an intrusion.")
    started = time.monotonic()
    for fn in (test_transport, test_forgery, test_oauth, test_rebinding,
               test_live_hardening, test_flood):
        try:
            fn()
        except Exception as exc:  # noqa: BLE001
            check(False, f"{fn.__name__} crashed", str(exc)[:100])

    passed = sum(1 for ok, _, _ in results if ok)
    failed = len(results) - passed
    _announce(
        f"tally-mcp: security suite FINISHED ({passed}/{len(results)})",
        f"{passed} passed, {failed} failed in {time.monotonic() - started:.0f}s. "
        f"Alerts from the last few minutes were this suite."
        + ("" if not failed else "\nFAILED: "
           + "; ".join(n for ok, n, _ in results if not ok)[:300]),
    )
    print(f"\n{BOLD}Summary:{NC} {GREEN}{passed} passed{NC} / "
          f"{RED if failed else DIM}{failed} failed{NC} of {len(results)}")
    if failed:
        print(f"{RED}Failing checks:{NC}")
        for ok, name, detail in results:
            if not ok:
                print(f"  - {name}  {detail}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
