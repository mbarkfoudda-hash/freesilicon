#!/usr/bin/env python3
"""
CamOps - IP Camera Ops Toolkit (macOS Apple Silicon + Linux)
By mbark foudda
Terminal menu tool for camera recon, testing, streaming, and capture.
No external Python dependencies (stdlib only).
"""
import json
import os
import platform
import shlex
import shutil
import subprocess
import sys
import time
from pathlib import Path

VERSION = "1.0"
AUTHOR = "mbark foudda"
IS_MAC = platform.system() == "Darwin"

# ------------------------- styling -------------------------
R = "\033[0m"
B = "\033[1m"
DIM = "\033[2m"
RED = "\033[91m"
GREEN = "\033[92m"
YELLOW = "\033[93m"
CYAN = "\033[96m"
WHITE = "\033[97m"
GRAY = "\033[90m"
BG_RED = "\033[41m"

# Big red banner (security-tool style)
BANNER = r"""
{RED}{B}   ██████╗ █████╗ ███╗   ███╗ ██████╗ ██████╗ ███████╗
  ██╔════╝██╔══██╗████╗ ████║██╔═══██╗██╔══██╗██╔════╝
  ██║     ███████║██╔████╔██║██║   ██║██████╔╝███████╗
  ██║     ██╔══██║██║╚██╔╝██║██║   ██║██╔═══╝ ╚════██║
  ╚██████╗██║  ██║██║ ╚═╝ ██║╚██████╔╝██║     ███████║
   ╚═════╝╚═╝  ╚═╝╚═╝     ╚═╝ ╚═════╝ ╚═╝     ╚══════╝{R}
{GRAY}        IP Camera Ops Toolkit  v{VER}  |  {PLAT}{R}
{DIM}                 by {AUTHOR}{R}
{DIM}   ffplay • ffmpeg • nmap • arp-scan • tcpdump • curl • onvif{R}
""".format(RED=RED, B=B, R=R, GRAY=GRAY, DIM=DIM, VER=VERSION, PLAT=("macOS Apple Silicon" if IS_MAC else "Linux/Parrot"), AUTHOR=AUTHOR)

# ------------------------- config -------------------------
CONFIG_PATH = Path.home() / ".camops" / "config.json"


def _default_iface():
    if IS_MAC:
        try:
            r = subprocess.run(["route", "-n", "get", "default"], text=True, capture_output=True, timeout=2)
            for line in (r.stdout or "").splitlines():
                line = line.strip()
                if line.startswith("interface:"):
                    return line.split(":", 1)[1].strip() or "en0"
        except Exception:
            pass
        return "en0"
    return "eth0"


DEFAULT_CFG = {
    "target": "192.168.1.10",
    "subnet": "192.168.1.0/24",
    "iface": _default_iface(),
    "user": "admin",
    "password": "admin",
    "rtsp_port": "554",
    "http_port": "80",
    "rtsp_path": "/Streaming/Channels/101",
    "out_dir": str(Path.home() / "camops_captures"),
}

CFG = dict(DEFAULT_CFG)

COMMON_RTSP_PATHS = [
    "/Streaming/Channels/101",                 # Hikvision main
    "/Streaming/Channels/102",                 # Hikvision sub
    "/Streaming/Channels/101?transportmode=unicast",
    "/cam/realmonitor?channel=1&subtype=0",    # Dahua main
    "/cam/realmonitor?channel=1&subtype=1",    # Dahua sub
    "/h264Preview_01_main",                    # Reolink-like
    "/h264Preview_01_sub",
    "/live",
    "/live/ch00_0",
    "/live/ch0",
    "/h264",
    "/h264/ch1/main/av_stream",
    "/stream1",
    "/stream2",
    "/av0_0",
    "/av0_1",
    "/videoMain",
    "/video.mp4",
    "/media/video1",
    "/onvif1",
    "/onvif2",
    "/profile1/media.smp",
    "/axis-media/media.amp",
    "/user=admin_password=tlJwpbo6_channel=1_stream=0.sdp?real_stream",  # some DVRs
]

COMMON_SNAPSHOT_PATHS = [
    "/snapshot.jpg",
    "/snapshot.cgi",
    "/cgi-bin/snapshot.cgi",
    "/ISAPI/Streaming/channels/101/picture",
    "/ISAPI/Streaming/channels/1/picture",
    "/Streaming/Channels/1/picture",
    "/image.jpg",
    "/jpg/image.jpg",
    "/webcapture.jpg?command=snap&channel=1",
    "/cgi-bin/api.cgi?cmd=Snap&channel=0&rs=wuuPhkmUCeI9WG7C&user={user}&password={password}",
    "/tmpfs/auto.jpg",
]

COMMON_PORTS = "80,81,88,443,554,8000,8080,8081,8443,8554,8899,9000,10554,34567,37777,37778,5000"


def load_config():
    global CFG
    CFG = dict(DEFAULT_CFG)
    CFG["iface"] = _default_iface()
    try:
        if CONFIG_PATH.exists():
            data = json.loads(CONFIG_PATH.read_text())
            if isinstance(data, dict):
                for k in DEFAULT_CFG:
                    if k in data and isinstance(data[k], str):
                        CFG[k] = data[k]
    except Exception:
        pass


def save_config():
    try:
        CONFIG_PATH.parent.mkdir(parents=True, exist_ok=True)
        CONFIG_PATH.write_text(json.dumps(CFG, indent=2))
        return True
    except Exception as e:
        print(f"{RED}[!] Could not save config: {e}{R}")
        return False


# ------------------------- ui helpers -------------------------
def clear():
    os.system("clear")


