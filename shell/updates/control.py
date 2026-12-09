#!/usr/bin/env python3
"""Inspect pending, live, and historical system updates for Pond."""

from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta
import json
import os
import re
import subprocess
import sys

PACMAN_LOG = "/var/log/pacman.log"
MAX_LOG_BYTES = 512 * 1024  # Read at most the tail 512 KiB for fast history parsing.

REBOOT_PATTERNS = (
    re.compile(r"^linux(-|$)"),
    re.compile(r"^(lib32-)?glibc$"),
    re.compile(r"^systemd(-|$)"),
    re.compile(r"^dbus(-|$)"),
    re.compile(r"^mesa$"),
    re.compile(r"^nvidia(-|$)"),
    re.compile(r"^(intel|amd)-ucode$"),
)

ALPM_PKG_RE = re.compile(
    r"^\[([^\]]+)\]\s+\[ALPM\]\s+(upgraded|installed|removed|downgraded)\s+(\S+)\s+\(([^)]+)\)"
)
SNAPSHOT_RE = re.compile(r"^\[([^\]]+)\]\s+\[ALPM-SCRIPTLET\]\s+==>\s+root:\s+(\d+)")
ALPM_HOOK_RE = re.compile(r"^\[([^\]]+)\]\s+\[ALPM\]\s+running\s+'([^']+)'")
PACMAN_STAGE_RE = re.compile(
    r"^\[([^\]]+)\]\s+\[PACMAN\]\s+(synchronizing package lists|starting full system upgrade)"
)
ANSI_RE = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")


def strip_ansi(text):
    return ANSI_RE.sub("", text)


def run_cmd(cmd, timeout=25, extra_env=None):
    env = {**os.environ, "LC_ALL": "C"}
    if extra_env:
        env.update(extra_env)
    try:
        proc = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            timeout=timeout,
            env=env,
        )
        return proc.returncode, proc.stdout, proc.stderr
    except (FileNotFoundError, subprocess.TimeoutExpired, OSError) as exc:
        return -1, "", str(exc)


def needs_reboot(name):
    return any(p.match(name) for p in REBOOT_PATTERNS)


def get_package_sets():
    _, pond_out, _ = run_cmd(["pacman", "-Slq", "pond"], timeout=5)
    _, aur_out, _ = run_cmd(["pacman", "-Qmq"], timeout=5)
    pond_set = {line.strip() for line in pond_out.splitlines() if line.strip()}
    aur_set = {line.strip() for line in aur_out.splitlines() if line.strip()}
    return pond_set, aur_set


def classify_source(name, pond_set, aur_set, default="Arch"):
    if name in aur_set:
        return "AUR"
    if name in pond_set or name.startswith("pond-") or name.startswith("linux-pond"):
        return "Pond"
    return default


def parse_arrow_lines(text, source_fn):
    items = []
    for raw in text.splitlines():
        line = strip_ansi(raw).strip()
        if not line or " -> " not in line:
            continue
        left, new_ver = line.rsplit(" -> ", 1)
        parts = left.split()
        if len(parts) < 2:
            continue
        name, old_ver = parts[0], parts[-1]
        items.append(
            {
                "name": name,
                "old": old_ver,
                "new": new_ver.strip(),
                "source": source_fn(name),
                "reboot": needs_reboot(name),
            }
        )
    return items


