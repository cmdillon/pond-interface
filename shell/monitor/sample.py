"""Read Linux counters on demand. One sampler serves all sidebar instances."""
import ctypes
from functools import lru_cache
import glob
import json
import os
import subprocess
import sys
import time

PROC = "/proc"
DRM = "/sys/class/drm"
HWMON = "/sys/class/hwmon"
RAPL = "/sys/class/powercap/intel-rapl:0/energy_uj"
PAGE = os.sysconf("SC_PAGE_SIZE")
TICKS = os.sysconf("SC_CLK_TCK")
ASLEEP_STATES = frozenset((b"suspended", b"suspending", b"resuming"))
SSD_INTERVAL = 15.0
FULL_REFRESH_INTERVAL = 30.0
DETAILS_REFRESH_INTERVAL = 16.0
UNITS_MIB = {b"KiB": 1.0 / 1024.0, b"MiB": 1.0, b"GiB": 1024.0}


def read_bytes(path):
    try:
        with open(path, "rb") as f:
            return f.read()
    except OSError:
        return b""


def read_text(path):
    return read_bytes(path).decode("utf-8", "replace").strip()


def scaled(path, divisor):
    raw = read_bytes(path).strip()
    if not raw:
        return None
    try:
        return round(float(raw) / divisor, 1)
    except ValueError:
        return None


@lru_cache(maxsize=16)
def gpu_name(device):
    # Use the udev database. Probing PCI configuration can wake a sleeping GPU.
    vendor = {"0x8086": "Intel", "0x10de": "NVIDIA", "0x1002": "AMD"}.get(
        read_text(device + "/vendor"), "GPU")
    try:
        props = subprocess.check_output(
            ["udevadm", "info", "-q", "property", device], text=True,
            stderr=subprocess.DEVNULL, timeout=1)
    except (OSError, subprocess.SubprocessError):
        return vendor, vendor
    model = next((line.partition("=")[2] for line in props.splitlines()
                  if line.startswith("ID_MODEL_FROM_DATABASE=")), "")
    if "[" in model:
        model = model.split("[", 1)[1].split("]", 1)[0].split(" / ")[0]
    return vendor, (vendor + " " + model.removeprefix(vendor + " ")).strip()


class _NvmlUtil(ctypes.Structure):
    _fields_ = [("gpu", ctypes.c_uint), ("memory", ctypes.c_uint)]


class _NvmlMem(ctypes.Structure):
    _fields_ = [("total", ctypes.c_ulonglong),
                ("free", ctypes.c_ulonglong),
                ("used", ctypes.c_ulonglong)]


