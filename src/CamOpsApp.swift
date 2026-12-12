import SwiftUI
import AppKit
import Foundation

// MARK: - Models
struct Device: Identifiable, Hashable {
    let id = UUID()
    var ip: String
    var mac: String = ""
    var vendor: String = ""
    var openPorts: [Int] = []
    var note: String = ""
    var isCameraLikely: Bool {
        let camPorts = [80,81,443,554,8000,8080,8081,8443,8554,8899,9000,10554,34567,37777]
        return !openPorts.filter { camPorts.contains($0) }.isEmpty
    }
}

struct RTSPPreset: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let path: String
}

let RTSP_PRESETS: [RTSPPreset] = [
    .init(name: "Hikvision Main", path: "/Streaming/Channels/101"),
    .init(name: "Hikvision Sub", path: "/Streaming/Channels/102"),
    .init(name: "Dahua Main", path: "/cam/realmonitor?channel=1&subtype=0"),
    .init(name: "Dahua Sub", path: "/cam/realmonitor?channel=1&subtype=1"),
    .init(name: "Reolink Main", path: "/h264Preview_01_main"),
    .init(name: "Reolink Sub", path: "/h264Preview_01_sub"),
    .init(name: "Generic /live", path: "/live"),
    .init(name: "Generic /stream1", path: "/stream1"),
    .init(name: "Generic /h264", path: "/h264"),
    .init(name: "ONVIF /onvif1", path: "/onvif1"),
    .init(name: "Axis MJPEG", path: "/axis-media/media.amp"),
    .init(name: "Mobotix", path: "/control/faststream.jpg?stream=full"),
]

let CAMERA_PORTS = [80, 81, 443, 554, 2020, 8000, 8080, 8081, 8443, 8554, 8899, 9000, 10554, 34567, 37777]
let QUICK_PORTS  = [80, 443, 554, 8000, 8080, 8554, 8899, 37777]

// MARK: - Shell
struct CmdResult { let code: Int32; let out: String }

func runCmd(_ launch: String, _ args: [String], timeout: TimeInterval = 20) -> CmdResult {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: launch)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    do { try p.run() } catch {
        let p2 = Process()
        p2.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p2.arguments = [launch] + args
        let pipe2 = Pipe(); p2.standardOutput = pipe2; p2.standardError = pipe2
        do {
            try p2.run()
            let sem = DispatchSemaphore(value: 0)
            DispatchQueue.global().async { p2.waitUntilExit(); sem.signal() }
            _ = sem.wait(timeout: .now() + timeout)
            if p2.isRunning { p2.terminate() }
            let data = pipe2.fileHandleForReading.readDataToEndOfFile()
            return CmdResult(code: p2.terminationStatus, out: String(data: data, encoding: .utf8) ?? String(describing: error))
        } catch {
            return CmdResult(code: 127, out: "error: \(error.localizedDescription)")
        }
    }
    let sem = DispatchSemaphore(value: 0)
    DispatchQueue.global().async { p.waitUntilExit(); sem.signal() }
    _ = sem.wait(timeout: .now() + timeout)
    if p.isRunning { p.terminate() }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    return CmdResult(code: p.terminationStatus, out: String(data: data, encoding: .utf8) ?? "")
}

func runShell(_ command: String, timeout: TimeInterval = 25) -> CmdResult {
    runCmd("/bin/zsh", ["-lc", command], timeout: timeout)
}