def pause(msg="\n[ Enter to continue ]"):
    try:
        input(f"{DIM}{msg}{R}")
    except EOFError:
        pass


def prompt(label, default=None):
    d = f" {DIM}({default}){R}" if default is not None and default != "" else ""
    try:
        val = input(f"{CYAN}{label}{d}{GREEN} > {R}").strip()
    except (EOFError, KeyboardInterrupt):
        print()
        return default if default is not None else ""
    return val if val else (default if default is not None else "")


def yn(label, default=False):
    d = "Y/n" if default else "y/N"
    v = prompt(f"{label} [{d}]", "y" if default else "n")
    return str(v).lower() in ("y", "yes", "1", "o", "oui")


def need(tool, hint=None):
    if shutil.which(tool):
        return True
    if hint:
        h = hint
    elif IS_MAC:
        h = f"brew install {tool}"
    else:
        h = f"sudo apt install {tool}"
    print(f"{RED}[!] '{tool}' ma mchitchi. Install: {h}{R}")
    return False


def has(tool):
    return shutil.which(tool) is not None


def show_cmd(cmd):
    s = " ".join(shlex.quote(x) for x in cmd) if isinstance(cmd, list) else str(cmd)
    print(f"\n{DIM}┌─[cmd]{R} {YELLOW}{s}{R}")


def run(cmd, shell=False, timeout=None):
    show_cmd(cmd)
    print(f"{DIM}└{'─'*70}{R}")
    try:
        subprocess.run(cmd, shell=shell, timeout=timeout)
    except KeyboardInterrupt:
        print(f"\n{YELLOW}[!] stopped.{R}")
    except FileNotFoundError as e:
        print(f"{RED}[!] command not found: {e}{R}")
    except subprocess.TimeoutExpired:
        print(f"{YELLOW}[!] timeout.{R}")


def run_capture(cmd, timeout=20):
    show_cmd(cmd)
    print(f"{DIM}└{'─'*70}{R}")
    try:
        r = subprocess.run(cmd, text=True, capture_output=True, timeout=timeout)
        out = (r.stdout or "") + (("\n" + r.stderr) if r.stderr else "")
        return r.returncode, out
    except FileNotFoundError as e:
        return 127, str(e)
    except subprocess.TimeoutExpired as e:
        out = ((e.stdout or "") if isinstance(e.stdout, str) else "") + ((e.stderr or "") if isinstance(e.stderr, str) else "")
        return 124, out + "\n[TIMEOUT]"


def rtsp_url(path=None):
    p = path if path is not None else CFG["rtsp_path"]
    if not p.startswith("/"):
        p = "/" + p
    return f"rtsp://{CFG['user']}:{CFG['password']}@{CFG['target']}:{CFG['rtsp_port']}{p}"


def mask_rtsp(url):
    # mask password
    import re
    return re.sub(r"(rtsp://[^:/@\s]+:)([^@/\s]+)(@)", r"\1****\3", url)


def http_base():
    return f"http://{CFG['target']}:{CFG['http_port']}"


def header(title):
    clear()
    print(BANNER)
    print(f"{RED}{B}━━━ {title} ━━━{R}\n")


def menu(title, items):
    header(title)
    for k, label in items:
        print(f"  {CYAN}[{k}]{R} {label}")
    print(f"  {CYAN}[0]{R} {DIM}Back{R}")
    return prompt("\nselect")


def ensure_out():
    Path(CFG["out_dir"]).mkdir(parents=True, exist_ok=True)
    return CFG["out_dir"]


def info_line(label, value):
    print(f"{CYAN}{label:<14}:{R} {value}")


# ------------------------- actions -------------------------
def set_target():
    header("Config / Target")
    print(f"{DIM}Khelli khawi bach tkhalli l-qima l-qadima. Config kittsajjel f {CONFIG_PATH}{R}\n")
    CFG["target"] = prompt("Target IP (camera)", CFG["target"])
    CFG["subnet"] = prompt("Subnet (CIDR)", CFG["subnet"])
    CFG["iface"] = prompt("Network interface", CFG["iface"])
    CFG["user"] = prompt("Camera user", CFG["user"])
    CFG["password"] = prompt("Camera password", CFG["password"])
    CFG["rtsp_port"] = prompt("RTSP port", CFG["rtsp_port"])
    CFG["http_port"] = prompt("HTTP port", CFG["http_port"])
    CFG["rtsp_path"] = prompt("RTSP path", CFG["rtsp_path"])
    CFG["out_dir"] = prompt("Output dir (captures)", CFG["out_dir"])
    if save_config():
        print(f"\n{GREEN}[+] Config saved.{R}")
    pause()


def pick_rtsp_path():
    header("Choose RTSP Path")
    print(f"  {CYAN}[0]{R} Manual: {CFG['rtsp_path']}")
    for i, p in enumerate(COMMON_RTSP_PATHS, 1):
        mark = f" {GREEN}<current>{R}" if p == CFG["rtsp_path"] else ""
        print(f"  {CYAN}[{i:>2}]{R} {p}{mark}")
    c = prompt("\nselect")
    if c == "0" or c == "":
        CFG["rtsp_path"] = prompt("RTSP path", CFG["rtsp_path"])
        save_config()
    else:
        try:
            idx = int(c) - 1
            if 0 <= idx < len(COMMON_RTSP_PATHS):
                CFG["rtsp_path"] = COMMON_RTSP_PATHS[idx]
                save_config()
                print(f"{GREEN}[+] Selected: {CFG['rtsp_path']}{R}")
        except ValueError:
            pass