class _Nvml:
    """In-process NVML client that never wakes or pins a suspended GPU."""

    def __init__(self):
        self._lib = None
        self._unavailable = False
        self._initialized = False
        self._handles = {}

    def _load(self):
        if self._lib is not None or self._unavailable:
            return self._lib is not None
        try:
            lib = ctypes.CDLL("libnvidia-ml.so.1")
            c_vp, c_u, c_i = ctypes.c_void_p, ctypes.c_uint, ctypes.c_int
            lib.nvmlInit_v2.restype = c_i
            lib.nvmlShutdown.restype = c_i
            lib.nvmlDeviceGetHandleByPciBusId_v2.argtypes = [ctypes.c_char_p, ctypes.POINTER(c_vp)]
            lib.nvmlDeviceGetHandleByPciBusId_v2.restype = c_i
            lib.nvmlDeviceGetUtilizationRates.argtypes = [c_vp, ctypes.POINTER(_NvmlUtil)]
            lib.nvmlDeviceGetUtilizationRates.restype = c_i
            lib.nvmlDeviceGetMemoryInfo.argtypes = [c_vp, ctypes.POINTER(_NvmlMem)]
            lib.nvmlDeviceGetMemoryInfo.restype = c_i
            lib.nvmlDeviceGetTemperature.argtypes = [c_vp, c_u, ctypes.POINTER(c_u)]
            lib.nvmlDeviceGetTemperature.restype = c_i
            lib.nvmlDeviceGetPowerUsage.argtypes = [c_vp, ctypes.POINTER(c_u)]
            lib.nvmlDeviceGetPowerUsage.restype = c_i
            lib.nvmlDeviceGetClockInfo.argtypes = [c_vp, c_u, ctypes.POINTER(c_u)]
            lib.nvmlDeviceGetClockInfo.restype = c_i
            self._compute_procs = (getattr(lib, "nvmlDeviceGetComputeRunningProcesses_v3", None)
                                   or getattr(lib, "nvmlDeviceGetComputeRunningProcesses_v2", None))
            self._graphics_procs = (getattr(lib, "nvmlDeviceGetGraphicsRunningProcesses_v3", None)
                                    or getattr(lib, "nvmlDeviceGetGraphicsRunningProcesses_v2", None))
            for fn in (self._compute_procs, self._graphics_procs):
                if fn is not None:
                    fn.argtypes = [c_vp, ctypes.POINTER(c_u), c_vp]
                    fn.restype = c_i
            self._lib = lib
            return True
        except (OSError, AttributeError):
            self._unavailable = True
            return False

    def shutdown(self):
        if self._initialized and self._lib is not None:
            try:
                self._lib.nvmlShutdown()
            except OSError:
                pass
        self._initialized = False
        self._handles.clear()

    def _has_running_processes(self, handle):
        for fn in (self._compute_procs, self._graphics_procs):
            if fn is None:
                continue
            count = ctypes.c_uint(0)
            rc = fn(handle, ctypes.byref(count), None)
            # NVML_ERROR_INSUFFICIENT_SIZE (7) means at least one active process.
            if rc == 7 or (rc == 0 and count.value > 0):
                return True
        return False

    def query(self, slot, mode):
        if not self._load():
            return _nvidia_smi_fallback(slot, mode)
        lib = self._lib
        if not self._initialized:
            if lib.nvmlInit_v2() != 0:
                return {}
            self._initialized = True
        handle = self._handles.get(slot)
        if handle is None:
            handle = ctypes.c_void_p()
            if lib.nvmlDeviceGetHandleByPciBusId_v2(slot.encode("ascii"), ctypes.byref(handle)) != 0:
                self.shutdown()
                return {}
            self._handles[slot] = handle

        stats = {}
        util = _NvmlUtil()
        if lib.nvmlDeviceGetUtilizationRates(handle, ctypes.byref(util)) == 0:
            stats["gpu"] = float(util.gpu)
        if mode != "hidden":
            mem = _NvmlMem()
            if lib.nvmlDeviceGetMemoryInfo(handle, ctypes.byref(mem)) == 0:
                stats["vram"] = round(mem.used / 1048576.0, 1)
                stats["vramTotal"] = round(mem.total / 1048576.0, 1)
        if mode == "details":
            val = ctypes.c_uint()
            if lib.nvmlDeviceGetTemperature(handle, 0, ctypes.byref(val)) == 0:
                stats["gpuTemp"] = float(val.value)
            if lib.nvmlDeviceGetPowerUsage(handle, ctypes.byref(val)) == 0:
                stats["gpuPower"] = round(val.value / 1000.0, 2)
            if lib.nvmlDeviceGetClockInfo(handle, 0, ctypes.byref(val)) == 0:
                stats["gpuMHz"] = float(val.value)

        # Release /dev/nvidia* descriptors when idle so RTD3 suspend is never blocked.
        if not self._has_running_processes(handle):
            self.shutdown()
        return stats


def _nvidia_smi_fallback(slot, mode):
    if mode == "hidden":
        pairs = (("gpu", "utilization.gpu"),)
    elif mode == "summary":
        pairs = (("gpu", "utilization.gpu"), ("vram", "memory.used"), ("vramTotal", "memory.total"))
    else:
        pairs = (("gpu", "utilization.gpu"), ("gpuTemp", "temperature.gpu"),
                 ("gpuPower", "power.draw"), ("vram", "memory.used"),
                 ("vramTotal", "memory.total"), ("gpuMHz", "clocks.gr"))
    try:
        output = subprocess.check_output(
            ["nvidia-smi", "-i", slot,
             "--query-gpu=" + ",".join(f for _, f in pairs),
             "--format=csv,noheader,nounits"],
            timeout=1, stderr=subprocess.DEVNULL, text=True)
        return {key: float(val) for (key, _), val in zip(pairs, output.split(","))
                if val.strip().replace(".", "", 1).isdigit()}
    except (OSError, subprocess.SubprocessError):
        return {}