def fetch_flatpak_updates():
    rc, out, _ = run_cmd(
        ["flatpak", "remote-ls", "--updates", "--columns=application,version,branch"],
        timeout=20,
    )
    if rc != 0 or not out.strip():
        return []
    _, inst_out, _ = run_cmd(
        ["flatpak", "list", "--columns=application,version,branch"], timeout=10
    )
    installed = {}
    for line in inst_out.splitlines():
        cols = line.split("\t")
        if cols:
            app_id = cols[0].strip()
            ver = cols[1].strip() if len(cols) > 1 else ""
            branch = cols[2].strip() if len(cols) > 2 else ""
            installed[(app_id, branch)] = ver

    items = []
    seen = set()
    for line in out.splitlines():
        cols = [c.strip() for c in line.split("\t")]
        if not cols or not cols[0]:
            continue
        app_id = cols[0]
        new_ver = cols[1] if len(cols) > 1 and cols[1] else ""
        branch = cols[2] if len(cols) > 2 and cols[2] else ""
        key = (app_id, branch)
        if key in seen:
            continue
        seen.add(key)
        old_ver = installed.get(key, "")
        label_old = old_ver or (f"branch {branch}" if branch else "installed")
        label_new = new_ver or "update"
        if label_old == label_new:
            label_new = "update"
        items.append(
            {
                "name": app_id,
                "old": label_old,
                "new": label_new,
                "source": "Flatpak",
                "reboot": False,
            }
        )
    return items


def cmd_pending():
    runtime_dir = os.environ.get("XDG_RUNTIME_DIR") or f"/tmp/pond-updates-{os.getuid()}"
    checkdb = os.path.join(runtime_dir, "pond-updates-checkdb")

    with ThreadPoolExecutor(max_workers=4) as pool:
        f_sets = pool.submit(get_package_sets)
        f_repo = pool.submit(
            run_cmd,
            ["checkupdates", "--nocolor"],
            30,
            {"CHECKUPDATES_DB": checkdb},
        )
        f_aur = pool.submit(run_cmd, ["paru", "-Qua", "--color", "never"], 25)
        f_fp = pool.submit(fetch_flatpak_updates)

        pond_set, aur_set = f_sets.result()
        rc_repo, out_repo, err_repo = f_repo.result()
        _, out_aur, _ = f_aur.result()
        fp_items = f_fp.result()

    check_error = ""
    if rc_repo in (0, 2):
        repo_items = parse_arrow_lines(
            out_repo, lambda n: classify_source(n, pond_set, aur_set, "Arch")
        )
    else:
        repo_items = []
        detail = strip_ansi(err_repo or "").strip().splitlines()
        check_error = (
            detail[-1][:140]
            if detail
            else "Could not reach package mirrors (offline or busy)."
        )

    aur_items = parse_arrow_lines(out_aur, lambda _: "AUR")

    # Deduplicate: prefer Pond/Arch repo over AUR if a package appears in both; keep Flatpak separate.
    seen_pacman = set()
    combined = []
    for item in repo_items + aur_items:
        if item["name"] in seen_pacman:
            continue
        seen_pacman.add(item["name"])
        combined.append(item)

    seen_fp = set()
    for item in fp_items:
        fp_key = (item["name"], item["old"], item["new"])
        if fp_key in seen_fp:
            continue
        seen_fp.add(fp_key)
        combined.append(item)

    order = {"Pond": 0, "Arch": 1, "AUR": 2, "Flatpak": 3}
    combined.sort(key=lambda x: (order.get(x["source"], 9), not x["reboot"], x["name"]))

    reboot_reasons = [p["name"] for p in combined if p["reboot"]]
    log_size = os.path.getsize(PACMAN_LOG) if os.path.exists(PACMAN_LOG) else 0
    return {
        "packages": combined,
        "count": len(combined),
        "rebootRequired": bool(reboot_reasons),
        "rebootReasons": reboot_reasons[:6],
        "logOffset": log_size,
        "checkedAt": datetime.now().strftime("%H:%M"),
        "checkError": check_error,
    }


def parse_iso_ts(ts_str):
    try:
        if len(ts_str) >= 5 and ts_str[-5] in "+-" and ":" not in ts_str[-5:]:
            ts_str = ts_str[:-2] + ":" + ts_str[-2:]
        return datetime.fromisoformat(ts_str)
    except ValueError:
        return None