def net_discovery():
    while True:
        c = menu("Network Discovery (find camera / devices)", [
            ("1", "Show local IP / routes / gateway"),
            ("2", "ARP / neighbor table (devices seen on LAN)"),
            ("3", "Ping target (check if online)"),
            ("4", "Ping sweep subnet (who is up)"),
            ("5", "ARP scan localnet (fast device discovery)"),
            ("6", "nmap host discovery (-sn)"),
            ("7", "Scan subnet for camera ports (80/554/8000...)"),
            ("8", "netdiscover (live ARP discovery)"),
            ("9", "Bonjour/mDNS: find RTSP/HTTP services (macOS)"),
            ("10", "Traceroute to target"),
        ])
        if c == "0":
            return
        elif c == "1":
            if IS_MAC:
                run(["bash", "-c", "echo '=== interfaces ==='; ifconfig | grep -E '^[a-z]|inet |status:'; echo; echo '=== default route ==='; route -n get default 2>/dev/null | grep -E 'gateway|interface|destination'; echo; echo '=== wifi/lan ip ==='; ipconfig getifaddr en0 2>/dev/null || true; ipconfig getifaddr en1 2>/dev/null || true"])
            else:
                run(["ip", "a"])
                run(["ip", "r"])
        elif c == "2":
            if IS_MAC:
                run(["arp", "-a"])
            else:
                run(["bash", "-c", "ip neigh 2>/dev/null; echo; arp -a 2>/dev/null || true"])
        elif c == "3":
            run(["ping", "-c", "4", CFG["target"]])
        elif c == "4":
            if need("nmap"):
                run(["nmap", "-sn", CFG["subnet"]])
        elif c == "5":
            if need("arp-scan"):
                if yn("Scan localnet (auto interface)?", True):
                    cmd = ["sudo", "arp-scan", "--localnet"]
                    if IS_MAC:
                        cmd += ["-I", CFG["iface"]]
                    run(cmd)
                else:
                    run(["sudo", "arp-scan", "-I", CFG["iface"], CFG["subnet"]])
        elif c == "6":
            if need("nmap"):
                run(["nmap", "-sn", "-PE", "-PA80,554,443", CFG["subnet"]])
        elif c == "7":
            if need("nmap"):
                run(["nmap", "--open", "-T4", "-p", COMMON_PORTS, CFG["subnet"]])
        elif c == "8":
            if need("netdiscover"):
                if IS_MAC:
                    run(["sudo", "netdiscover", "-i", CFG["iface"], "-r", CFG["subnet"]])
                else:
                    run(["sudo", "netdiscover", "-r", CFG["subnet"]])
        elif c == "9":
            if IS_MAC:
                print(f"{DIM}Browse common camera service types (Ctrl+C to stop each).{R}")
                for svc in ["_rtsp._tcp", "_http._tcp", "_onvif._tcp", "_camera._tcp"]:
                    print(f"\n{CYAN}>>> {svc}{R}")
                    run(["bash", "-c", f"timeout 4 dns-sd -B {svc} local. 2>/dev/null || dns-sd -B {svc} local. & pid=$!; sleep 4; kill $pid 2>/dev/null; wait 2>/dev/null"], shell=False)
            else:
                if need("avahi-browse"):
                    run(["bash", "-c", "timeout 5 avahi-browse -rt _rtsp._tcp 2>/dev/null; timeout 5 avahi-browse -rt _http._tcp 2>/dev/null"])
        elif c == "10":
            if IS_MAC:
                run(["traceroute", "-n", "-m", "15", CFG["target"]])
            else:
                run(["traceroute", "-n", CFG["target"]])
        else:
            print(f"{RED}Unknown option{R}")
        pause()


def port_scan():
    while True:
        c = menu("Port / Service Scan", [
            ("1", "Quick scan target (common camera ports)"),
            ("2", "Service/version scan (-sV) on camera ports"),
            ("3", "Find RTSP servers in subnet (554/8554 open)"),
            ("4", "Check one port (nc)"),
            ("5", "Check key ports (80,443,554,8000,8080,8554)"),
            ("6", "ONVIF WS-Discovery scan (UDP 3702)"),
            ("7", "Aggressive scan target (nmap -A, slow)"),
            ("8", "Custom nmap command"),
        ])
        if c == "0":
            return
        elif c == "1":
            if need("nmap"):
                run(["nmap", "-Pn", "-T4", "-p", COMMON_PORTS, CFG["target"]])
        elif c == "2":
            if need("nmap"):
                run(["nmap", "-sV", "-Pn", "-p", "80,81,443,554,8000,8080,8081,8443,8554,8899,34567,37777", CFG["target"]])
        elif c == "3":
            if need("nmap"):
                run(["nmap", "--open", "-Pn", "-p", "554,8554,10554", CFG["subnet"]])
        elif c == "4":
            port = prompt("Port", CFG["rtsp_port"])
            check_port(CFG["target"], port, verbose=True)
        elif c == "5":
            for p in ["80", "443", "554", "8000", "8080", "8554"]:
                check_port(CFG["target"], p, verbose=True)
        elif c == "6":
            if need("nmap"):
                run(["sudo", "nmap", "-sU", "-p", "3702", "--script=broadcast-wsdd-discover", CFG["subnet"]])
        elif c == "7":
            if need("nmap"):
                run(["sudo", "nmap", "-A", "-Pn", "-p", COMMON_PORTS, CFG["target"]])
        elif c == "8":
            extra = prompt("nmap args (target appended)", "-sV -Pn -p 554,80")
            run(["bash", "-c", f"nmap {extra} {shlex.quote(CFG['target'])}"])
        else:
            print(f"{RED}Unknown option{R}")
        pause()


