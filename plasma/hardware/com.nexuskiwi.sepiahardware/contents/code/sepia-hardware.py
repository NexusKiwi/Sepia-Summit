#!/usr/bin/env python3
"""sepia-hardware — the slow-changing half of the Sepia hardware panel (stdlib only).

The widget gets CPU/GPU/memory/network/disk-rate numbers from Plasma's own sensor service
(ksystemstats). This helper covers what that service doesn't:

  sepia-hardware info    hardware to watch, found at runtime (JSON): CPU model and threads, kernel,
                         network interface, system disk, mounted drives, GPU name
  sepia-hardware live    every few seconds (JSON): top processes, drive usage, NVMe temps,
                         GPU fan, the weather
"""
import json, os, re, shutil, subprocess, sys, time
from pathlib import Path

RUN = Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp")
TOP_STATE = RUN / "sepia-hardware-top.json"
WEATHER_CACHE = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "sepia-summit/weather.json"
COMPASS = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
EXTRA_MOUNTS = re.compile(r"^/(run/media/[^/]+|var/mnt|mnt|media)/[^/]+$")   # same rule as install.sh
HOME = "/var/home" if os.path.ismount("/var/home") or Path("/var/home").is_dir() else str(Path.home())


def sh(*cmd, timeout=3):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


# --- info -------------------------------------------------------------------

def cpu_model():
    for line in Path("/proc/cpuinfo").read_text().splitlines():
        if line.startswith("model name"):
            name = line.split(":", 1)[1].strip()
            # "AMD Ryzen 7 5800X 8-Core Processor" -> "AMD Ryzen 7 5800X"; Intel: drop the (R)/(TM) noise
            name = re.sub(r" \d+-Core.*", "", name)
            name = re.sub(r"\((R|TM)\)|CPU|Processor|@.*", "", name)
            return " ".join(name.split())
    return ""


def default_iface():
    m = re.search(r"\bdev (\S+)", sh("ip", "route", "get", "1.1.1.1"))
    return m.group(1) if m else ""


def disk_of(path):
    src = sh("findmnt", "-no", "SOURCE", path).split("[")[0]
    for line in sh("lsblk", "-sno", "NAME,TYPE", src).splitlines():
        parts = line.split()
        if len(parts) == 2 and parts[1] == "disk":
            return re.sub(r"[^a-zA-Z0-9]", "", parts[0])
    return ""


def drives():
    out = [{"label": "home", "path": HOME}]
    for t in sh("findmnt", "-rno", "TARGET").splitlines():
        if EXTRA_MOUNTS.match(t) and "\\x" not in t:
            out.append({"label": os.path.basename(t)[:10], "path": t})
        if len(out) == 4:
            break
    return out


def gpu_name():
    name = sh("nvidia-smi", "--query-gpu=name", "--format=csv,noheader").splitlines()
    if name:
        return re.sub(r"^NVIDIA (GeForce )?", "", name[0]).strip()
    # AMD/Intel: the marketing name is in brackets in lspci's description, if anywhere
    for line in sh("lspci", "-mm").splitlines():
        if '"VGA' in line or '"Display' in line or '"3D' in line:
            m = re.findall(r"\[([^\]]+)\]", line)
            return m[-1] if m else line.split('"')[5]
    return ""


def info():
    return {
        "cpu": cpu_model(),
        "threads": os.cpu_count() or 1,
        "kernel": os.uname().release,
        "iface": default_iface(),
        "disk": disk_of(HOME) or disk_of("/"),
        "drives": drives(),
        "gpu": gpu_name(),
    }


# --- live -------------------------------------------------------------------

def top(n=4):
    """Busiest processes, CPU% of the whole machine (like conky's top) and memory %."""
    total = sum(int(x) for x in Path("/proc/stat").read_text().split("\n", 1)[0].split()[1:])
    mem_total = int(re.search(r"MemTotal:\s+(\d+)", Path("/proc/meminfo").read_text()).group(1)) * 1024
    page = os.sysconf("SC_PAGE_SIZE")
    now = {}
    names = {}
    rss = {}
    for d in os.listdir("/proc"):
        if not d.isdigit():
            continue
        try:
            stat = Path(f"/proc/{d}/stat").read_text()
        except OSError:
            continue
        r = stat.rfind(")")
        f = stat[r + 2:].split()
        now[d] = int(f[11]) + int(f[12])          # utime + stime
        names[d] = stat[stat.find("(") + 1:r]
        rss[d] = int(f[21]) * page
    try:
        prev = json.loads(TOP_STATE.read_text())
    except (OSError, ValueError):
        prev = {}
    TOP_STATE.write_text(json.dumps({"total": total, "procs": now}))
    dt = total - prev.get("total", total)
    old = prev.get("procs", {})
    rows = []
    for pid, t in now.items():
        cpu = (t - old[pid]) * 100 / dt if dt > 0 and pid in old else 0.0
        rows.append((cpu, rss[pid], names[pid]))
    rows.sort(reverse=True)
    return [{"name": name, "cpu": round(cpu, 2), "mem": round(m * 100 / mem_total, 2)} for cpu, m, name in rows[:n]]


def usage(path):
    try:
        u = shutil.disk_usage(path)
        return {"used": u.used, "total": u.total, "percent": round(u.used * 100 / u.total) if u.total else 0}
    except OSError:
        return {"used": 0, "total": 0, "percent": 0}


def nvme_temps():
    temps = []
    for h in sorted(Path("/sys/class/hwmon").glob("hwmon*")):
        try:
            if (h / "name").read_text().strip() == "nvme":
                temps.append(int((h / "temp1_input").read_text()) // 1000)
        except (OSError, ValueError):
            pass
    return temps


def gpu_fan():
    out = sh("nvidia-smi", "--query-gpu=fan.speed", "--format=csv,noheader,nounits")
    if out and out.splitlines()[0].strip().isdigit():
        return out.splitlines()[0].strip()
    # amdgpu exposes the fan in hwmon as pwm1 (0-255)
    for h in Path("/sys/class/hwmon").glob("hwmon*"):
        try:
            if (h / "name").read_text().strip() == "amdgpu":
                return str(round(int((h / "pwm1").read_text()) * 100 / 255))
        except (OSError, ValueError):
            pass
    return "--"


def weather():
    """Current weather from sepia-weather's cache (written every 10 minutes by its timer)."""
    try:
        w = json.loads(WEATHER_CACHE.read_text())
    except (OSError, ValueError):
        return None
    if time.time() - w.get("updated", 0) > 3600:      # older than an hour: show it as unavailable
        return None
    return {
        "now": f"{w['label']}, {round(w['temp'])}°  ·  feels {round(w['feels'])}°",
        "high": round(w["max"]), "low": round(w["min"]), "rain": w["rain_chance"],
        "wind": f"{round(w['wind_kmh'])} km/h {COMPASS[round(w['wind_dir'] / 45) % 8]}",
        "sunrise": w["sunrise"], "sunset": w["sunset"],
    }


def live(paths):
    return {
        "top": top(),
        "drives": [usage(p) for p in paths],
        "nvme": nvme_temps(),
        "fan": gpu_fan(),
        "weather": weather(),
    }


def main():
    a = sys.argv[1:]
    if a[:1] == ["info"]:
        print(json.dumps(info()))
    elif a[:1] == ["live"]:
        print(json.dumps(live(a[1:] or [HOME])))
    else:
        print(__doc__)
        sys.exit(2)


if __name__ == "__main__":
    main()