def parse_flatpak_history(limit=80):
    rc, out, _ = run_cmd(
        ["flatpak", "history", "--columns=time,change,application,branch"], timeout=10
    )
    if rc != 0 or not out.strip():
        return []
    now = datetime.now()
    year = now.year
    events = []
    for raw in out.splitlines()[-limit:]:
        cols = [c.strip() for c in raw.split("\t")]
        if len(cols) < 3:
            continue
        time_str, change, app_id = cols[0], cols[1], cols[2]
        branch = cols[3] if len(cols) > 3 else ""
        clean_time = re.sub(r"\s+", " ", time_str.replace("\u2007", " ")).strip()
        try:
            dt = datetime.strptime(f"{year} {clean_time}", "%Y %b %d %H:%M:%S")
        except ValueError:
            continue
        if dt > now + timedelta(days=1):
            dt = dt.replace(year=year - 1)
        if "update" in change:
            action = "upgraded"
        elif "install" in change:
            action = "installed"
        elif "uninstall" in change:
            action = "removed"
        else:
            continue
        events.append(
            {
                "dt": dt,
                "name": app_id,
                "action": action,
                "old": "",
                "new": branch or "latest",
                "source": "Flatpak",
                "reboot": False,
            }
        )
    return events


def read_tail_lines(path, max_bytes=MAX_LOG_BYTES):
    if not os.path.exists(path):
        return []
    try:
        size = os.path.getsize(path)
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            if size > max_bytes:
                fh.seek(size - max_bytes)
                fh.readline()  # discard partial first line
            return fh.readlines()
    except OSError:
        return []


def cmd_history(max_sessions=15):
    pond_set, aur_set = get_package_sets()
    events = []
    snapshots = []

    for line in read_tail_lines(PACMAN_LOG):
        m = ALPM_PKG_RE.match(line)
        if m:
            dt = parse_iso_ts(m.group(1))
            if not dt:
                continue
            action, name, ver_info = m.group(2), m.group(3), m.group(4)
            if " -> " in ver_info:
                old_v, new_v = [v.strip() for v in ver_info.split(" -> ", 1)]
            else:
                old_v, new_v = (
                    ("", ver_info.strip())
                    if action == "installed"
                    else (ver_info.strip(), "")
                )
            events.append(
                {
                    "dt": dt.replace(tzinfo=None),
                    "name": name,
                    "action": action,
                    "old": old_v,
                    "new": new_v,
                    "source": classify_source(name, pond_set, aur_set, "Arch"),
                    "reboot": needs_reboot(name),
                }
            )
            continue
        sm = SNAPSHOT_RE.match(line)
        if sm:
            dt = parse_iso_ts(sm.group(1))
            if dt:
                snapshots.append((dt.replace(tzinfo=None), int(sm.group(2))))

    events.extend(parse_flatpak_history())
    events.sort(key=lambda e: e["dt"])

    sessions = []
    for ev in events:
        if not sessions or (ev["dt"] - sessions[-1]["end"]).total_seconds() > 300:
            sessions.append(
                {
                    "start": ev["dt"],
                    "end": ev["dt"],
                    "packages": [ev],
                }
            )
        else:
            sessions[-1]["end"] = ev["dt"]
            sessions[-1]["packages"].append(ev)

    formatted = []
    for sess in reversed(sessions[-max_sessions:]):
        pkgs = sess["packages"]
        sess_snaps = [
            num
            for sdt, num in snapshots
            if -15 <= (sdt - sess["start"]).total_seconds()
            and (sdt - sess["end"]).total_seconds() <= 30
        ]
        snap_label = ""
        if len(sess_snaps) >= 2:
            snap_label = f"Btrfs #{min(sess_snaps)} → #{max(sess_snaps)}"
        elif len(sess_snaps) == 1:
            snap_label = f"Btrfs #{sess_snaps[0]}"

        sources = []
        for s in ("Pond", "Arch", "AUR", "Flatpak"):
            if any(p["source"] == s for p in pkgs):
                sources.append(s)

        upgraded_count = sum(1 for p in pkgs if p["action"] == "upgraded")
        installed_count = sum(1 for p in pkgs if p["action"] == "installed")
        removed_count = sum(1 for p in pkgs if p["action"] == "removed")
        downgraded_count = sum(1 for p in pkgs if p["action"] == "downgraded")
        parts = []
        if upgraded_count:
            parts.append(f"{upgraded_count} upgraded")
        if installed_count:
            parts.append(f"{installed_count} installed")
        if removed_count:
            parts.append(f"{removed_count} removed")
        if downgraded_count:
            parts.append(f"{downgraded_count} downgraded")

        formatted.append(
            {
                "id": sess["start"].strftime("%Y%m%d%H%M%S"),
                "date": sess["start"].strftime("%b %-d · %H:%M"),
                "summary": ", ".join(parts) or f"{len(pkgs)} changes",
                "count": len(pkgs),
                "reboot": any(p["reboot"] for p in pkgs),
                "snapshot": snap_label,
                "sources": sources,
                "packages": [
                    {
                        "name": p["name"],
                        "action": p["action"],
                        "old": p["old"],
                        "new": p["new"],
                        "source": p["source"],
                        "reboot": p["reboot"],
                    }
                    for p in pkgs
                ],
            }
        )

    return {"sessions": formatted}