def check_port(host, port, verbose=True):
    if IS_MAC:
        cmd = ["bash", "-c", f"nc -zv -G 3 {shlex.quote(host)} {shlex.quote(str(port))} 2>&1; echo EXIT:$?"]
    else:
        cmd = ["bash", "-c", f"nc -zv -w 3 {shlex.quote(host)} {shlex.quote(str(port))} 2>&1; echo EXIT:$?"]
    if verbose:
        run(cmd)
    else:
        r = subprocess.run(cmd, text=True, capture_output=True)
        out = (r.stdout or "") + (r.stderr or "")
        return "succeeded" in out.lower() or "open" in out.lower() or "EXIT:0" in out


def build_rtsp_menu():
    while True:
        c = menu("RTSP URL Builder / Tester", [
            ("1", "Show current RTSP URL"),
            ("2", "Pick RTSP path from common list"),
            ("3", "Set custom RTSP path"),
            ("4", "Auto-test common RTSP paths (ffprobe)  [BEST]"),
            ("5", "Test current RTSP URL (ffprobe quick)"),
            ("6", "Test current RTSP URL (ffmpeg 5s decode)"),
            ("7", "Generate URLs for all common paths (copy/paste)"),
        ])
        if c == "0":
            return
        elif c == "1":
            print(f"\n{GREEN}RTSP URL:{R} {mask_rtsp(rtsp_url())}")
            print(f"{DIM}raw:{R} {rtsp_url()}")
        elif c == "2":
            pick_rtsp_path()
            continue
        elif c == "3":
            CFG["rtsp_path"] = prompt("RTSP path", CFG["rtsp_path"])
            save_config()
            print(f"{GREEN}[+] {mask_rtsp(rtsp_url())}{R}")
        elif c == "4":
            auto_test_rtsp_paths()
        elif c == "5":
            if need("ffprobe"):
                run(["ffprobe", "-rtsp_transport", "tcp", "-v", "error", "-show_streams", "-show_format", rtsp_url()], timeout=25)
        elif c == "6":
            if need("ffmpeg"):
                run(["ffmpeg", "-hide_banner", "-rtsp_transport", "tcp", "-i", rtsp_url(), "-t", "5", "-map", "0:v:0", "-an", "-f", "null", "-"], timeout=30)
        elif c == "7":
            print()
            for p in COMMON_RTSP_PATHS:
                print(mask_rtsp(rtsp_url(p)))
        else:
            print(f"{RED}Unknown option{R}")
        pause()


def auto_test_rtsp_paths():
    if not need("ffprobe"):
        return
    header("Auto-test RTSP paths")
    print(f"{DIM}Target:{R} {CFG['target']}:{CFG['rtsp_port']}  {DIM}user:{R} {CFG['user']}")
    print(f"{DIM}Testing common paths with ffprobe (TCP, 5s timeout each)...{R}\n")
    found = []
    paths = [CFG["rtsp_path"]] + [p for p in COMMON_RTSP_PATHS if p != CFG["rtsp_path"]]
    for i, p in enumerate(paths, 1):
        url = rtsp_url(p)
        label = mask_rtsp(url)
        print(f"{CYAN}[{i:>2}/{len(paths)}]{R} testing {YELLOW}{p}{R} ... ", end="", flush=True)
        try:
            r = subprocess.run(
                ["ffprobe", "-rtsp_transport", "tcp", "-v", "error",
                 "-select_streams", "v:0", "-show_entries", "stream=codec_name,width,height",
                 "-of", "default=nw=1:nk=0", url],
                text=True, capture_output=True, timeout=8
            )
            out = (r.stdout or "") + (r.stderr or "")
            if r.returncode == 0 and ("codec_name" in out or "width" in out):
                info = " ".join([l.strip() for l in out.splitlines() if l.strip() and "=" in l])[:120]
                print(f"{GREEN}OK{R}  {DIM}{info}{R}")
                found.append((p, info))
            else:
                # sometimes ffprobe returns 0 but no stream; or errors
                err = out.strip().splitlines()[-1][:90] if out.strip() else "no stream"
                if r.returncode == 0:
                    print(f"{YELLOW}open but no video{R}  {DIM}{err}{R}")
                else:
                    print(f"{RED}fail{R}")
        except subprocess.TimeoutExpired:
            print(f"{RED}timeout{R}")
        except KeyboardInterrupt:
            print(f"\n{YELLOW}[!] stopped by user.{R}")
            break
        except Exception as e:
            print(f"{RED}error: {e}{R}")

    print(f"\n{B}Results:{R}")
    if not found:
        print(f"{RED}No working RTSP path found.{R}")
        print(f"{DIM}Tips: check IP/user/pass, try port 8554, check camera web UI for exact RTSP path, confirm RTSP is enabled.{R}")
    else:
        for p, info in found:
            print(f"  {GREEN}[FOUND]{R} {mask_rtsp(rtsp_url(p))}")
            print(f"          {DIM}{info}{R}")
        if yn("\nSet first found path as current?", True):
            CFG["rtsp_path"] = found[0][0]
            save_config()
            print(f"{GREEN}[+] current path set to {CFG['rtsp_path']}{R}")