func shellEscape(_ s: String) -> String {
    if s.isEmpty { return "''" }
    if s.range(of: "^[A-Za-z0-9_./:=+@,-]+$", options: .regularExpression) != nil { return s }
    return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

func which(_ name: String) -> String? {
    let candidates = ["/opt/homebrew/bin/\(name)", "/usr/local/bin/\(name)", "/usr/bin/\(name)", "/bin/\(name)", "/opt/local/bin/\(name)", "/sbin/\(name)", "/usr/sbin/\(name)"]
    for c in candidates { if FileManager.default.isExecutableFile(atPath: c) { return c } }
    let r = runShell("command -v \(shellEscape(name)) 2>/dev/null", timeout: 3)
    let path = r.out.trimmingCharacters(in: .whitespacesAndNewlines)
    if let first = path.split(separator: "\n").first.map(String.init), FileManager.default.isExecutableFile(atPath: first) { return first }
    return nil
}

// MARK: - Network
func getDefaultInterface() -> String {
    let r = runCmd("/sbin/route", ["-n", "get", "default"], timeout: 3)
    for line in r.out.split(separator: "\n") {
        let s = line.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("interface:") { return s.replacingOccurrences(of: "interface:", with: "").trimmingCharacters(in: .whitespaces) }
    }
    return "en0"
}

func getLocalIP(iface: String) -> String {
    let r = runCmd("/usr/sbin/ipconfig", ["getifaddr", iface], timeout: 2)
    let ip = r.out.trimmingCharacters(in: .whitespacesAndNewlines)
    if !ip.isEmpty { return ip }
    let r2 = runShell("ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || true", timeout: 2)
    return r2.out.trimmingCharacters(in: .whitespacesAndNewlines)
}

func guessSubnet(from ip: String) -> String {
    let parts = ip.split(separator: ".")
    if parts.count == 4 { return "\(parts[0]).\(parts[1]).\(parts[2]).0/24" }
    return "192.168.1.0/24"
}

func subnetBase24(_ subnet: String) -> String? {
    let head = subnet.split(separator: "/").first.map(String.init) ?? subnet
    let parts = head.split(separator: ".").map(String.init)
    if parts.count == 4 { return parts[0...2].joined(separator: ".") }
    return nil
}

func ipToUInt(_ ip: String) -> UInt64 {
    let p = ip.split(separator: ".").compactMap { UInt64($0) }
    if p.count == 4 { return (p[0]<<24)|(p[1]<<16)|(p[2]<<8)|p[3] }
    return UInt64.max
}

func isValidIPv4(_ ip: String) -> Bool {
    let p = ip.split(separator: ".")
    guard p.count == 4 else { return false }
    return p.allSatisfy { if let n = Int($0) { return n >= 0 && n <= 255 } else { return false } }
}

func normalizeMAC(_ raw: String) -> String {
    let parts = raw.split(separator: ":").map(String.init)
    guard parts.count == 6 else { return raw }
    return parts.map { p in p.count == 1 ? "0"+p.lowercased() : p.lowercased() }.joined(separator: ":")
}

func parseARPTable(_ text: String) -> [(ip:String, mac:String)] {
    var out: [(String,String)] = []
    for line in text.split(separator: "\n") {
        let s = String(line)
        guard let ipRange = s.range(of: "(\\d+\\.\\d+\\.\\d+\\.\\d+)", options: .regularExpression) else { continue }
        let ip = String(s[ipRange])
        var mac = ""
        // macOS: at aa:b:cc:d:ee:f on en0 ...
        if let macRange = s.range(of: "\\bat\\s+([0-9a-fA-F]{1,2}(:[0-9a-fA-F]{1,2}){5})\\b", options: .regularExpression) {
            let m = String(s[macRange]).replacingOccurrences(of: "at ", with: "").trimmingCharacters(in: .whitespaces)
            mac = normalizeMAC(m)
        } else if let macRange = s.range(of: "([0-9a-fA-F]{1,2}(:[0-9a-fA-F]{1,2}){5})", options: .regularExpression) {
            mac = normalizeMAC(String(s[macRange]))
        }
        if mac == "(incomplete)" || mac == "ff:ff:ff:ff:ff:ff" || mac.contains("incomplete") { mac = "" }
        out.append((ip, mac))
    }
    return out
}

func parseNmapScan(_ text: String) -> [(ip:String, mac:String, vendor:String)] {
    var out: [(String,String,String)] = []
    var currentIP = ""
    var currentMAC = ""
    var currentVendor = ""
    func flush() {
        if !currentIP.isEmpty { out.append((currentIP, currentMAC, currentVendor)) }
        currentIP = ""; currentMAC = ""; currentVendor = ""
    }
    for line in text.split(separator: "\n") {
        let s = String(line)
        if s.contains("Nmap scan report for") {
            flush()
            if let r = s.range(of: "(\\d+\\.\\d+\\.\\d+\\.\\d+)", options: .regularExpression) {
                currentIP = String(s[r])
            }
        } else if s.contains("MAC Address:") {
            if let r = s.range(of: "([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}", options: .regularExpression) {
                currentMAC = String(s[r])
            }
            if let paren = s.range(of: "\\(([^)]+)\\)\\s*$", options: .regularExpression) {
                var v = String(s[paren])
                v = v.trimmingCharacters(in: CharacterSet(charactersIn: "()"))
                currentVendor = v
            }
        } else if currentIP.isEmpty {
            // fallback: any line containing an IPv4 (some nmap formats)
            if s.lowercased().contains("scan report") {
                if let r = s.range(of: "(\\d+\\.\\d+\\.\\d+\\.\\d+)", options: .regularExpression) {
                    flush(); currentIP = String(s[r])
                }
            }
        }
    }
    flush()
    return out
}

func pingHost(_ ip: String) -> (Bool, String) {
    let r = runCmd("/sbin/ping", ["-c", "1", "-W", "1000", ip], timeout: 4)
    let ok = r.code == 0
    let line = r.out.split(separator: "\n").first(where: { $0.contains("bytes from") || $0.contains("time=") }).map(String.init) ?? (ok ? "reply received" : "no reply")
    return (ok, line)
}

func checkPort(host: String, port: Int, timeoutSec: Int = 1) -> Bool {
    let r = runShell("nc -z -G \(timeoutSec) \(shellEscape(host)) \(port) >/dev/null 2>&1; echo $?", timeout: TimeInterval(timeoutSec + 2))
    let last = r.out.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").last.map(String.init) ?? ""
    return last == "0"
}

func probeRTSP(ip: String, port: Int, user: String, pass: String, path: String) -> (Bool, String) {
    guard let ffprobe = which("ffprobe") else { return (false, "ffprobe not found (install ffmpeg: brew install ffmpeg)") }
    let url = "rtsp://\(user):\(pass)@\(ip):\(port)\(path)"
    let r = runCmd(ffprobe, ["-rtsp_transport", "tcp", "-v", "error", "-select_streams", "v:0",
                              "-show_entries", "stream=codec_name,width,height,avg_frame_rate", "-of", "default=nw=1", url], timeout: 10)
    let out = r.out.trimmingCharacters(in: .whitespacesAndNewlines)
    let ok = r.code == 0 && (out.contains("codec_name") || out.contains("width"))
    if ok { return (true, out) }
    let err = out.isEmpty ? "no response / failed (code \(r.code))" : out
    return (false, err)
}

// MARK: - ViewModel
class CamVM: ObservableObject {
    @Published var iface: String = getDefaultInterface()
    @Published var localIP: String = ""
    @Published var subnet: String = "192.168.1.0/24"
    @Published var targetIP: String = ""
    @Published var manualIP: String = ""
    @Published var username: String = "admin"
    @Published var password: String = ""
    @Published var rtspPort: String = "554"
    @Published var httpPort: String = "80"
    @Published var rtspPath: String = "/Streaming/Channels/101"
    @Published var selectedPreset: RTSPPreset? = RTSP_PRESETS.first

    @Published var devices: [Device] = []
    @Published var selectedDeviceID: Device.ID? = nil
    @Published var logLines: [String] = ["[ready] CamOps 1.1 — by mbark foudda", "[info] Select a device or enter IP manually, then use actions."]
    @Published var isScanning = false
    @Published var isWorking = false
    @Published var status: String = "Ready"
    @Published var pingResult: String = "-"
    @Published var nmapAvailable: Bool = false
    @Published var ffmpegAvailable: Bool = false
    @Published var cmdInput: String = ""


    init() {
        let ip = getLocalIP(iface: iface)
        localIP = ip
        if !ip.isEmpty { subnet = guessSubnet(from: ip) }
        nmapAvailable = which("nmap") != nil
        ffmpegAvailable = which("ffmpeg") != nil
        log("[env] iface=\(iface) localIP=\(ip.isEmpty ? "?" : ip) subnet=\(subnet)")
        log("[env] nmap=\(nmapAvailable ? "yes" : "no") ffmpeg=\(ffmpegAvailable ? "yes" : "no") ffprobe=\(which("ffprobe") != nil ? "yes" : "no") ffplay=\(which("ffplay") != nil ? "yes" : "no") arp-scan=\(which("arp-scan") != nil ? "yes" : "no")")
        if !nmapAvailable { log("[tip] Install nmap for best scan: brew install nmap") }
    }

    func log(_ s: String) {
        let ts = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        DispatchQueue.main.async {
            self.logLines.append("[\(ts)] \(s)")
            if self.logLines.count > 800 { self.logLines.removeFirst(self.logLines.count - 800) }
        }
    }
    func setStatus(_ s: String) { DispatchQueue.main.async { self.status = s } }

    func selectIP(_ ip: String) {
        DispatchQueue.main.async {
            self.targetIP = ip
            self.manualIP = ip
            if let d = self.devices.first(where: { $0.ip == ip }) { self.selectedDeviceID = d.id }
        }
        log("[select] target = \(ip)")
    }

    func refreshNetworkInfo() {
        isWorking = true; setStatus("Refreshing network info...")
        DispatchQueue.global().async {
            let iface = getDefaultInterface()
            let ip = getLocalIP(iface: iface)
            let sub = ip.isEmpty ? self.subnet : guessSubnet(from: ip)
            let gw = runShell("route -n get default 2>/dev/null | awk '/gateway:/{print $2}'", timeout: 3).out.trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async {
                self.iface = iface; self.localIP = ip; self.subnet = sub
                self.nmapAvailable = which("nmap") != nil
                self.ffmpegAvailable = which("ffmpeg") != nil
                self.isWorking = false; self.status = "Ready"
            }
            self.log("[net] iface=\(iface) ip=\(ip) subnet=\(sub) gw=\(gw)")
        }
    }

    func mergeDevices(_ incoming: [Device]) {
        var map: [String: Device] = [:]
        for d in devices { map[d.ip] = d }
        for d in incoming {
            if var ex = map[d.ip] {
                if ex.mac.isEmpty { ex.mac = d.mac }
                if ex.vendor.isEmpty || ex.vendor == "ARP table" { ex.vendor = d.vendor }
                if !d.note.isEmpty { ex.note = d.note }
                if !d.openPorts.isEmpty { ex.openPorts = d.openPorts }
                map[d.ip] = ex
            } else { map[d.ip] = d }
        }
        let list = map.values.sorted { ipToUInt($0.ip) < ipToUInt($1.ip) }
        DispatchQueue.main.async { self.devices = list; self.status = "Found \(list.count) device(s)" }
    }

    func scanNetwork() {
        isScanning = true; setStatus("Scanning network...")
        log("[scan] ===== NETWORK SCAN START =====")
        log("[scan] subnet=\(subnet) iface=\(iface) localIP=\(localIP)")
        DispatchQueue.global().async {
            var found: [Device] = []
            var used: [String] = []

            // A) nmap host discovery (best)
            if let nmap = which("nmap") {
                self.setStatus("nmap scanning \(self.subnet)...")
                self.log("[scan] running: nmap -sn -n \(self.subnet)")
                let r = runCmd(nmap, ["-sn", "-n", self.subnet], timeout: 90)
                let hosts = parseNmapScan(r.out)
                self.log("[scan] nmap host-discovery: \(hosts.count) host(s)")
                for item in hosts { if isValidIPv4(item.ip) { found.append(Device(ip: item.ip, mac: item.mac, vendor: item.vendor.isEmpty ? "nmap" : item.vendor)) } }
                if hosts.isEmpty {
                    let tail = r.out.split(separator: "\n").suffix(6).joined(separator: "\n")
                    if !tail.isEmpty { self.log("[debug] nmap tail:\n\(tail)") }
                }

                self.setStatus("nmap probing camera ports...")
                self.log("[scan] running: nmap -Pn -n -p 80,443,554,8000,8080,8554,37777 --open -T4 --max-retries 1 \(self.subnet)")
                let r2 = runCmd(nmap, ["-Pn", "-n", "-p", "80,443,554,8000,8080,8554,37777", "--open", "-T4", "--max-retries", "1", self.subnet], timeout: 120)
                let hosts2 = parseNmapScan(r2.out)
                self.log("[scan] nmap port-probe: \(hosts2.count) host(s)")
                for item in hosts2 { if isValidIPv4(item.ip) { found.append(Device(ip: item.ip, mac: item.mac, vendor: item.vendor.isEmpty ? "nmap" : item.vendor, note: "camera port open")) } }
                var currentIP = ""
                for line in r2.out.split(separator: "\n") {
                    let s = String(line)
                    if s.contains("Nmap scan report for"), let rr = s.range(of: "(\\d+\\.\\d+\\.\\d+\\.\\d+)", options: .regularExpression) {
                        currentIP = String(s[rr])
                    } else if s.contains("/tcp") && s.contains("open"), !currentIP.isEmpty {
                        if let p = Int(s.split(separator: "/").first ?? ""), let idx = found.lastIndex(where: { $0.ip == currentIP }) {
                            if !found[idx].openPorts.contains(p) { found[idx].openPorts.append(p); found[idx].note = "open: " + found[idx].openPorts.sorted().map(String.init).joined(separator: ",") }
                        }
                    }
                }
                used.append("nmap")
            } else {
                self.log("[tip] nmap not found. Install: brew install nmap")
            }

            // B) ping sweep to populate ARP
            if let base = subnetBase24(self.subnet) {
                self.setStatus("Ping sweep \(base).1-254 ...")
                self.log("[scan] ping sweep \(base).1-254")
                _ = runShell("for i in {1..254}; do /sbin/ping -c 1 -t 1 \(base).$i >/dev/null 2>&1 & done; wait; echo done", timeout: 35)
                used.append("ping-sweep")
            }

            // C) ARP table
            let arp = runCmd("/usr/sbin/arp", ["-an"], timeout: 6)
            let arpItems = parseARPTable(arp.out)
            self.log("[scan] arp entries parsed: \(arpItems.count)")
            for item in arpItems {
                if isValidIPv4(item.ip) && !item.ip.hasPrefix("224.") && item.ip != "255.255.255.255" && item.ip != "0.0.0.0" {
                    found.append(Device(ip: item.ip, mac: item.mac, vendor: "ARP"))
                }
            }
            if !arpItems.isEmpty { used.append("arp") }

            // D) arp-scan
            if let arps = which("arp-scan") {
                self.setStatus("arp-scan...")
                self.log("[scan] arp-scan \(self.subnet) -I \(self.iface)")
                let r = runShell("\(shellEscape(arps)) -I \(shellEscape(self.iface)) \(shellEscape(self.subnet)) 2>&1 || true", timeout: 30)
                for line in r.out.split(separator: "\n") {
                    let s = String(line)
                    guard let ipRange = s.range(of: "^(\\d+\\.\\d+\\.\\d+\\.\\d+)", options: .regularExpression) else { continue }
                    let ip = String(s[ipRange])
                    let cols = s.split(separator: "\t").map(String.init)
                    let mac = cols.count >= 2 ? normalizeMAC(cols[1].trimmingCharacters(in: .whitespaces)) : ""
                    let vendor = cols.count >= 3 ? cols[2].trimmingCharacters(in: .whitespaces) : "arp-scan"
                    found.append(Device(ip: ip, mac: mac, vendor: vendor))
                }
                used.append("arp-scan")
            }

            // merge
            var map: [String: Device] = [:]
            for d in found {
                guard isValidIPv4(d.ip), !d.ip.hasPrefix("224."), d.ip != "255.255.255.255", d.ip != "0.0.0.0" else { continue }
                if var ex = map[d.ip] {
                    if ex.mac.isEmpty { ex.mac = d.mac }
                    if (ex.vendor.isEmpty || ex.vendor == "ARP" || ex.vendor == "nmap") && !d.vendor.isEmpty && d.vendor != "ARP" && d.vendor != "nmap" { ex.vendor = d.vendor }
                    if ex.note.isEmpty { ex.note = d.note }
                    for p in d.openPorts { if !ex.openPorts.contains(p) { ex.openPorts.append(p) } }
                    if !ex.openPorts.isEmpty { ex.note = "open: " + ex.openPorts.sorted().map(String.init).joined(separator: ",") }
                    map[d.ip] = ex
                } else {
                    var nd = d
                    if nd.ip == self.localIP { nd.note = "this Mac"; if nd.vendor.isEmpty { nd.vendor = "local" } }
                    map[d.ip] = nd
                }
            }
            if !self.localIP.isEmpty && map[self.localIP] == nil {
                map[self.localIP] = Device(ip: self.localIP, mac: "", vendor: "local", note: "this Mac")
            }
            let gw = runShell("route -n get default 2>/dev/null | awk '/gateway:/{print $2}'", timeout: 2).out.trimmingCharacters(in: .whitespacesAndNewlines)
            if isValidIPv4(gw) {
                if var ex = map[gw] { if ex.note.isEmpty { ex.note = "router/gateway" }; map[gw] = ex }
                else { map[gw] = Device(ip: gw, mac: "", vendor: "gateway", note: "router/gateway") }
            }

            let list = map.values.sorted { ipToUInt($0.ip) < ipToUInt($1.ip) }
            DispatchQueue.main.async {
                self.devices = list
                self.isScanning = false
                self.status = "Found \(list.count) device(s)"
            }
            self.log("[scan] ===== DONE: \(list.count) device(s) | sources: \(used.joined(separator: ", ")) =====")
            if list.isEmpty {
                self.log("[tip] No devices found. Check Wi-Fi/subnet. Try: brew install nmap")
                self.log("[tip] You can still type camera IP manually and press SET TARGET.")
                let raw = arp.out.trimmingCharacters(in: .whitespacesAndNewlines)
                if !raw.isEmpty { self.log("[debug] arp -an:\n\(raw)") }
            } else {
                for d in list { self.log("  • \(d.ip)  \(d.mac.isEmpty ? "-" : d.mac)  \(d.vendor)  \(d.note)") }
            }
        }
    }

    func scanSelectedPorts() {
        let ip = targetIP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidIPv4(ip) else { log("[err] set a valid target IP first"); return }
        isWorking = true; setStatus("Scanning ports on \(ip)...")
        log("[ports] scanning camera ports on \(ip)")
        DispatchQueue.global().async {
            var open: [Int] = []
            if let nmap = which("nmap") {
                let ports = CAMERA_PORTS.map(String.init).joined(separator: ",")
                let r = runCmd(nmap, ["-Pn", "-n", "-T4", "-p", ports, ip], timeout: 45)
                for line in r.out.split(separator: "\n") {
                    let s = String(line)
                    if s.contains("/tcp") && s.contains("open") {
                        if let p = Int(s.split(separator: "/").first ?? "") { open.append(p) }
                    }
                }
                self.log("[ports] nmap result: \(open.map(String.init).joined(separator: ","))")
            } else {
                for p in CAMERA_PORTS { if checkPort(host: ip, port: p) { open.append(p) } }
                self.log("[ports] nc result: \(open.map(String.init).joined(separator: ","))")
            }
            DispatchQueue.main.async {
                if let idx = self.devices.firstIndex(where: { $0.ip == ip }) {
                    self.devices[idx].openPorts = open
                    self.devices[idx].note = open.isEmpty ? "no common camera ports" : "open: " + open.map(String.init).joined(separator: ",")
                }
                self.isWorking = false
                self.status = open.isEmpty ? "No common camera ports open" : "Open: \(open.map(String.init).joined(separator: ","))"
            }
        }
    }

    func scanAllDevicesPorts() {
        guard !devices.isEmpty else { log("[err] scan network first"); return }
        isWorking = true; setStatus("Scanning ports on all devices...")
        let snapshot = devices
        DispatchQueue.global().async {
            var updated: [Device] = []
            for var d in snapshot {
                var open: [Int] = []
                // fast quick check
                for p in QUICK_PORTS { if checkPort(host: d.ip, port: p, timeoutSec: 1) { open.append(p) } }
                d.openPorts = open
                if !open.isEmpty { d.note = "open: " + open.map(String.init).joined(separator: ",") }
                updated.append(d)
                if !open.isEmpty { self.log("[cam?] \(d.ip) open: \(open.map(String.init).joined(separator: ","))") }
            }
            updated.sort { a, b in
                let ca = a.isCameraLikely ? 0 : 1
                let cb = b.isCameraLikely ? 0 : 1
                if ca != cb { return ca < cb }
                return ipToUInt(a.ip) < ipToUInt(b.ip)
            }
            DispatchQueue.main.async {
                self.devices = updated
                self.isWorking = false
                self.status = "Port scan done"
            }
            self.log("[ports] scan all done")
        }
    }

    func doPing() {
        let ip = targetIP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidIPv4(ip) else { log("[err] set a valid target IP first"); return }
        isWorking = true; setStatus("Pinging \(ip)...")
        DispatchQueue.global().async {
            let (ok, msg) = pingHost(ip)
            DispatchQueue.main.async { self.pingResult = ok ? "ONLINE" : "NO REPLY"; self.isWorking = false; self.status = ok ? "Host is online" : "No ping reply" }
            self.log("[ping] \(ip) -> \(ok ? "ONLINE" : "NO REPLY") | \(msg)")
        }
    }

    func runCmdLog(_ title: String, _ command: String, timeout: TimeInterval = 30) {
        isWorking = true; setStatus(title)
        log("[cmd] \(command)")
        DispatchQueue.global().async {
            let r = runShell(command, timeout: timeout)
            let out = r.out.trimmingCharacters(in: .whitespacesAndNewlines)
            self.log("[out] \(out.isEmpty ? "(no output)" : out)")
            DispatchQueue.main.async { self.isWorking = false; self.status = "Done" }
        }
    }

    func testRTSP() {
        let ip = targetIP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidIPv4(ip) else { log("[err] set a valid target IP first"); return }
        let port = Int(rtspPort) ?? 554
        isWorking = true; setStatus("Testing RTSP...")
        let masked = "rtsp://\(username):****@\(ip):\(port)\(rtspPath)"
        log("[rtsp] testing \(masked)")
        DispatchQueue.global().async {
            let (ok, out) = probeRTSP(ip: ip, port: port, user: self.username, pass: self.password, path: self.rtspPath)
            self.log(ok ? "[rtsp] OK\n\(out)" : "[rtsp] FAIL\n\(out)")
            DispatchQueue.main.async { self.isWorking = false; self.status = ok ? "RTSP OK" : "RTSP failed" }
        }
    }

    func autoFindRTSP() {
        let ip = targetIP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidIPv4(ip) else { log("[err] set a valid target IP first"); return }
        guard which("ffprobe") != nil else { log("[err] ffprobe not found. Install: brew install ffmpeg"); return }
        let port = Int(rtspPort) ?? 554
        let paths = [rtspPath] + RTSP_PRESETS.map { $0.path }.filter { $0 != rtspPath }
        isWorking = true; setStatus("Auto-finding RTSP path...")
        log("[auto-rtsp] trying \(paths.count) paths on \(ip):\(port)")
        DispatchQueue.global().async {
            for p in paths {
                DispatchQueue.main.async { self.status = "Testing \(p)" }
                let (ok, out) = probeRTSP(ip: ip, port: port, user: self.username, pass: self.password, path: p)
                if ok {
                    self.log("[auto-rtsp] FOUND \(p)\n\(out)")
                    DispatchQueue.main.async { self.rtspPath = p; self.isWorking = false; self.status = "Found working path" }
                    return
                } else {
                    self.log("[auto-rtsp] no: \(p)")
                }
            }
            self.log("[auto-rtsp] no working RTSP path found. Check IP/user/pass/port or RTSP enabled on camera.")
            DispatchQueue.main.async { self.isWorking = false; self.status = "No working RTSP path found" }
        }
    }

    func openInFFplay() {
        let ip = targetIP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidIPv4(ip) else { log("[err] set a valid target IP first"); return }
        guard let ffplay = which("ffplay") else { log("[err] ffplay not found. Install: brew install ffmpeg"); return }
        let url = "rtsp://\(username):\(password)@\(ip):\(rtspPort)\(rtspPath)"
        log("[ffplay] launching: rtsp://\(username):****@\(ip):\(rtspPort)\(rtspPath)")
        DispatchQueue.global().async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: ffplay)
            p.arguments = ["-rtsp_transport", "tcp", "-window_title", "CamOps - \(ip)", "-loglevel", "warning", "-stats", url]
            do { try p.run() } catch { self.log("[ffplay] error: \(error.localizedDescription)") }
        }
    }

    func openInVLC() {
        let ip = targetIP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidIPv4(ip) else { log("[err] set a valid target IP first"); return }
        let url = "rtsp://\(username):\(password)@\(ip):\(rtspPort)\(rtspPath)"
        log("[vlc] opening stream")
        DispatchQueue.global().async {
            let app = "/Applications/VLC.app/Contents/MacOS/VLC"
            if FileManager.default.fileExists(atPath: app) {
                let p = Process(); p.executableURL = URL(fileURLWithPath: app); p.arguments = [url]; try? p.run()
            } else {
                _ = runShell("open -a VLC \(shellEscape(url))", timeout: 5)
            }
        }
    }

    func snapshot() {
        let ip = targetIP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidIPv4(ip) else { log("[err] set a valid target IP first"); return }
        guard let ffmpeg = which("ffmpeg") else { log("[err] ffmpeg not found. Install: brew install ffmpeg"); return }
        let outDir = NSString(string: "~/camops_captures").expandingTildeInPath
        try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
        let name = "snapshot_\(Int(Date().timeIntervalSince1970)).jpg"
        let dest = (outDir as NSString).appendingPathComponent(name)
        let url = "rtsp://\(username):\(password)@\(ip):\(rtspPort)\(rtspPath)"
        isWorking = true; setStatus("Taking snapshot...")
        log("[snapshot] \(dest)")
        DispatchQueue.global().async {
            let r = runCmd(ffmpeg, ["-y", "-rtsp_transport", "tcp", "-i", url, "-frames:v", "1", "-q:v", "2", dest], timeout: 20)
            if r.code == 0 && FileManager.default.fileExists(atPath: dest) {
                self.log("[snapshot] saved: \(dest)")
                DispatchQueue.main.async { self.status = "Snapshot saved" }
                _ = runCmd("/usr/bin/open", [dest], timeout: 2)
            } else {
                self.log("[snapshot] failed\n\(r.out.suffix(600))")
                DispatchQueue.main.async { self.status = "Snapshot failed" }
            }
            DispatchQueue.main.async { self.isWorking = false }
        }
    }

    func openWeb() {
        let ip = targetIP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidIPv4(ip) else { log("[err] set a valid target IP first"); return }
        let url = "http://\(ip):\(httpPort)/"
        log("[web] opening \(url)")
        _ = runCmd("/usr/bin/open", [url], timeout: 3)
    }

    func copyRTSP() {
        let ip = targetIP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ip.isEmpty else { return }
        let url = "rtsp://\(username):\(password)@\(ip):\(rtspPort)\(rtspPath)"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url, forType: .string)
        status = "RTSP URL copied"
        log("[copy] RTSP URL copied")
    }

    func openCaptures() {
        let outDir = NSString(string: "~/camops_captures").expandingTildeInPath
        try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
        _ = runCmd("/usr/bin/open", [outDir], timeout: 2)
    }

    func runTerminalCommand() {
        let cmd = cmdInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty else { return }
        cmdInput = ""
        runCmdLog("Running command...", cmd, timeout: 60)
    }
}