def detect_active_worker():
    """Inspect /proc to detect active paru/makepkg/flatpak work between pacman.log writes."""
    my_uid = os.getuid()
    aur_pkg = ""
    has_paru = False
    has_makepkg = False
    has_flatpak = False

    try:
        entries = os.listdir("/proc")
    except OSError:
        return None

    for entry in entries:
        if not entry.isdigit():
            continue
        pdir = f"/proc/{entry}"
        try:
            if os.stat(pdir).st_uid != my_uid:
                continue
            with open(f"{pdir}/cmdline", "rb") as fh:
                parts = [p.decode("utf-8", "replace") for p in fh.read().split(b"\0") if p]
            if not parts:
                continue
            exe = os.path.basename(parts[0])
            cmd_joined = " ".join(parts)
            if exe == "makepkg" or (exe in ("bash", "sh") and "/usr/bin/makepkg" in cmd_joined):
                has_makepkg = True
                try:
                    cwd = os.readlink(f"{pdir}/cwd")
                    if "/paru/clone/" in cwd:
                        aur_pkg = cwd.split("/paru/clone/", 1)[1].split("/", 1)[0]
                except OSError:
                    pass
            elif exe == "paru":
                # Ignore our own read-only `paru -Qua` check.
                if "-Qua" in parts:
                    continue
                has_paru = True
            elif exe == "flatpak" and "update" in parts:
                has_flatpak = True
        except OSError:
            continue

    if has_makepkg:
        return (
            f"Building AUR package: {aur_pkg}…" if aur_pkg else "Building AUR package…",
            aur_pkg,
        )
    if has_paru:
        return ("Checking & downloading AUR updates…", aur_pkg)
    if has_flatpak:
        return ("Updating Flatpak apps…", "")
    return None