def play_stream():
    while True:
        c = menu("View Stream (ffplay / vlc / mpv)", [
            ("1", "ffplay RTSP (TCP) - recommended"),
            ("2", "ffplay RTSP (low latency / smooth live)"),
            ("3", "ffplay RTSP (UDP test)"),
            ("4", "ffplay with custom URL"),
            ("5", "ffplay HTTP/MJPEG URL"),
            ("6", "Open in VLC"),
            ("7", "Open in mpv"),
            ("8", "GStreamer play (gst-launch)"),
            ("9", "Pick RTSP path / show URL"),
        ])
        if c == "0":
            return
        elif c == "9":
            print(f"\n{GREEN}{mask_rtsp(rtsp_url())}{R}")
            if yn("Change path?", False):
                pick_rtsp_path()
            continue
        elif c == "1":
            if need("ffplay"):
                run(["ffplay", "-rtsp_transport", "tcp", "-window_title", f"CamOps - {CFG['target']}",
                     "-loglevel", "warning", "-stats", rtsp_url()])
        elif c == "2":
            if need("ffplay"):
                run(["ffplay", "-rtsp_transport", "tcp", "-fflags", "nobuffer+flush_packets",
                     "-flags", "low_delay", "-framedrop", "-probesize", "32", "-analyzeduration", "0",
                     "-sync", "ext", "-window_title", f"CamOps LIVE - {CFG['target']}", rtsp_url()])
        elif c == "3":
            if need("ffplay"):
                run(["ffplay", "-rtsp_transport", "udp", "-window_title", f"CamOps UDP - {CFG['target']}", rtsp_url()])
        elif c == "4":
            if need("ffplay"):
                url = prompt("Full URL", rtsp_url())
                run(["ffplay", "-rtsp_transport", "tcp", "-i", url])
        elif c == "5":
            if need("ffplay"):
                url = prompt("HTTP/MJPEG URL", f"http://{CFG['user']}:{CFG['password']}@{CFG['target']}:{CFG['http_port']}/video.mjpg")
                run(["ffplay", "-window_title", f"CamOps MJPEG - {CFG['target']}", url])
        elif c == "6":
            if IS_MAC and not shutil.which("vlc") and Path("/Applications/VLC.app/Contents/MacOS/VLC").exists():
                run(["/Applications/VLC.app/Contents/MacOS/VLC", rtsp_url()])
            elif need("vlc"):
                run(["vlc", rtsp_url()])
        elif c == "7":
            if need("mpv"):
                run(["mpv", "--rtsp-transport=tcp", f"--title=CamOps {CFG['target']}", rtsp_url()])
        elif c == "8":
            tool = "gst-launch-1.0" if has("gst-launch-1.0") else "gst-launch-1.0"
            if need("gst-launch-1.0"):
                run(["bash", "-c", f"gst-launch-1.0 rtspsrc location={shlex.quote(rtsp_url())} latency=100 protocols=tcp ! decodebin ! autovideosink"])
        else:
            print(f"{RED}Unknown option{R}")
        pause()


def record_snapshot():
    while True:
        c = menu("Record / Snapshot / Probe (ffmpeg)", [
            ("1", "Probe stream info (ffprobe)"),
            ("2", "Quick connection test (ffmpeg 5s, no save)"),
            ("3", "Snapshot JPG (1 frame)"),
            ("4", "Record clip (copy codec, fast, .mp4)"),
            ("5", "Record clip (re-encode H.264, compatible)"),
            ("6", "Record segments (split every N minutes)"),
            ("7", "Take periodic snapshots (every N seconds)"),
            ("8", "Show stream FPS/codec/resolution (compact)"),
            ("9", "Open captures folder"),
        ])
        if c == "0":
            return
        out = ensure_out()
        ts = time.strftime("%Y%m%d_%H%M%S")
        if c == "1":
            if need("ffprobe"):
                run(["ffprobe", "-rtsp_transport", "tcp", "-v", "error", "-show_format", "-show_streams", rtsp_url()], timeout=25)
        elif c == "2":
            if need("ffmpeg"):
                run(["ffmpeg", "-hide_banner", "-rtsp_transport", "tcp", "-i", rtsp_url(), "-t", "5", "-f", "null", "-"], timeout=30)
        elif c == "3":
            if need("ffmpeg"):
                name = prompt("Filename", f"snapshot_{ts}.jpg")
                dest = str(Path(out) / name)
                run(["ffmpeg", "-y", "-rtsp_transport", "tcp", "-i", rtsp_url(), "-frames:v", "1", "-q:v", "2", dest], timeout=20)
                print(f"{GREEN}[+] saved: {dest}{R}")
        elif c == "4":
            if need("ffmpeg"):
                secs = prompt("Duration seconds", "60")
                name = prompt("Filename", f"record_{ts}.mp4")
                dest = str(Path(out) / name)
                run(["ffmpeg", "-y", "-rtsp_transport", "tcp", "-i", rtsp_url(), "-t", str(secs), "-c", "copy", "-movflags", "+faststart", dest], timeout=max(30, int(secs) + 20))
                print(f"{GREEN}[+] saved: {dest}{R}")
        elif c == "5":
            if need("ffmpeg"):
                secs = prompt("Duration seconds", "60")
                name = prompt("Filename", f"record_{ts}.mp4")
                dest = str(Path(out) / name)
                run(["ffmpeg", "-y", "-rtsp_transport", "tcp", "-i", rtsp_url(), "-t", str(secs),
                     "-c:v", "libx264", "-preset", "veryfast", "-crf", "23", "-c:a", "aac", dest], timeout=max(60, int(secs) * 3))
                print(f"{GREEN}[+] saved: {dest}{R}")
        elif c == "6":
            if need("ffmpeg"):
                seg = prompt("Segment seconds", "600")
                prefix = str(Path(out) / f"cam_{ts}_%03d.mp4")
                run(["ffmpeg", "-y", "-rtsp_transport", "tcp", "-i", rtsp_url(), "-c", "copy", "-f", "segment",
                     "-segment_time", str(seg), "-reset_timestamps", "1", "-strftime", "0", prefix])
                print(f"{GREEN}[+] segments saved in: {out}{R}")
        elif c == "7":
            if need("ffmpeg"):
                every = prompt("Every N seconds", "5")
                prefix = str(Path(out) / "snap_%Y%m%d_%H%M%S.jpg")
                print(f"{DIM}Ctrl+C to stop.{R}")
                run(["ffmpeg", "-y", "-rtsp_transport", "tcp", "-i", rtsp_url(), "-vf", f"fps=1/{every}", "-strftime", "1", prefix])
        elif c == "8":
            if need("ffprobe"):
                run(["ffprobe", "-rtsp_transport", "tcp", "-v", "error", "-select_streams", "v:0",
                     "-show_entries", "stream=codec_name,width,height,r_frame_rate,avg_frame_rate,bit_rate",
                     "-of", "default=nw=1", rtsp_url()], timeout=20)
        elif c == "9":
            if IS_MAC:
                run(["open", out])
            else:
                run(["bash", "-c", f"xdg-open {shlex.quote(out)} >/dev/null 2>&1 || ls -lh {shlex.quote(out)} | tail -n 40"])
        else:
            print(f"{RED}Unknown option{R}")
        pause()


