<p align="center">
  <img src="assets/icon-1024.png" width="160" alt="CamOps icon" />
</p>

# CamOps

**CamOps** is a macOS (Apple Silicon) desktop app for **IP camera setup, testing, and troubleshooting** on local networks.  
Built by **mbark foudda**.

It helps you find cameras on your network, test if they are online, discover the correct RTSP path, and open the live stream quickly with `ffplay` or VLC.

> For legal/authorized use only (your own cameras and networks).

## What CamOps is useful for (IP Cameras)

- Finding a camera IP when you don't know it
- Checking if the camera is online (`ping`)
- Checking if camera ports are open (`554/RTSP`, `80/HTTP`, etc.)
- Finding the correct RTSP stream path (auto-test common paths)
- Opening camera live stream quickly (`ffplay` / VLC)
- Testing camera login/RTSP URL
- Taking a snapshot from the camera stream
- Opening the camera web panel
- Debugging camera connection issues from one place

## Features

- **Network scan (LAN)**
  - Discovers devices using `nmap`, ARP table, and ping sweep
  - Shows IP / MAC / vendor / notes
  - Highlights devices with common camera ports open
- **Manual IP support**
  - Click a device from the list or type camera IP manually
  - `SET TARGET` makes the selected IP active for all actions
- **Camera/network checks**
  - Ping target (online/offline)
  - Scan common camera ports (`80, 554, 8000, 8080, 8554, 37777`, etc.)
  - Open camera web page
- **RTSP tools**
  - RTSP URL builder (user/pass/ip/port/path)
  - Common RTSP path presets (Hikvision, Dahua, Reolink, ONVIF, generic)
  - Test RTSP with `ffprobe`
  - **Auto-Find Path** (tries common RTSP paths)
  - Open live stream in `ffplay` (TCP)
  - Open live stream in VLC
  - Take snapshot with `ffmpeg`
  - Copy RTSP URL
- **Built-in terminal/log panel**
  - Color logs for scan/test/actions
  - Manual command input (`camops$`) for quick commands

## Screenshots

_Add screenshots here (recommended):_
- `docs/screenshot-main.png`
- `docs/screenshot-scan.png`

## Requirements

- macOS 13+ (Apple Silicon / M1/M2/M3/M4 recommended)
- Xcode Command Line Tools (for building from source)
- Recommended tools:
  - `ffmpeg` (includes `ffplay` and `ffprobe`)
  - `nmap`
  - `arp-scan` (optional)

Install recommended tools with Homebrew:

```bash
brew install ffmpeg nmap arp-scan
```

## Download (App)

Download the latest release `.zip` from GitHub Releases, unzip it, then open `CamOps.app`.

If macOS blocks the app (Gatekeeper / unsigned app):

```bash
xattr -cr /Applications/CamOps.app
open /Applications/CamOps.app
```

Or Right-click `CamOps.app` -> **Open** -> **Open**.

## Usage (Camera Workflow)

1. Open **CamOps**
2. Click **Scan Network** to discover devices/cameras
3. Select a device (or type camera IP manually) and press **SET TARGET**
4. Click **Scan Ports** to check camera ports (especially `554`)
5. Set username/password and RTSP path (or choose a preset)
6. Click **Auto-Find Path** or **Test RTSP**
7. Click **Open ffplay** to view the live camera stream

### Example RTSP URLs

```text
rtsp://user:pass@192.168.1.10:554/Streaming/Channels/101
rtsp://user:pass@192.168.1.10:554/cam/realmonitor?channel=1&subtype=0
```

## Build from source

### GUI App (SwiftUI)

```bash
./scripts/build-macos-app.sh
open build/CamOps.app
```

Manual build:

```bash
mkdir -p build
swiftc -O -parse-as-library -target arm64-apple-macos13.0 -o build/CamOps src/CamOpsApp.swift
```

### CLI version (Python)

A terminal menu version is also included:

```bash
python3 cli/camops.py
```

## Project structure

```text
.
├── src/
│   └── CamOpsApp.swift      # SwiftUI macOS app (main source)
├── cli/
│   └── camops.py            # CLI/menu version
├── scripts/
│   └── build-macos-app.sh   # Build CamOps.app bundle
├── assets/                  # App icon assets
├── LICENSE
└── README.md
```

## Troubleshooting

### "ffprobe not found" / "ffmpeg not found"
Install FFmpeg:

```bash
brew install ffmpeg
```

### Scan shows 0 devices
- Make sure your Mac is on the same Wi-Fi/LAN as the cameras
- Check the subnet in the app (e.g. `192.168.1.0/24`)
- Install `nmap` for better discovery:
  ```bash
  brew install nmap
  ```
- You can still enter the camera IP manually

### RTSP test fails
- Confirm camera IP/username/password
- Confirm RTSP port (usually `554`)
- Try **Auto-Find Path**
- Use TCP transport (ffplay uses TCP in this app)

## Security / Legal Notice

CamOps is intended for testing and managing cameras/networks you own or have explicit permission to access.  
Do not use it for unauthorized access.

## Author

**mbark foudda**  
FreeSilicon project
