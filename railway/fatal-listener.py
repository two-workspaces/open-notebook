# Railway wrapper: supervisord event listener. Upstream's supervisord gives up on a program
# that dies within `startsecs` three times in a row (FATAL) and keeps running without it:
# the page would load but every API call would fail. Here a FATAL api, worker or frontend
# stops supervisord instead, so the start script can show a notice and start it all again.
import os
import signal
import sys


def write(s):
    sys.stdout.write(s)
    sys.stdout.flush()


while True:
    write("READY\n")
    header = dict(x.split(":", 1) for x in sys.stdin.readline().split())
    payload = sys.stdin.read(int(header.get("len", 0)))
    first = payload.split("\n", 1)[0]
    body = dict(x.split(":", 1) for x in first.split() if ":" in x)
    name = body.get("processname", "?")
    with open("/tmp/railway-fatal", "w") as f:
        f.write(name + "\n")
    sys.stderr.write(f"[railway] {name} could not start (FATAL); stopping supervisord\n")
    sys.stderr.flush()
    write("RESULT 2\nOK")
    os.kill(os.getppid(), signal.SIGTERM)