def http_probe():
    while True:
        c = menu("HTTP / Web / Snapshot Probe", [
            ("1", "Open camera web page in browser"),
            ("2", "HTTP HEAD / GET (check web service)"),
            ("3", "Try common snapshot URLs (auto-download)"),
            ("4", "Download snapshot from URL"),
            ("5", "Fetch ONVIF device_service (SOAP probe)"),
            ("6", "Custom curl request"),
            ("7", "Check common HTTP ports (80,8080,8000,443)"),
        ])
        if c == "0":
            return
        base = http_base()
        auth = f"{CFG['user']}:{CFG['password']}"
        if c == "1":
            opener = "open" if IS_MAC else "xdg-open"
            run(["bash", "-c", f"{opener} {shlex.quote(base)} >/dev/null 2>&1 & echo opened {shlex.quote(base)}"])
        elif c == "2":
            run(["curl", "-I", "-m", "6", base + "/"])
            run(["curl", "-sS", "-m", "8", "-u", auth, "-o", "/dev/null", "-D", "-", base + "/"])
        elif c == "3":
            if not need("curl"):
                pause(); continue
            ensure_out()
            hit = 0
            for p in COMMON_SNAPSHOT_PATHS:
                path = p.format(user=CFG["user"], password=CFG["password"])
                url = base + path
                print(f"\n{CYAN}[*] trying {path}{R}")
                out = str(Path(CFG["out_dir"]) / ("snap_" + path.strip("/").replace("/", "_").replace("?", "_").replace("&", "_")[:80]))
                r = subprocess.run(["curl", "-s", "-m", "6", "-u", auth, "-o", out, "-w", "%{http_code}", url],
                                   text=True, capture_output=True)
                code = (r.stdout or "").strip()
                size = Path(out).stat().st_size if Path(out).exists() else 0
                if code == "200" and size > 800:
                    print(f"{GREEN}[+] HIT {code} -> {out} ({size} bytes){R}")
                    hit += 1
                else:
                    print(f"{DIM}[-] {code} ({size} bytes){R}")
                    try:
                        if Path(out).exists() and size < 800:
                            Path(out).unlink()
                    except Exception:
                        pass
            print(f"\n{B}Found:{R} {hit} snapshot endpoint(s).")
        elif c == "4":
            url = prompt("Snapshot URL", base + "/snapshot.jpg")
            ensure_out()
            name = prompt("Save as", f"snapshot_{time.strftime('%Y%m%d_%H%M%S')}.jpg")
            dest = str(Path(CFG["out_dir"]) / name)
            run(["curl", "-f", "-L", "-m", "10", "-u", auth, "-o", dest, url])
            print(f"{GREEN}[+] saved: {dest}{R}")
        elif c == "5":
            soap = """<?xml version="1.0" encoding="utf-8"?>
<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
  <s:Body xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema">
    <GetSystemDateAndTime xmlns="http://www.onvif.org/ver10/device/wsdl"/>
  </s:Body>
</s:Envelope>"""
            print(f"{DIM}Trying ONVIF GetSystemDateAndTime on common ports (80/8080/8000/8899)...{R}")
            for port in [CFG["http_port"], "80", "8080", "8000", "8899", "2020"]:
                url = f"http://{CFG['target']}:{port}/onvif/device_service"
                print(f"\n{CYAN}[*] {url}{R}")
                r = subprocess.run(["curl", "-sS", "-m", "5", "-u", auth, "-H", "Content-Type: application/soap+xml; charset=utf-8",
                                    "-d", soap, url], text=True, capture_output=True)
                body = (r.stdout or "").strip()
                err = (r.stderr or "").strip()
                if body and ("SystemDateAndTime" in body or "Envelope" in body):
                    print(f"{GREEN}[+] ONVIF response received{R}")
                    print(body[:1200])
                elif body:
                    print(f"{YELLOW}[?] Response:{R} {body[:300]}")
                else:
                    print(f"{DIM}[-] no response {err[:120]}{R}")
        elif c == "6":
            url = prompt("URL", base + "/")
            run(["curl", "-v", "-m", "10", "-u", auth, url])
        elif c == "7":
            for p in ["80", "443", "8000", "8080", "8081", "8443", "8899"]:
                check_port(CFG["target"], p, verbose=True)
        else:
            print(f"{RED}Unknown option{R}")
        pause()


