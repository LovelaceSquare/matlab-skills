"""One JSON request to one explicitly named, shared MATLAB desktop (or launch a dedicated one)."""
import argparse
import glob
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading
import time

ACTIONS = {"status", "workspace", "eval", "editor", "inspect", "set",
           "invoke", "capture", "panel", "speed", "disconnect"}
SPEED_RANGE = (0.25, 3.0)
# Some new Engine connections never deliver their first call, and the process cannot
# reconnect. That call only reads, so a clean process can safely try again.
# A live one answers in about 10 ms. Waits grow in case MATLAB is busy, up to the deadline.
HANDSHAKE_SECONDS = 0.6
HANDSHAKE_GROWTH = 1.5
TRY_VARIABLE = "MATLAB_CONTROLLER_TRY"
reached = False  # True once MATLAB has answered this process.


class DeadConnection(Exception):
    pass


def sanitize_agent(name: str | None) -> str:
    raw = (name or os.environ.get("MATLAB_CONTROLLER_AGENT") or "Agent").strip()
    return raw[:24] if raw else "Agent"


def overlay_state_path(session_name: str) -> Path:
    safe = "".join(c if c.isalnum() or c in "-_" else "_" for c in session_name)
    return Path(tempfile.gettempdir()) / f"agent-matlab-overlay-{safe}.json"


def overlay_lock_path(session_name: str) -> Path:
    safe = "".join(c if c.isalnum() or c in "-_" else "_" for c in session_name)
    return Path(tempfile.gettempdir()) / f"agent-matlab-overlay-{safe}.pid"


def _pid_alive(pid: int) -> bool:
    if pid <= 0 or sys.platform != "win32":
        return False
    try:
        import ctypes
        kernel32 = ctypes.windll.kernel32
        handle = kernel32.OpenProcess(0x1000, False, pid)
        if not handle:
            return False
        code = ctypes.c_ulong()
        ok = kernel32.GetExitCodeProcess(handle, ctypes.byref(code))
        kernel32.CloseHandle(handle)
        return bool(ok and code.value == 259)
    except Exception:
        return False