def cmd_live(offset_str="0", run_log=""):
    try:
        offset = int(offset_str)
    except ValueError:
        offset = -1

    completed = []
    completed_map = {}
    stage = "Preparing update…"
    current = ""
    last_line = ""
    pacman_finished_hook = False

    if offset >= 0 and os.path.exists(PACMAN_LOG):
        try:
            size = os.path.getsize(PACMAN_LOG)
            if offset > size:
                offset = size
            with open(PACMAN_LOG, "r", encoding="utf-8", errors="replace") as fh:
                fh.seek(offset)
                new_lines = fh.readlines()
        except OSError:
            new_lines = []

        for raw in new_lines:
            line = raw.strip()
            if not line:
                continue
            m = ALPM_PKG_RE.match(line)
            if m:
                action, name, ver_info = m.group(2), m.group(3), m.group(4)
                if " -> " in ver_info:
                    old_v, new_v = [v.strip() for v in ver_info.split(" -> ", 1)]
                else:
                    old_v, new_v = "", ver_info.strip()
                if name not in completed_map:
                    completed.append(name)
                completed_map[name] = {
                    "name": name,
                    "action": action,
                    "old": old_v,
                    "new": new_v,
                }
                current = name
                stage = f"Upgraded {name}"
                last_line = line
                pacman_finished_hook = False
                continue
            hm = ALPM_HOOK_RE.match(line)
            if hm:
                hook = hm.group(2)
                if "snap-pac-pre" in hook:
                    stage = "Creating pre-update snapshot…"
                elif "snap-pac-post" in hook:
                    stage = "Creating post-update snapshot…"
                    pacman_finished_hook = True
                elif "mkinitcpio" in hook:
                    stage = "Rebuilding kernel initramfs…"
                elif "grub" in hook:
                    stage = "Updating boot entries…"
                else:
                    stage = f"Running {hook}…"
                last_line = line
                continue
            sm = PACMAN_STAGE_RE.match(line)
            if sm:
                msg = sm.group(2)
                stage = (
                    "Syncing package databases…"
                    if "synchronizing" in msg
                    else "Downloading & preparing packages…"
                )
                last_line = line
                pacman_finished_hook = False

    if run_log and os.path.exists(run_log):
        try:
            with open(run_log, "r", encoding="utf-8", errors="replace") as fh:
                tail = [strip_ansi(ln).strip() for ln in fh.readlines()[-20:]]
                tail = [ln for ln in tail if ln]
            if tail:
                pm_last = tail[-1]
                if not last_line or pacman_finished_hook:
                    last_line = pm_last
                low = pm_last.lower()
                if "making package:" in low:
                    after_colon = pm_last.split(":", 1)[-1].strip().split()
                    if after_colon:
                        pkg = after_colon[0]
                        stage = f"Building AUR package: {pkg}…"
                        current = pkg
                elif "retrieving packages" in low or "downloading" in low:
                    stage = "Downloading packages…"
                elif "flatpak" in low and (pacman_finished_hook or not completed):
                    stage = "Updating Flatpak apps…"
        except OSError:
            pass

    worker = detect_active_worker()
    if worker:
        worker_stage, worker_pkg = worker
        if worker_pkg or pacman_finished_hook or not completed:
            stage = worker_stage
            if worker_pkg:
                current = worker_pkg

    return {
        "stage": stage,
        "current": current,
        "completed": completed,
        "completedCount": len(completed),
        "completedDetails": [completed_map[n] for n in completed],
        "lastLine": last_line,
    }


def cmd_error(run_log=""):
    if not run_log or not os.path.exists(run_log):
        return {
            "message": "Update failed before completing. Check your connection or try again."
        }
    try:
        with open(run_log, "r", encoding="utf-8", errors="replace") as fh:
            lines = [strip_ansi(ln).strip() for ln in fh.readlines()[-40:]]
        lines = [ln for ln in lines if ln]
    except OSError:
        lines = []
    for ln in reversed(lines):
        low = ln.lower()
        if any(
            k in low
            for k in (
                "error:",
                "failed",
                "could not",
                "aborted",
                "not authorized",
                "dismissed",
                "conflict",
            )
        ):
            return {"message": ln[:180]}
    if lines:
        return {"message": lines[-1][:180]}
    return {
        "message": "Update failed before completing. Check your connection or try again."
    }


def main():
    if len(sys.argv) < 2:
        print(json.dumps({"error": "usage: control.py <pending|history|live|error>"}))
        return 1
    cmd = sys.argv[1]
    if cmd == "pending":
        data = cmd_pending()
    elif cmd == "history":
        data = cmd_history()
    elif cmd == "live":
        offset = sys.argv[2] if len(sys.argv) > 2 else "-1"
        run_log = sys.argv[3] if len(sys.argv) > 3 else ""
        data = cmd_live(offset, run_log)
    elif cmd == "error":
        run_log = sys.argv[2] if len(sys.argv) > 2 else ""
        data = cmd_error(run_log)
    else:
        print(json.dumps({"error": f"unknown command: {cmd}"}))
        return 1
    print(json.dumps(data))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