def memory_mib_bytes(value):
    parts = value.split()
    if not parts:
        return 0.0
    amount = int(parts[0])
    unit = parts[1] if len(parts) > 1 else b""
    return amount * UNITS_MIB.get(unit, 1.0 / 1048576.0)


def parse_fdinfo(raw, need_mem):
    engines = {}
    capacities = {}
    resident_sys = {}
    shared_sys = {}
    for line in raw.split(b"\n"):
        if not line.startswith(b"drm-"):
            continue
        key, sep, val = line.partition(b":")
        if not sep:
            continue
        val = val.strip()
        if key.startswith(b"drm-engine-"):
            if key.startswith(b"drm-engine-capacity-"):
                try:
                    capacities[key[20:]] = int(val)
                except ValueError:
                    pass
            elif val.endswith(b" ns"):
                try:
                    engines[key[11:]] = int(val.split(None, 1)[0])
                except ValueError:
                    pass
        elif need_mem:
            if key.startswith(b"drm-resident-system"):
                resident_sys[key[19:]] = memory_mib_bytes(val)
            elif key.startswith(b"drm-shared-system"):
                shared_sys[key[17:]] = memory_mib_bytes(val)
    if capacities:
        for name in list(engines):
            cap = capacities.get(name, 1)
            if cap > 1:
                engines[name] /= cap
    return engines, resident_sys, shared_sys


def gpu_load(current, previous, seconds):
    # Simultaneous engines overlap. Report the busiest engine, not their sum.
    totals = {}
    by_pid = {}
    denom = seconds * 1e7
    for key, (pid, ticks) in current.items():
        prev = previous.get(key)
        if prev is None:
            continue
        delta = max(0.0, ticks - prev[1]) / denom
        engine = key[1]
        totals[engine] = totals.get(engine, 0.0) + delta
        usage = by_pid.get(pid)
        if usage is None:
            usage = {}
            by_pid[pid] = usage
        usage[engine] = usage.get(engine, 0.0) + delta
    return (min(100.0, max(totals.values())) if totals else None,
            {pid: round(min(100.0, max(values.values())), 1) for pid, values in by_pid.items()})


def read_meminfo():
    total = avail = None
    try:
        with open("/proc/meminfo", "rb") as f:
            for line in f:
                if line.startswith(b"MemTotal:"):
                    total = int(line.split()[1])
                elif line.startswith(b"MemAvailable:"):
                    avail = int(line.split()[1])
                if total is not None and avail is not None:
                    break
    except OSError:
        return None, None
    return total, avail


