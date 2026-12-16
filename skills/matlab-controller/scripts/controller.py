"""One JSON request to one explicitly named, already shared MATLAB desktop."""
import argparse
import io
import json
import os
from pathlib import Path
import sys
import threading

ACTIONS = {"status", "workspace", "eval", "editor", "inspect", "set",
           "invoke", "capture", "panel", "disconnect"}


def request(engine, name, data):
    if not isinstance(data, dict) or data.get("action") not in ACTIONS:
        raise ValueError("Unsupported request. Enable control from MATLAB with ada_share.")
    if data["action"] != "status" and not data.get("sessionId"):
        raise ValueError("Use the sessionId returned by status.")
    if name not in engine.find_matlab():
        raise ValueError("Session unavailable. Check --list and the name in MATLAB.")
    client = engine.connect_matlab(name)
    result = None
    try:
        # Keep warnings or callback output out of the JSON stream.
        streams = dict(stdout=io.StringIO(), stderr=io.StringIO())
        source = client.which("ada_matlab", **streams)
        expected = Path(__file__).with_name("ada_matlab.m")
        if not source or not expected.samefile(source):
            raise ValueError("Run ada_share from this controller folder in the intended desktop.")
        raw = client.ada_matlab(json.dumps(data, ensure_ascii=False), **streams)
        result = json.loads(raw)
    finally:
        try:
            client.quit()  # Detach from the shared engine, leaving its desktop alive.
        except Exception as exc:
            if result is not None:
                result["warning"] = f"Detach failed: {exc}. Do not replay this action."
    return result


def timed_out():
    # Native Engine calls (including detach) can block. End this CLI only.
    # The desktop and any submitted calculation belong to the owner.
    os.write(1, b'{"ok":false,"identifier":"Ada:Timeout","error":"Unknown outcome. Check MATLAB before continuing. Do not retry automatically."}\n')
    os._exit(124)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    target = parser.add_mutually_exclusive_group(required=True)
    target.add_argument("--list", action="store_true")
    target.add_argument("--session")
    parser.add_argument("--file", type=Path, help="UTF-8 request file (default stdin)")
    parser.add_argument("--timeout", type=int, default=120, help="client deadline in seconds")
    args = parser.parse_args()
    if args.timeout < 1:
        parser.error("timeout must be positive")
    watchdog = threading.Timer(args.timeout, timed_out)
    watchdog.daemon = True
    watchdog.start()
    try:
        import matlab.engine
        if args.list:
            result = {"ok": True, "sessions": list(matlab.engine.find_matlab())}
        else:
            raw = args.file.read_bytes() if args.file else sys.stdin.buffer.read()
            result = request(matlab.engine, args.session, json.loads(raw.decode("utf-8-sig")))
        watchdog.cancel()
        print(json.dumps(result, ensure_ascii=True, allow_nan=False))
        return 0 if result["ok"] else 1
    except Exception as exc:
        watchdog.cancel()
        print(json.dumps({"ok": False, "error": str(exc), "identifier": type(exc).__name__}))
        return 1


if __name__ == "__main__":
    sys.exit(main())