def capture_traffic():
    while True:
        c = menu("Packet Capture / Debug", [
            ("1", "tcpdump: all traffic to/from target"),
            ("2", "tcpdump: RTSP traffic (port 554)"),
            ("3", "tcpdump: save pcap file"),
            ("4", "tcpdump: HTTP traffic (port 80/8080)"),
            ("5", "tshark live capture"),
            ("6", "Quick ffmpeg RTSP debug (verbose)"),
            ("7", "Check connectivity summary (ping+ports)"),
        ])
        if c == "0":
            return
        if c == "1":
            run(["sudo", "tcpdump", "-i", CFG["iface"], "host", CFG["target"], "-nn", "-vv"])
        elif c == "2":
            run(["sudo", "tcpdump", "-i", CFG["iface"], "host", CFG["target"], "and", "tcp", "port", str(CFG["rtsp_port"]), "-nn", "-A"])
        elif c == "3":
            ensure_out()
            name = prompt("pcap filename", f"cam_{time.strftime('%Y%m%d_%H%M%S')}.pcap")
            dest = str(Path(CFG["out_dir"]) / name)
            print(f"{DIM}Ctrl+C to stop capture.{R}")
            run(["sudo", "tcpdump", "-i", CFG["iface"], "host", CFG["target"], "-nn", "-w", dest])
            print(f"{GREEN}[+] saved: {dest}{R}")
        elif c == "4":
            run(["sudo", "tcpdump", "-i", CFG["iface"], "host", CFG["target"], "and", "tcp", "port", "80", "-nn", "-vv"])
        elif c == "5":
            if need("tshark"):
                run(["sudo", "tshark", "-i", CFG["iface"], "-f", f"host {CFG['target']}"])
        elif c == "6":
            if need("ffmpeg"):
                run(["ffmpeg", "-v", "debug", "-rtsp_transport", "tcp", "-i", rtsp_url(), "-t", "3", "-f", "null", "-"], timeout=40)
        elif c == "7":
            connectivity_summary()
        else:
            print(f"{RED}Unknown option{R}")
        pause()


def connectivity_summary():
    header("Connectivity Summary")
    print(f"{DIM}Checking target {CFG['target']} ...{R}\n")
    # ping
    print(f"{CYAN}[*] Ping:{R}")
    r = subprocess.run(["ping", "-c", "2", "-W", "2" if not IS_MAC else "2000", CFG["target"]], text=True, capture_output=True)
    if r.returncode == 0:
        # extract summary line
        lines = (r.stdout or "").strip().splitlines()
        last = lines[-1] if lines else "ok"
        print(f"  {GREEN}UP{R}  {DIM}{last}{R}")
    else:
        print(f"  {RED}NO PING RESPONSE{R} (may still be up if ICMP blocked)")
    # ports
    print(f"\n{CYAN}[*] Ports:{R}")
    for p in ["80", "443", "554", "8000", "8080", "8554", "8899"]:
        ok = False
        try:
            if IS_MAC:
                rr = subprocess.run(["nc", "-zv", "-G", "2", CFG["target"], p], text=True, capture_output=True, timeout=4)
            else:
                rr = subprocess.run(["nc", "-zv", "-w", "2", CFG["target"], p], text=True, capture_output=True, timeout=4)
            out = (rr.stdout or "") + (rr.stderr or "")
            ok = rr.returncode == 0 or "succeeded" in out.lower() or "open" in out.lower()
        except Exception:
            ok = False
        mark = f"{GREEN}OPEN{R}" if ok else f"{DIM}closed{R}"
        print(f"  port {p:<6} {mark}")
    # http
    print(f"\n{CYAN}[*] HTTP:{R}")
    try:
        rr = subprocess.run(["curl", "-sS", "-m", "4", "-o", "/dev/null", "-w", "%{http_code}", http_base() + "/"], text=True, capture_output=True, timeout=6)
        code = (rr.stdout or "").strip()
        print(f"  {http_base()}/  -> HTTP {code}")
    except Exception as e:
        print(f"  {RED}error: {e}{R}")
    print(f"\n{DIM}Tip: if port 554 is OPEN, try menu [3] or [4] to test RTSP paths.{R}")


def install_tools():
    header("Install Tools")
    if IS_MAC:
        pkgs = ["ffmpeg", "nmap", "arp-scan", "tcpdump", "wireshark", "curl", "wget", "mpv", "gst-plugins-good", "gst-plugins-bad", "gst-libav", "gstreamer"]
        casks = ["vlc"]
        print(f"{DIM}Homebrew packages:{R} {' '.join(pkgs)}")
        print(f"{DIM}Homebrew casks   :{R} {' '.join(casks)}\n")
        print(f"{DIM}Note: python3 is usually already installed on macOS.{R}\n")
        if not shutil.which("brew"):
            print(f"{RED}[!] Homebrew ma mchitch.{R}")
            print(f"\n{YELLOW}Install Homebrew:{R}")
            print('/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"')
            pause()
            return
        if yn("Run brew install now?", False):
            run(["brew", "install"] + pkgs)
            run(["brew", "install", "--cask"] + casks)
        else:
            print(f"\n{YELLOW}brew install {' '.join(pkgs)}{R}")
            print(f"{YELLOW}brew install --cask {' '.join(casks)}{R}")
    else:
        pkgs = ["ffmpeg", "vlc", "mpv", "nmap", "arp-scan", "netdiscover", "tcpdump", "wireshark",
                "netcat-openbsd", "curl", "wget", "iproute2", "net-tools", "gstreamer1.0-tools",
                "gstreamer1.0-plugins-good", "gstreamer1.0-plugins-bad", "gstreamer1.0-libav", "tshark",
                "avahi-utils", "dnsutils"]
        print(f"{DIM}Packages:{R} {' '.join(pkgs)}\n")
        if yn("Run apt install now?", False):
            run(["sudo", "apt", "update"])
            run(["sudo", "apt", "install", "-y"] + pkgs)
        else:
            print(f"\n{YELLOW}sudo apt update && sudo apt install -y {' '.join(pkgs)}{R}")
    pause()