class Sampler:
    def __init__(self):
        self.last = self.total = self.idle = 0
        self.energy = None
        self.processes = {}
        self.clients = {}
        self.drm_clients = {}  # (slot, client_id) -> (pid, fdinfo_path)
        self.known_pids = set()
        self.slots = set()
        self.refresh = 0.0
        self.card_meta = []
        self.drm_mtime = 0.0
        self.nvml = _Nvml()
        self.cpu_temp_path = None
        self.ssd_path = None
        self.ssd_value = None
        self.ssd_time = 0.0
        self.rapl_readable = os.access(RAPL, os.R_OK)
        self.cpufreq_paths = sorted(glob.glob("/sys/devices/system/cpu/cpufreq/policy*/scaling_cur_freq"))
        for entry in os.scandir(HWMON):
            name = read_text(entry.path + "/name")
            if name in ("coretemp", "k10temp", "zenpower", "cpu_thermal"):
                self.cpu_temp_path = entry.path + "/temp1_input"
            elif name == "nvme" and self.ssd_path is None:
                self.ssd_path = entry.path + "/temp1_input"
        self._discover_cards()

    def _discover_cards(self):
        try:
            self.drm_mtime = os.stat(DRM).st_mtime
        except OSError:
            self.drm_mtime = 0.0
        entries = []
        try:
            names = sorted(os.listdir(DRM))
        except OSError:
            names = []
        for name in names:
            if not name.startswith("card") or not name[4:].isdigit():
                continue
            card_path = DRM + "/" + name
            device = os.path.realpath(card_path + "/device")
            vendor, gpu_title = gpu_name(device)
            is_nvidia = read_bytes(device + "/vendor").strip() == b"0x10de"
            prefix = name + "-"
            connectors = [DRM + "/" + n + "/enabled" for n in names if n.startswith(prefix)]
            busy = device + "/gpu_busy_percent"
            freq = card_path + "/gt_cur_freq_mhz"
            vram_used = device + "/mem_info_vram_used"
            vram_total = device + "/mem_info_vram_total"
            hw_temp = hw_power = None
            hwmon_dir = device + "/hwmon"
            if os.path.isdir(hwmon_dir):
                for hw in os.scandir(hwmon_dir):
                    if hw.name.startswith("hwmon"):
                        t = hw.path + "/temp1_input"
                        p = hw.path + "/power1_average"
                        if os.path.exists(t):
                            hw_temp = t
                        if os.path.exists(p):
                            hw_power = p
            entries.append({
                "slot": os.path.basename(device),
                "vendor": vendor,
                "name": gpu_title,
                "is_nvidia": is_nvidia,
                "runtime_status": device + "/power/runtime_status",
                "connectors": connectors,
                "display": False,
                "busy": busy if os.path.exists(busy) else None,
                "freq": freq if os.path.exists(freq) else None,
                "vram_used": vram_used if os.path.exists(vram_used) else None,
                "vram_total": vram_total if os.path.exists(vram_total) else None,
                "hw_temp": hw_temp,
                "hw_power": hw_power,
            })
        self.card_meta = entries

    def graphics_cards(self, mode, refresh):
        if refresh:
            try:
                if os.stat(DRM).st_mtime != self.drm_mtime:
                    self._discover_cards()
            except OSError:
                pass
        cards = []
        any_nvidia_active = False
        for meta in self.card_meta:
            if mode != "hidden" or refresh:
                meta["display"] = any(read_bytes(p).strip() == b"enabled" for p in meta["connectors"])
            asleep = read_bytes(meta["runtime_status"]).strip() in ASLEEP_STATES
            info = {
                "slot": meta["slot"],
                "vendor": meta["vendor"],
                "name": meta["name"],
                "display": meta["display"],
                "asleep": asleep,
            }
            if not asleep:
                if meta["is_nvidia"]:
                    any_nvidia_active = True
                    info.update(self.nvml.query(meta["slot"], mode))
                else:
                    if meta["busy"] is not None:
                        info["gpu"] = scaled(meta["busy"], 1)
                    if mode != "hidden":
                        if meta["vram_used"] is not None:
                            info["vram"] = scaled(meta["vram_used"], 1048576)
                        if meta["vram_total"] is not None:
                            info["vramTotal"] = scaled(meta["vram_total"], 1048576)
                    if mode == "details":
                        if meta["freq"] is not None:
                            info["gpuMHz"] = scaled(meta["freq"], 1)
                        if meta["hw_temp"] is not None:
                            info["gpuTemp"] = scaled(meta["hw_temp"], 1000)
                        if meta["hw_power"] is not None:
                            info["gpuPower"] = scaled(meta["hw_power"], 1e6)
            cards.append(info)
        if not any_nvidia_active:
            self.nvml.shutdown()
        cards.sort(key=lambda gpu: (not gpu["display"], gpu["asleep"]))
        return cards

    def _scan_pid_dri(self, pid, need_slots):
        fd_dir = f"/proc/{pid}/fd"
        try:
            it = os.scandir(fd_dir)
        except OSError:
            return
        with it:
            for fd in it:
                try:
                    target = os.readlink(fd.path)
                except OSError:
                    continue
                if not target.startswith("/dev/dri/"):
                    continue
                info_path = f"/proc/{pid}/fdinfo/{fd.name}"
                raw = read_bytes(info_path)
                if not raw:
                    continue
                slot = cid = None
                for line in raw.split(b"\n"):
                    if line.startswith(b"drm-pdev:"):
                        slot = line[9:].strip().decode("ascii", "ignore")
                    elif line.startswith(b"drm-client-id:"):
                        cid = line[14:].strip().decode("ascii", "ignore")
                    if slot is not None and cid is not None:
                        break
                if slot in need_slots and cid:
                    self.drm_clients.setdefault((slot, cid), (pid, info_path))

    def scan(self, cards, details, elapsed, refresh):
        need_slots = set()
        for gpu in cards:
            if gpu["asleep"]:
                continue
            if gpu.get("gpu") is None or (details and (gpu is cards[0] or not gpu.get("vramTotal"))):
                need_slots.add(gpu["slot"])

        processes, rows = {}, []
        cur_pids = set()
        try:
            with os.scandir(PROC) as it:
                for entry in it:
                    name = entry.name
                    if not name.isdigit():
                        continue
                    pid = int(name)
                    cur_pids.add(pid)
                    if details:
                        raw = read_bytes(f"/proc/{name}/stat")
                        if not raw:
                            continue
                        head, sep, tail = raw.rpartition(b") ")
                        if not sep:
                            continue
                        fields = tail.split()
                        if len(fields) < 22:
                            continue
                        rss = int(fields[21])
                        if rss <= 0:
                            continue
                        key = (pid, fields[19])
                        ticks = int(fields[11]) + int(fields[12])
                        processes[key] = ticks
                        prev_ticks = self.processes.get(key, ticks)
                        cpu = (ticks - prev_ticks) * 100.0 / (elapsed * TICKS)
                        open_paren = head.find(b"(")
                        pname = head[open_paren + 1:].decode("utf-8", "replace") if open_paren >= 0 else ""
                        rows.append({
                            "pid": pid,
                            "name": pname,
                            "cpu": round(max(0.0, cpu), 1),
                            "mem": rss * PAGE // 1024,
                        })
        except OSError:
            pass

        if need_slots:
            if refresh:
                self.drm_clients.clear()
                self.known_pids.clear()
                for pid in cur_pids:
                    self._scan_pid_dri(pid, need_slots)
                self.known_pids = cur_pids
            else:
                # Drop exited processes and scan newly spawned processes immediately.
                dead = [k for k, (pid, _) in self.drm_clients.items() if pid not in cur_pids]
                for k in dead:
                    del self.drm_clients[k]
                new_pids = cur_pids - self.known_pids
                self.known_pids &= cur_pids
                for pid in new_pids:
                    self._scan_pid_dri(pid, need_slots)
                    self.known_pids.add(pid)

        need_mem_slots = {gpu["slot"] for gpu in cards
                          if details and not gpu["asleep"] and not gpu.get("vramTotal")}
        per_slot = {slot: ({}, 0.0, []) for slot in need_slots}  # counters, private, shared
        stale_keys = []
        rescan_pids = set()

        for key, (pid, info_path) in list(self.drm_clients.items()):
            slot, cid = key
            if slot not in per_slot:
                continue
            raw = read_bytes(info_path)
            if not raw:
                stale_keys.append(key)
                if pid in cur_pids:
                    rescan_pids.add(pid)
                continue
            need_mem = slot in need_mem_slots
            eng, res_sys, shr_sys = parse_fdinfo(raw, need_mem)
            counters, private, shared = per_slot[slot]
            for ename, ticks in eng.items():
                counters[(cid, ename)] = (pid, ticks)
            if need_mem and res_sys:
                for region, resident in res_sys.items():
                    exported = shr_sys.get(region, 0.0)
                    private += max(0.0, resident - exported)
                    shared.append(min(resident, exported))
                per_slot[slot] = (counters, private, shared)

        if stale_keys:
            for k in stale_keys:
                self.drm_clients.pop(k, None)
            for pid in rescan_pids:
                self._scan_pid_dri(pid, need_slots)

        loads = {}
        for gpu in cards:
            slot = gpu["slot"]
            if slot not in per_slot:
                if gpu["asleep"]:
                    self.clients.pop(slot, None)
                continue
            counters, private, shared = per_slot[slot]
            # Shared buffers may occur in every client. Count only the largest
            # shared contribution to give a conservative lower bound.
            if shared and not gpu.get("vramTotal"):
                gpu["ramMin"] = int(private + max(shared))
            busy, usage = gpu_load(counters, self.clients.get(slot, {}), elapsed)
            self.clients[slot] = counters
            if gpu.get("gpu") is None:
                gpu["gpu"] = busy
            if gpu is cards[0]:
                loads = usage
        self.processes = processes
        for row in rows:
            row["gpu"] = loads.get(row["pid"])
        return bool(loads), rows

    def _cpu_ghz(self):
        if self.cpufreq_paths:
            total = count = 0
            for path in self.cpufreq_paths:
                raw = read_bytes(path).strip()
                if raw:
                    try:
                        total += int(raw)
                        count += 1
                    except ValueError:
                        pass
            if count:
                return total / count / 1e6
        raw = read_bytes("/proc/cpuinfo")
        if not raw:
            return None
        freq = []
        for line in raw.split(b"\n"):
            if line.startswith(b"cpu MHz"):
                try:
                    freq.append(float(line.split(b":", 1)[1]))
                except ValueError:
                    pass
        return sum(freq) / len(freq) / 1000.0 if freq else None

    def sample(self, mode):
        details = mode == "details"
        hidden = mode == "hidden"
        now = time.monotonic()
        elapsed = max(0.001, now - self.last)
        self.last = now
        with open("/proc/stat", "rb") as stream:
            cpu = [int(x) for x in stream.readline().split()[1:9]]
        total, idle = sum(cpu), cpu[3] + cpu[4]
        usage = 100.0 * (1.0 - (idle - self.idle) / max(1, total - self.total)) if self.total else None
        self.total, self.idle = total, idle

        baseline = details and not self.processes
        refresh = now >= self.refresh or baseline
        cards = self.graphics_cards(mode, refresh)
        stats = {"gpus": cards, "cpu": usage}

        slots = {gpu["slot"] for gpu in cards if not gpu["asleep"]}
        if slots != self.slots:
            self.slots = slots
            refresh = True
        if refresh:
            self.refresh = now + (DETAILS_REFRESH_INTERVAL if details else FULL_REFRESH_INTERVAL)
        if not details:
            self.processes.clear()
        if details or any(not g["asleep"] and g.get("gpu") is None for g in cards):
            supported, rows = self.scan(cards, details, elapsed, refresh)
            if details:
                # Wait for a delta before showing the first ranking.
                stats["rows"] = [] if baseline else rows
                stats["perGpu"] = supported

        if not hidden:
            mem_total, mem_avail = read_meminfo()
            if mem_total is not None and mem_avail is not None:
                stats["total"] = mem_total
                stats["used"] = mem_total - mem_avail
            if self.cpu_temp_path is not None:
                stats["cpuTemp"] = scaled(self.cpu_temp_path, 1000)
            if self.ssd_path is not None:
                if self.ssd_value is None or now - self.ssd_time >= SSD_INTERVAL:
                    self.ssd_value = scaled(self.ssd_path, 1000)
                    self.ssd_time = now
                stats["ssd"] = self.ssd_value

        if details:
            ghz = self._cpu_ghz()
            if ghz is not None:
                stats["ghz"] = ghz
            energy = scaled(RAPL, 1e6) if self.rapl_readable else None
            if energy is not None and self.energy is not None and energy >= self.energy:
                stats["cpuPower"] = (energy - self.energy) / elapsed
            self.energy = energy
        else:
            self.energy = None
        return stats


if __name__ == "__main__":
    sampler = Sampler()
    try:
        for request in sys.stdin:
            req = request.strip()
            mode = req if req in ("hidden", "summary", "details") else "summary"
            print(json.dumps(sampler.sample(mode)), flush=True)
    finally:
        sampler.nvml.shutdown()
