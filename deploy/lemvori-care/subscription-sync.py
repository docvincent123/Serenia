#!/usr/bin/env python3
"""Synchronize technical subscription metadata without reading clinical tables."""

import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener

LABEL = r"[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?"
ORIGIN = re.compile(rf"https://{LABEL}(?:\.{LABEL})*(?::([1-9][0-9]{{0,4}}))?")
HEX_ID = re.compile("[0-9a-f]{64}")
MODULES = {"reports", "messages"}


def valid_origin(origin):
    match = ORIGIN.fullmatch(origin) if len(origin) <= 270 else None
    return bool(match and (not match[1] or int(match[1]) <= 65535))


def configured_origin():
    origin = os.environ.get("LEMVORI_SUBSCRIPTION_HUB_URL", "")
    if not origin:
        try:
            with Path("/etc/lemvori-care/subscription-origin").open() as config:
                origin = config.readline(272).removesuffix("\n")
        except FileNotFoundError:
            return ""
    return origin if valid_origin(origin) else ""


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def database(sql):
    result = subprocess.run(["psql", "-X", "-w", "-qAt", "-v", "ON_ERROR_STOP=1",
                             "--dbname", os.environ["LEMVORI_DATABASE_URL"]],
                            input=sql, text=True, capture_output=True, timeout=8)
    if result.returncode:
        raise RuntimeError("PostgreSQL synchronization failed")
    return result.stdout.strip()


def quote(value):
    if type(value) is bool:
        return "TRUE" if value else "FALSE"
    if type(value) is int:
        return str(value)
    return "convert_from(decode('" + value.encode().hex() + "','hex'),'UTF8')"


def update(binding, **fields):
    values = ", ".join(f"{key}={quote(value)}" for key, value in fields.items())
    database(f"UPDATE online_subscription SET {values} WHERE id=1 "
             f"AND token={quote(binding['token'])} AND origin={quote(binding['origin'])};")


def request(binding, operation):
    body = json.dumps({"server_id": binding["server_id"]}).encode()
    outgoing = Request(binding["origin"] + "/api/subscription/" + operation, data=body, headers={
        "Authorization": "Bearer " + binding["token"], "Content-Type": "application/json",
    })
    try:
        with build_opener(ProxyHandler({}), NoRedirect()).open(outgoing, timeout=7) as response:
            raw = response.read(4097)
    except HTTPError as error:
        if operation == "check" and error.code == 401:
            return None
        raise
    if len(raw) > 4096:
        raise ValueError("Invalid response length")
    return json.loads(raw)


def valid_grant(grant, binding):
    return (isinstance(grant, dict) and
            set(grant) == {"server_id", "state", "plan", "expires_at", "seat_limit", "modules"} and
            grant["server_id"] == binding["server_id"] and
            grant["state"] in ("active", "expired", "pending", "paused") and
            isinstance(grant["plan"], str) and len(grant["plan"]) <= 80 and
            type(grant["expires_at"]) is int and 0 <= grant["expires_at"] <= 4102444800 and
            type(grant["seat_limit"]) is int and 0 <= grant["seat_limit"] <= 10000 and
            (grant["state"] != "active" or (grant["expires_at"] > 0 and grant["seat_limit"] > 0)) and
            isinstance(grant["modules"], list) and len(grant["modules"]) <= len(MODULES) and
            all(isinstance(module, str) and module in MODULES for module in grant["modules"]))


def sync(origin):
    if not origin:
        return
    result = database("SELECT row_to_json(binding) FROM ("
                      "SELECT s.origin,s.token,s.phase,s.pair_code,s.pair_expires,s.last_attempt,i.server_id "
                      "FROM online_subscription s CROSS JOIN installation_identity i WHERE s.id=1 AND i.id=1"
                      ") binding;")
    if not result:
        return
    binding = json.loads(result)
    if (binding["origin"] != origin or binding["phase"] == "revoked" or
        not HEX_ID.fullmatch(binding["token"]) or not HEX_ID.fullmatch(binding["server_id"])):
        return
    now = int(time.time())
    pairing = binding["phase"] == "pairing"
    if now - (15 if pairing else 300) < binding["last_attempt"] <= now:
        return
    update(binding, last_attempt=now)
    try:
        grant = request(binding, "check")
        if grant is not None:
            if not valid_grant(grant, binding):
                raise ValueError("Invalid subscription response")
            fields = dict(phase="paired", pair_code="", pair_expires=0, checked_at=int(time.time()),
                          grant_json=json.dumps(grant, ensure_ascii=False), last_error="")
            if grant["state"] == "active":
                fields["confirmed"] = True
            update(binding, **fields)
        elif not pairing:
            update(binding, phase="revoked", last_error="")
        elif not binding["pair_code"]:
            pending = request(binding, "pair")
            if (not isinstance(pending, dict) or not isinstance(pending.get("code"), str) or
                not re.fullmatch(r"[0-9]{8}", pending["code"]) or
                type(pending.get("expires_at")) is not int or not now < pending["expires_at"] <= now + 660):
                raise ValueError("Invalid pairing response")
            update(binding, pair_code=pending["code"], pair_expires=pending["expires_at"], last_error="")
        else:
            update(binding, last_error="")
    except (URLError, OSError, ValueError):
        update(binding, last_error="hub_unreachable")


def main():
    try:
        if len(sys.argv) == 3 and sys.argv[1] == "--validate-origin":
            return 0 if valid_origin(sys.argv[2]) else 2
        sync(configured_origin())
        return 0
    except (KeyError, OSError, RuntimeError, subprocess.TimeoutExpired, ValueError):
        print("Lemvori Care subscription synchronization could not access its local configuration.", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