def show_status():
    header("Status / Environment")
    info_line("Platform", f"{'macOS Apple Silicon' if IS_MAC else platform.system()} ({platform.machine()})")
    info_line("Target", CFG["target"])
    info_line("Subnet", CFG["subnet"])
    info_line("Interface", CFG["iface"])
    info_line("RTSP URL", mask_rtsp(rtsp_url()))
    info_line("HTTP URL", http_base() + "/")
    info_line("Output dir", CFG["out_dir"])
    info_line("Config", str(CONFIG_PATH))
    print(f"\n{CYAN}Tools:{R}")
    tools = ["ffplay", "ffmpeg", "ffprobe", "nmap", "arp-scan", "netdiscover", "tcpdump", "tshark",
             "curl", "nc", "ping", "vlc", "mpv", "gst-launch-1.0", "dns-sd", "avahi-browse"]
    for t in tools:
        ok = has(t)
        if not ok and t == "vlc" and IS_MAC and Path("/Applications/VLC.app/Contents/MacOS/VLC").exists():
            ok = True
        mark = f"{GREEN}OK{R}" if ok else f"{RED}missing{R}"
        print(f"  {t:<16} {mark}")
    pause()


def quick_actions():
    """Small quick menu shown from main as hints; real quick actions."""
    while True:
        c = menu("Quick Actions (fast camera checks)", [
            ("1", "Ping target (is camera on network?)"),
            ("2", "Check RTSP port 554"),
            ("3", "Connectivity summary (ping + ports + http)"),
            ("4", "Auto-test common RTSP paths (find working URL)"),
            ("5", "Open RTSP in ffplay now (TCP)"),
            ("6", "Take snapshot now (ffmpeg)"),
        ])
        if c == "0":
            return
        elif c == "1":
            run(["ping", "-c", "4", CFG["target"]])
        elif c == "2":
            check_port(CFG["target"], CFG["rtsp_port"], verbose=True)
        elif c == "3":
            connectivity_summary()
        elif c == "4":
            auto_test_rtsp_paths()
        elif c == "5":
            if need("ffplay"):
                run(["ffplay", "-rtsp_transport", "tcp", "-window_title", f"CamOps - {CFG['target']}", rtsp_url()])
        elif c == "6":
            if need("ffmpeg"):
                ensure_out()
                dest = str(Path(CFG["out_dir"]) / f"snapshot_{time.strftime('%Y%m%d_%H%M%S')}.jpg")
                run(["ffmpeg", "-y", "-rtsp_transport", "tcp", "-i", rtsp_url(), "-frames:v", "1", "-q:v", "2", dest], timeout=20)
                print(f"{GREEN}[+] saved: {dest}{R}")
        else:
            print(f"{RED}Unknown option{R}")
        pause()


# ------------------------- main -------------------------
def main():
    load_config()
    # ensure output dir exists lazily
    while True:
        header("Main Menu")
        print(f"  {DIM}target:{R} {GREEN}{CFG['target']}{R}  {DIM}subnet:{R} {GREEN}{CFG['subnet']}{R}  {DIM}iface:{R} {GREEN}{CFG['iface']}{R}")
        print(f"  {DIM}rtsp  :{R} {GREEN}{mask_rtsp(rtsp_url())}{R}\n")
        items = [
            ("1", "Quick Actions            (ping / test / open fast)"),
            ("2", "Network Discovery        (find devices & camera IP)"),
            ("3", "Port / Service Scan      (nmap, RTSP/ONVIF ports)"),
            ("4", "RTSP URL Builder/Test    (auto-find working path)"),
            ("5", "View Stream              (ffplay / vlc / mpv)"),
            ("6", "Record / Snapshot        (ffmpeg / ffprobe)"),
            ("7", "HTTP / Web / Snapshot    (curl, browser, ONVIF probe)"),
            ("8", "Packet Capture / Debug   (tcpdump / tshark / verbose)"),
            ("9", "Config / Target          (IP, user, pass, save)"),
            ("10","Status / Check tools"),
            ("11","Install tools            (brew / apt)"),
        ]
        for k, label in items:
            print(f"  {CYAN}[{k}]{R} {label}")
        print(f"  {CYAN}[0]{R} {DIM}Exit{R}")
        c = prompt("\ncamops")
        if c == "0" or c.lower() in ("q", "quit", "exit"):
            print(f"{GREEN}bye. — {AUTHOR}{R}")
            return
        elif c == "1":
            quick_actions()
        elif c == "2":
            net_discovery()
        elif c == "3":
            port_scan()
        elif c == "4":
            build_rtsp_menu()
        elif c == "5":
            play_stream()
        elif c == "6":
            record_snapshot()
        elif c == "7":
            http_probe()
        elif c == "8":
            capture_traffic()
        elif c == "9":
            set_target()
        elif c == "10":
            show_status()
        elif c == "11":
            install_tools()
        else:
            print(f"{RED}Unknown option{R}")
            pause()


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print(f"\n{GREEN}bye. — {AUTHOR}{R}")
        sys.exit(0)
