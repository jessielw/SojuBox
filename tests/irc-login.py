"""Check that the persisted smoke-test account can register over IRC."""

import socket
import sys
import time


deadline = time.monotonic() + 10
with socket.create_connection(("127.0.0.1", int(sys.argv[1])), timeout=5) as sock:
    sock.sendall(b"PASS smoke-test-only\r\nNICK smoke\r\nUSER smoke 0 * :Smoke Test\r\n")
    lines = sock.makefile("rb")
    while time.monotonic() < deadline:
        line = lines.readline()
        if not line:
            break
        if b" 001 " in line:
            sys.exit(0)
        if line.startswith(b"PING "):
            sock.sendall(b"PONG " + line[5:])
raise SystemExit("IRC registration did not complete")
