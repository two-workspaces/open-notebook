# Railway wrapper: restart Open Notebook's worker after SurrealDB restarts.
# The worker (surreal-commands) waits for new jobs on one LIVE query over one websocket. When
# SurrealDB restarts (a redeploy, an upgrade, a crash) that socket closes, the client library
# swallows the close and the worker waits forever: new sources stay "new" and are never
# processed, with nothing in the logs. The API is unaffected (it opens a connection per query).
# This keeps its own websocket open to SurrealDB; when it drops and SurrealDB answers again,
# it stops the worker, supervisord starts it again, and the worker first picks up every job
# that is still waiting. Runs under supervisord with the app's venv (for `websockets`).
import asyncio
import os
import signal
import sys

import websockets

URL = os.environ.get("SURREAL_URL", "")


def log(msg):
    print(f"[railway] dbwatch: {msg}", flush=True)


def restart_worker():
    n = 0
    for pid in os.listdir("/proc"):
        if not pid.isdigit():
            continue
        try:
            with open(f"/proc/{pid}/cmdline", "rb") as f:
                argv = f.read().split(b"\0")
        except OSError:
            continue
        if any(a.endswith(b"/surreal-commands-worker") for a in argv[:2]):
            os.kill(int(pid), signal.SIGTERM)
            n += 1
    log(f"SurrealDB is back; restarted the worker ({n} process) so it listens for new jobs again")


async def main():
    lost = False
    while True:
        try:
            async with websockets.connect(URL, subprotocols=["cbor"], open_timeout=10,
                                          ping_interval=20, ping_timeout=20) as ws:
                if lost:
                    await asyncio.sleep(2)
                    restart_worker()
                    lost = False
                await ws.wait_closed()
            log("lost the connection to SurrealDB")
            lost = True
        except Exception as e:  # not reachable (yet): try again
            if not lost:
                log(f"SurrealDB not reachable ({type(e).__name__}); watching for it to come back")
                lost = True
        await asyncio.sleep(5)


signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
asyncio.run(main())