// MARK: - UI
struct ContentView: View {
    @StateObject var vm = CamVM()

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red:0.06,green:0.07,blue:0.08), Color(red:0.10,green:0.05,blue:0.05)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                header
                Rectangle().fill(Color.red.opacity(0.5)).frame(height: 1)
                HStack(spacing: 0) {
                    leftPanel.frame(minWidth: 560)
                    Rectangle().fill(Color.red.opacity(0.25)).frame(width: 1)
                    rightPanel.frame(minWidth: 520)
                }
                Rectangle().fill(Color.red.opacity(0.5)).frame(height: 1)
                terminalPanel.frame(minHeight: 180, idealHeight: 220)
                statusBar
            }
        }
        .frame(minWidth: 1240, minHeight: 860)
        .preferredColorScheme(.dark)
    }

    var header: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("CAMOPS")
                    .font(.system(size: 46, weight: .black, design: .monospaced))
                    .foregroundStyle(.red)
                    .shadow(color: .red.opacity(0.55), radius: 10, x: 0, y: 0)
                Text("IP CAMERA OPERATIONS TOOLKIT  •  macOS")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(.gray)
                Text("by mbark foudda")
                    .font(.system(size: 10, weight: .regular, design: .monospaced))
                    .foregroundColor(.gray.opacity(0.75))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 8) {
                    pill("IFACE \(vm.iface)")
                    pill("IP \(vm.localIP.isEmpty ? "?" : vm.localIP)")
                    pill("SUBNET \(vm.subnet)")
                }
                HStack(spacing: 8) {
                    pill("nmap \(vm.nmapAvailable ? "OK" : "NO")", color: vm.nmapAvailable ? .green : .orange)
                    pill("ffmpeg \(vm.ffmpegAvailable ? "OK" : "NO")", color: vm.ffmpegAvailable ? .green : .orange)
                    pill(vm.isScanning || vm.isWorking ? "BUSY" : "READY", color: vm.isScanning || vm.isWorking ? .orange : .green)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.35))
    }

    func pill(_ text: String, color: Color = .gray) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundColor(color)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Color.white.opacity(0.04))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(color.opacity(0.35), lineWidth: 1))
            .cornerRadius(4)
    }

    var leftPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionTitle("NETWORK DISCOVERY")
                Spacer()
                Button { vm.refreshNetworkInfo() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                    .buttonStyle(.bordered).controlSize(.small)
                Button { vm.scanNetwork() } label: { Label(vm.isScanning ? "Scanning..." : "Scan Network", systemImage: "antenna.radiowaves.left.and.right") }
                    .buttonStyle(.borderedProminent).tint(.red).controlSize(.small)
                    .disabled(vm.isScanning || vm.isWorking)
            }

            HStack(spacing: 8) {
                label("Subnet")
                TextField("192.168.1.0/24", text: $vm.subnet)
                    .textFieldStyle(.roundedBorder).font(.system(size: 12, design: .monospaced))
                label("Iface")
                TextField("en0", text: $vm.iface)
                    .textFieldStyle(.roundedBorder).font(.system(size: 12, design: .monospaced)).frame(width: 80)
            }

            HStack(spacing: 8) {
                Button("Scan ports (all)") { vm.scanAllDevicesPorts() }
                    .buttonStyle(.bordered).controlSize(.small).disabled(vm.isWorking || vm.devices.isEmpty)
                Button("Scan ports (target)") { vm.scanSelectedPorts() }
                    .buttonStyle(.bordered).controlSize(.small).disabled(vm.isWorking)
                Button("SET SELECTED AS TARGET") {
                    if let d = vm.devices.first(where: { $0.id == vm.selectedDeviceID }) { vm.selectIP(d.ip) }
                }
                .buttonStyle(.borderedProminent).tint(.red).controlSize(.small)
                .disabled(vm.selectedDeviceID == nil)
                Spacer()
                Text("\(vm.devices.count) device(s)")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundColor(.gray)
            }

            deviceTable

            VStack(alignment: .leading, spacing: 6) {
                Text("SELECT / MANUAL IP")
                    .font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundColor(.red)
                HStack(spacing: 8) {
                    TextField("Type camera IP manually (e.g. 192.168.1.64)", text: $vm.manualIP)
                        .textFieldStyle(.roundedBorder).font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .onSubmit { let ip = vm.manualIP.trimmingCharacters(in: .whitespacesAndNewlines); if !ip.isEmpty { vm.selectIP(ip) } }
                    Button("SET TARGET") {
                        let ip = vm.manualIP.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !ip.isEmpty { vm.selectIP(ip) }
                    }
                    .buttonStyle(.borderedProminent).tint(.red).controlSize(.regular)
                }
                Text("Tip: click a device from the list OR type IP manually then press SET TARGET.")
                    .font(.system(size: 10, design: .monospaced)).foregroundColor(.gray)
            }
            .padding(10)
            .background(Color.black.opacity(0.25))
            .cornerRadius(6)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.red.opacity(0.25), lineWidth: 1))
        }
        .padding(14)
    }

    var deviceTable: some View {
        VStack(spacing: 0) {
            HStack {
                Text("●").frame(width: 16, alignment: .leading)
                Text("IP ADDRESS").frame(width: 150, alignment: .leading)
                Text("MAC").frame(width: 150, alignment: .leading)
                Text("INFO / PORTS").frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundColor(.gray)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(Color.white.opacity(0.05))

            List(selection: $vm.selectedDeviceID) {
                ForEach(vm.devices) { d in
                    HStack(spacing: 4) {
                        Circle().fill(d.isCameraLikely ? Color.green : (d.ip == vm.localIP ? Color.blue : Color.gray.opacity(0.35)))
                            .frame(width: 8, height: 8).frame(width: 16)
                        Text(d.ip).frame(width: 150, alignment: .leading).foregroundColor(.white)
                        Text(d.mac.isEmpty ? "-" : d.mac).frame(width: 150, alignment: .leading).foregroundColor(.gray)
                        Text((d.note.isEmpty ? d.vendor : d.note))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .foregroundColor(d.isCameraLikely ? .green : .gray)
                            .lineLimit(1)
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .tag(d.id)
                    .listRowBackground(vm.selectedDeviceID == d.id ? Color.red.opacity(0.18) : Color.clear)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        vm.selectedDeviceID = d.id
                        vm.selectIP(d.ip)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.black.opacity(0.35))
        }
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.08), lineWidth: 1))
        .cornerRadius(6)
    }

    var rightPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("TARGET / ACTIONS")

            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        label("Target IP")
                        TextField("192.168.1.x", text: $vm.targetIP)
                            .textFieldStyle(.roundedBorder).font(.system(size: 13, weight: .semibold, design: .monospaced))
                        Text(vm.pingResult)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(vm.pingResult == "ONLINE" ? .green : (vm.pingResult == "NO REPLY" ? .orange : .gray))
                            .frame(width: 70)
                    }
                    HStack(spacing: 8) {
                        label("User")
                        TextField("admin", text: $vm.username).textFieldStyle(.roundedBorder).font(.system(size: 12, design: .monospaced)).frame(width: 110)
                        label("Pass")
                        SecureField("password", text: $vm.password).textFieldStyle(.roundedBorder).font(.system(size: 12, design: .monospaced)).frame(width: 130)
                        label("RTSP")
                        TextField("554", text: $vm.rtspPort).textFieldStyle(.roundedBorder).font(.system(size: 12, design: .monospaced)).frame(width: 60)
                        label("HTTP")
                        TextField("80", text: $vm.httpPort).textFieldStyle(.roundedBorder).font(.system(size: 12, design: .monospaced)).frame(width: 55)
                    }
                    HStack(spacing: 8) {
                        actionBtn("Ping", icon: "network", color: .gray) { vm.doPing() }
                        actionBtn("Scan Ports", icon: "number.square", color: .gray) { vm.scanSelectedPorts() }
                        actionBtn("Open Web", icon: "globe", color: .gray) { vm.openWeb() }
                        actionBtn("Copy URL", icon: "doc.on.doc", color: .gray) { vm.copyRTSP() }
                    }
                }.padding(4)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        label("RTSP Path")
                        TextField("/Streaming/Channels/101", text: $vm.rtspPath)
                            .textFieldStyle(.roundedBorder).font(.system(size: 12, design: .monospaced))
                    }
                    HStack(spacing: 8) {
                        Picker("Preset", selection: $vm.selectedPreset) {
                            Text("Select preset...").tag(nil as RTSPPreset?)
                            ForEach(RTSP_PRESETS) { p in Text(p.name).tag(Optional(p)) }
                        }.labelsHidden().frame(maxWidth: 280)
                        Button("Apply Preset") {
                            if let p = vm.selectedPreset { vm.rtspPath = p.path; vm.log("[rtsp] path = \(p.path)") }
                        }.buttonStyle(.bordered).controlSize(.small)
                    }
                    HStack(spacing: 8) {
                        actionBtn("Test RTSP", icon: "checkmark.shield", color: .gray) { vm.testRTSP() }
                        actionBtn("Auto-Find Path", icon: "wand.and.stars", color: .orange) { vm.autoFindRTSP() }
                    }
                    HStack(spacing: 8) {
                        actionBtn("Open ffplay", icon: "play.fill", color: .red) { vm.openInFFplay() }
                        actionBtn("Open VLC", icon: "play.circle", color: .gray) { vm.openInVLC() }
                        actionBtn("Snapshot", icon: "camera.fill", color: .gray) { vm.snapshot() }
                        actionBtn("Captures", icon: "folder", color: .gray) { vm.openCaptures() }
                    }
                    let url = "rtsp://\(vm.username):****@\(vm.targetIP.isEmpty ? "<ip>" : vm.targetIP):\(vm.rtspPort)\(vm.rtspPath)"
                    Text(url)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.green)
                        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.black.opacity(0.45)).cornerRadius(4)
                        .textSelection(.enabled)
                }.padding(4)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Quick Tips").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundColor(.gray)
                    Text("1) Scan Network  2) Select IP  3) Scan Ports  4) Auto-Find RTSP Path  5) Open ffplay")
                        .font(.system(size: 10, design: .monospaced)).foregroundColor(.gray.opacity(0.9))
                    Text("If scan is empty: install nmap (brew install nmap) and allow Local Network permission for CamOps.")
                        .font(.system(size: 10, design: .monospaced)).foregroundColor(.orange.opacity(0.9))
                }.padding(4)
            }
            Spacer()
        }
        .padding(14)
    }

    var terminalPanel: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 6) {
                    Circle().fill(.red).frame(width: 9, height: 9)
                    Circle().fill(.yellow).frame(width: 9, height: 9)
                    Circle().fill(.green).frame(width: 9, height: 9)
                }
                Text("TERMINAL / LOG")
                    .font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundColor(.red)
                    .padding(.leading, 8)
                Spacer()
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(vm.logLines.joined(separator: "\n"), forType: .string)
                }.buttonStyle(.bordered).controlSize(.mini)
                Button("Clear") { vm.logLines = ["[ready] log cleared"] }.buttonStyle(.bordered).controlSize(.mini)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Color.black.opacity(0.55))

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(vm.logLines.enumerated()), id: \.offset) { idx, line in
                            Text(line)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundColor(colorForLog(line))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(idx)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                }
                .background(Color(red: 0.01, green: 0.02, blue: 0.01))
                .onChange(of: vm.logLines.count) { _ in
                    if let last = vm.logLines.indices.last { withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(last, anchor: .bottom) } }
                }
            }

            HStack(spacing: 8) {
                Text("camops$")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundColor(.red)
                TextField("run command (ping, nmap, arp -a, ffprobe ...)", text: $vm.cmdInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.green)
                    .onSubmit { vm.runTerminalCommand() }
                Button("Run") { vm.runTerminalCommand() }
                    .buttonStyle(.borderedProminent).tint(.red).controlSize(.small)
                    .disabled(vm.isWorking)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(Color.black.opacity(0.7))
        }
    }

    func colorForLog(_ line: String) -> Color {
        let l = line.lowercased()
        if l.contains("[err]") || l.contains("fail") || l.contains("not found") { return Color(red:1.0, green:0.45, blue:0.45) }
        if l.contains("[rtsp] ok") || l.contains("found") || l.contains("saved") || l.contains("online") { return Color(red:0.45, green:1.0, blue:0.55) }
        if l.contains("[cmd]") || l.contains("[scan]") || l.contains("[ports]") { return Color(red:0.55, green:0.85, blue:1.0) }
        if l.contains("[tip]") || l.contains("warn") { return Color.orange }
        return Color(red:0.70, green:0.95, blue:0.70)
    }

    var statusBar: some View {
        HStack(spacing: 10) {
            Circle().fill(vm.isWorking || vm.isScanning ? Color.orange : Color.green).frame(width: 8, height: 8)
            Text(vm.status).font(.system(size: 11, design: .monospaced)).foregroundColor(.gray)
            Spacer()
            Text("Target: \(vm.targetIP.isEmpty ? "none" : vm.targetIP)")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(vm.targetIP.isEmpty ? .orange : .green)
            Spacer()
            Text("v1.1 • mbark foudda")
                .font(.system(size: 10, design: .monospaced)).foregroundColor(.gray.opacity(0.7))
        }
        .padding(.horizontal, 14).padding(.vertical, 7)
        .background(Color.black.opacity(0.45))
    }

    func sectionTitle(_ s: String) -> some View {
        Text(s).font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundColor(.red)
    }
    func label(_ s: String) -> some View {
        Text(s).font(.system(size: 11, design: .monospaced)).foregroundColor(.gray)
    }
    func actionBtn(_ title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.system(size: 11, weight: .semibold))
        }
        .buttonStyle(.borderedProminent)
        .tint(color == .gray ? Color.white.opacity(0.14) : color)
        .controlSize(.small)
        .disabled(vm.isWorking || vm.isScanning)
    }
}

@main
struct CamOpsApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowStyle(.titleBar)
    }
}
