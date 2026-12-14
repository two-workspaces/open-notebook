# Railway wrapper: can Open Notebook sign in to SurrealDB with its variables?
# Runs with the app's own venv (/app/.venv/bin/python), so it uses the same SurrealDB client
# (surrealdb 1.x over a websocket) as the API and the worker.
# Exit codes: 0 ok, 10 SurrealDB refused the user/password, 12 not reachable (yet),
#             13 SURREAL_URL is not a ws:// or wss:// address, 11 anything else.
# The last line printed is "detail=<one-line reason>"; secrets are never printed.
import asyncio
import os
import sys
from urllib.parse import urlparse


def out(rc, detail):
    print("detail=" + " ".join(str(detail).split())[:400])
    sys.exit(rc)


url = os.environ.get("SURREAL_URL", "").strip()
try:
    u = urlparse(url)
    host = u.hostname
    u.port  # raises on a bad port
except ValueError as e:
    out(13, f"{e}")
if u.scheme not in ("ws", "wss") or not host:
    out(13, "it must look like ws://host:8000/rpc")

user = os.environ.get("SURREAL_USER", "")
password = os.environ.get("SURREAL_PASSWORD") or os.environ.get("SURREAL_PASS") or ""
ns = os.environ.get("SURREAL_NAMESPACE") or "open_notebook"
dbname = os.environ.get("SURREAL_DATABASE") or "open_notebook"


async def main():
    from surrealdb import AsyncSurreal

    db = AsyncSurreal(url)
    try:
        await asyncio.wait_for(db.signin({"username": user, "password": password}), 15)
        await asyncio.wait_for(db.use(ns, dbname), 15)
        await asyncio.wait_for(db.query("RETURN 1;"), 15)
    finally:
        try:
            await asyncio.wait_for(db.close(), 5)
        except Exception:
            pass


try:
    asyncio.run(main())
except (OSError, asyncio.TimeoutError, TimeoutError) as e:
    out(12, f"{type(e).__name__}: {e}")
except Exception as e:
    msg = str(e)
    name = type(e).__name__
    if "authentication" in msg.lower():
        out(10, msg)
    if name in ("InvalidStatus", "InvalidHandshake", "InvalidMessage", "ConnectionClosedError",
                "ConnectionClosed", "InvalidURI", "CancelledError"):
        out(12, f"{name}: {msg}")
    out(11, f"{name}: {msg}")
out(0, "ok")