def _spawn_detached_windows(cmdline: str) -> int:
    """Spawn a Windows process outside the caller's Job Object so it survives CLI exit."""
    escaped = cmdline.replace("'", "''")
    ps = (
        "$r = Invoke-CimMethod -ClassName Win32_Process -MethodName Create "
        f"-Arguments @{{ CommandLine = '{escaped}' }}; "
        "if ($r.ReturnValue -eq 0) { Write-Output $r.ProcessId } else { exit 1 }"
    )
    try:
        proc = subprocess.run(
            ["powershell", "-NoProfile", "-NonInteractive", "-Command", ps],
            capture_output=True,
            text=True,
            timeout=15,
            creationflags=0x08000000,
        )
        if proc.returncode == 0 and proc.stdout.strip().isdigit():
            return int(proc.stdout.strip())
    except Exception:
        pass
    flags = 0x01000000 | 0x08000000 | 0x00000008  # CREATE_BREAKAWAY_FROM_JOB | CREATE_NO_WINDOW | DETACHED_PROCESS
    proc = subprocess.Popen(
        cmdline,
        creationflags=flags,
        close_fds=True,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    return proc.pid


def write_state(path: Path, payload: dict):
    """Replace in one step: the overlay must never read half a file."""
    draft = path.with_suffix(".tmp")
    draft.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
    for _ in range(20):
        try:
            os.replace(draft, path)
            return
        except PermissionError:  # The overlay is reading it right now.
            time.sleep(0.005)
    path.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")


def wait_overlay(session_name: str, seconds: float = 6.0) -> bool:
    ready = overlay_state_path(session_name).with_suffix(".ready")
    deadline = time.time() + seconds
    while time.time() < deadline:
        if ready.exists():
            return True
        time.sleep(0.02)
    return False


def update_overlay(session_name: str, payload: dict, enabled: bool):
    if not enabled or sys.platform != "win32":
        return
    try:
        state_path = overlay_state_path(session_name)
        if os.environ.get("MATLAB_CONTROLLER_TRACE"):
            payload = {**payload, "trace": True}
        write_state(state_path, payload)
        if payload.get("mode") == "off":
            return
        lock_path = overlay_lock_path(session_name)
        pid = 0
        if lock_path.exists():
            try:
                pid = int(lock_path.read_text(encoding="ascii").strip())
            except Exception:
                pid = 0
        if _pid_alive(pid):
            return
        overlay_script = Path(__file__).with_name("overlay.py")
        if not overlay_script.exists():
            return
        state_path.with_suffix(".ready").unlink(missing_ok=True)
        pythonw = Path(sys.executable).with_name("pythonw.exe")
        exe = str(pythonw if pythonw.exists() else sys.executable)
        new_pid = _spawn_detached_windows(f'"{exe}" "{overlay_script}" "{state_path}"')
        lock_path.write_text(str(new_pid), encoding="ascii")
    except Exception:
        pass


def find_matlab_executable() -> str:
    found = shutil.which("matlab")
    if found:
        return found
    if sys.platform == "win32":
        candidates = sorted(glob.glob(r"C:\Program Files\MATLAB\*\bin\matlab.exe"), reverse=True)
        if candidates:
            return candidates[0]
    raise FileNotFoundError("MATLAB executable not found on PATH or standard install folder.")


def launch_own_session(engine, name: str | None, agent: str, lang: str, timeout: int):
    prefix = "".join(c for c in agent if c.isalnum()) or "Agent"
    session_name = name or f"{prefix}MATLAB_{os.getpid()}"
    if session_name in engine.find_matlab():
        return {"ok": True, "session": session_name, "agent": agent, "launched": False}
    exe = find_matlab_executable()
    scripts_dir = str(Path(__file__).resolve().parent).replace("'", "''")
    safe_name = session_name.replace("'", "''")
    safe_agent = agent.replace("'", "''")
    safe_lang = "es" if lang == "es" else "en"
    matlab_cmd = (
        f"addpath('{scripts_dir}'); "
        f"matlab.engine.shareEngine('{safe_name}'); "
        f"agent_share('{safe_agent}', true, '{safe_lang}')"
    )
    if sys.platform == "win32":
        _spawn_detached_windows(f'"{exe}" -nosplash -r "{matlab_cmd}"')
    else:
        subprocess.Popen([exe, "-nosplash", "-r", matlab_cmd], start_new_session=True, close_fds=True)
    deadline = time.time() + max(10, timeout - 5)
    while time.time() < deadline:
        if session_name in engine.find_matlab():
            return {"ok": True, "session": session_name, "agent": agent, "launched": True}
        time.sleep(1.0)
    raise TimeoutError(f"MATLAB did not share session '{session_name}' before timeout.")


def _pre_visual(action: str, data: dict, agent: str) -> dict | None:
    if action == "editor":
        path = data.get("path", "")
        fname = Path(path).name if path else "Editor"
        if "text" in data:
            return {
                "mode": "writing",
                "agent": agent,
                "windowTitle": "MATLAB",
                "label": f"{agent} · writing {fname}" if len(fname) <= 18 else f"{agent} · writing",
                "where": f"Editor · writing {fname}",
                "expiresAt": time.time() + 15.0,
            }
        return {
            "mode": "busy",
            "agent": agent,
            "windowTitle": "MATLAB",
            "label": f"{agent} · {fname}",
            "where": f"Editor · reading {fname}",
            "expiresAt": time.time() + 8.0,
        }
    if action == "eval":
        snippet = " ".join(str(data.get("code", "")).split())[:46]
        return {
            "mode": "busy",
            "agent": agent,
            "windowTitle": "MATLAB",
            "label": f"{agent} · running",
            "where": f"Command · {snippet}" if snippet else "Command Window",
            "expiresAt": time.time() + 20.0,
        }
    return None


def plan_motion(motion: dict, speed: float) -> dict:
    """Clock times for travel, press and drag. MATLAB and the overlay both follow them."""
    slow = 1.0 / speed
    start = time.time() + 0.06
    arrive = start + 0.6 * slow
    press = arrive + 0.15 * slow
    drag = press + 0.15 * slow
    length = 0.0
    if motion["kind"] == "drag":
        length = (0.7 + 0.9 * motion["fraction"]) * slow
    elif motion["kind"] == "type":
        length = (0.3 + 1.5 * motion["fraction"]) * slow
    return {
        "id": time.time_ns(), "from": motion["from"], "to": motion["to"], "kind": motion["kind"],
        "travelStart": start, "travelEnd": arrive, "pressAt": press,
        "dragStart": drag, "dragEnd": drag + length,
        "releaseAt": drag + length + 0.1 * slow,
    }


def show_pointer(client, name, data, agent, speed, streams):
    """Take the pointer to the control before it changes. Returns what to keep on screen."""
    ask = {k: data[k] for k in ("sessionId", "id", "property", "value", "callback", "point", "eventName") if k in data}
    if isinstance(data.get("data"), dict) and "action" in data["data"]:
        ask["data"] = {"action": data["data"]["action"]}
    found = json.loads(client.agent_matlab(json.dumps({**ask, "action": "locate"}, ensure_ascii=False), **streams))
    if not found.get("ok") or "motion" not in found:
        return None  # Hidden window, stale id or paused: the action itself reports it.
    vis = found["visual"]
    state = {
        "mode": "busy", "agent": vis.get("agent") or agent, "windowTitle": vis["windowTitle"],
        "label": vis["label"], "where": vis["where"], "figureSize": vis["figureSize"],
        "pid": found["pid"], "expiresAt": time.time() + 60.0,
    }
    update_overlay(name, state, True)
    if not wait_overlay(name):
        return None
    motion = plan_motion(found["motion"], speed or found["speed"])
    state["motion"] = motion
    update_overlay(name, state, True)
    if data["action"] == "set":
        data["motion"] = {"kind": motion["kind"], "startAt": motion["dragStart"],
                          "duration": max(0.001, motion["dragEnd"] - motion["dragStart"])}
    time.sleep(max(0.0, motion["dragStart"] - 0.1 - time.time()))
    return state


def handshake(engine, client, streams):
    """Find agent_matlab. Read only, so a lost answer never hides a change."""
    global reached
    wait = min(20.0, HANDSHAKE_SECONDS * HANDSHAKE_GROWTH ** (int(os.environ.get(TRY_VARIABLE, "1")) - 1))
    answer = client.which("agent_matlab", background=True, **streams)
    try:
        source = answer.result(timeout=wait)
    except engine.TimeoutError:
        raise DeadConnection from None
    reached = True
    return source


def try_again(raw: bytes, deadline: float):
    """Run the same request in a clean process and leave with its result."""
    env = {**os.environ, TRY_VARIABLE: str(int(os.environ.get(TRY_VARIABLE, "1")) + 1)}
    left = max(1, int(deadline - time.time()))
    done = subprocess.run([sys.executable, str(Path(__file__).resolve()), *sys.argv[1:],
                           "--timeout", str(left)], input=raw, env=env)
    os._exit(done.returncode)  # The dead connection would block a normal exit.


def request(engine, name, data, agent: str, overlay_enabled: bool, speed=None):
    if not isinstance(data, dict) or data.get("action") not in ACTIONS:
        raise ValueError("Unsupported request. Enable control from MATLAB with agent_share.")
    action = data["action"]
    if action != "status" and not data.get("sessionId"):
        raise ValueError("Use the sessionId returned by status.")
    if name not in engine.find_matlab():
        raise ValueError("Session unavailable. Check --list and the name in MATLAB.")
    data = dict(data)
    data.pop("motion", None)  # Internal: only the plan below may set it.
    pre = _pre_visual(action, data, agent)
    if pre:
        update_overlay(name, pre, overlay_enabled)
    shown = None
    client = engine.connect_matlab(name)
    result = None
    dead = False
    try:
        # Keep warnings or callback output out of the JSON stream.
        streams = dict(stdout=io.StringIO(), stderr=io.StringIO())
        source = handshake(engine, client, streams)
        expected = Path(__file__).with_name("agent_matlab.m")
        if not source or not expected.samefile(source):
            raise ValueError("Run agent_share from this controller folder in the intended desktop.")
        if overlay_enabled and sys.platform == "win32" and action in ("set", "invoke"):
            try:
                shown = show_pointer(client, name, data, agent, speed, streams)
            except Exception:
                shown = None  # The pointer is a courtesy. It never blocks the action.
        raw = client.agent_matlab(json.dumps(data, ensure_ascii=False), **streams)
        result = json.loads(raw)
    except DeadConnection:
        dead = True
        raise
    finally:
        try:
            if not dead:
                client.quit()  # Detach from the shared engine, leaving its desktop alive.
        except Exception as exc:
            if result is not None:
                result["warning"] = f"Detach failed: {exc}. Do not replay this action."
    if result is not None:
        if action == "disconnect" or result.get("identifier") == "AgentMatlab:Disconnected":
            update_overlay(name, {"mode": "off"}, overlay_enabled)
        elif shown or pre:
            base = shown or pre
            vis = result.get("visual") if isinstance(result.get("visual"), dict) else {}
            if shown:
                # Let the release finish, then rest where the action ended.
                time.sleep(max(0.0, shown["motion"]["releaseAt"] + 0.1 - time.time()))
            update_overlay(name, {
                **base,
                "mode": "idle" if result.get("ok") else "error",
                "label": base["label"] if shown else vis.get("label", base["label"]),
                "where": vis.get("where", base["where"]),
                "expiresAt": time.time() + 12.0,
            }, overlay_enabled)
    return result


def timed_out():
    # Native Engine calls (including detach) can block. End this CLI only.
    # The desktop and any submitted calculation belong to the owner.
    if not reached:
        os.write(1, b'{"ok":false,"identifier":"AgentMatlab:Unreachable","error":"MATLAB did not answer, so nothing was executed. It may be busy or showing a dialog."}\n')
        os._exit(124)
    os.write(1, b'{"ok":false,"identifier":"AgentMatlab:Timeout","error":"Unknown outcome. Check MATLAB before continuing. Do not retry automatically."}\n')
    os._exit(124)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    target = parser.add_mutually_exclusive_group(required=True)
    target.add_argument("--list", action="store_true")
    target.add_argument("--session")
    target.add_argument("--launch", action="store_true", help="Launch a dedicated shared MATLAB desktop")
    parser.add_argument("--name", help="Session name for --launch (default <Agent>MATLAB_<pid>)")
    parser.add_argument("--agent", help="Assistant display name (e.g. Claude, Codex, Ada)")
    parser.add_argument("--lang", choices=("en", "es"), default="en", help="Panel UI language for --launch")
    parser.add_argument("--file", type=Path, help="UTF-8 request file (default stdin)")
    parser.add_argument("--timeout", type=int, default=120, help="client deadline in seconds")
    parser.add_argument("--no-overlay", action="store_true", help="Disable visual overlay on Windows")
    parser.add_argument("--speed", type=float, help="Pointer speed for this call, 0.25 (slow) to 3 (fast). Default: the one in the panel")
    args = parser.parse_args()
    if args.speed is not None and not SPEED_RANGE[0] <= args.speed <= SPEED_RANGE[1]:
        parser.error("speed must be between 0.25 and 3")
    if args.timeout < 1:
        parser.error("timeout must be positive")
    agent = sanitize_agent(args.agent)
    watchdog = threading.Timer(args.timeout, timed_out)
    watchdog.daemon = True
    watchdog.start()
    deadline = time.time() + args.timeout
    raw = b""
    try:
        import matlab.engine
        if args.list:
            result = {"ok": True, "sessions": list(matlab.engine.find_matlab())}
        elif args.launch:
            result = launch_own_session(matlab.engine, args.name, agent, args.lang, args.timeout)
        else:
            raw = args.file.read_bytes() if args.file else sys.stdin.buffer.read()
            result = request(matlab.engine, args.session, json.loads(raw.decode("utf-8-sig")), agent, not args.no_overlay, args.speed)
        watchdog.cancel()
        print(json.dumps(result, ensure_ascii=True, allow_nan=False))
        return 0 if result["ok"] else 1
    except DeadConnection:
        watchdog.cancel()
        try_again(raw, deadline)
    except Exception as exc:
        watchdog.cancel()
        print(json.dumps({"ok": False, "error": str(exc), "identifier": type(exc).__name__}))
        return 1


if __name__ == "__main__":
    sys.exit(main())
