import Foundation

struct Device: Identifiable, Hashable {
    let id: String          // UDID
    let name: String
    let model: String
    let connected: Bool
    let transport: String   // wired / localNetwork
    var paired = true
    var developerMode = true

    var label: String {
        let via = transport == "wired" ? "USB" : (transport.isEmpty ? "" : "Wi-Fi")
        return "\(name) · \(model)\(via.isEmpty ? "" : " · \(via)")\(connected ? "" : L("（未連線）"))"
    }
}

/// 透過 Xcode 內建的 `xcrun devicectl` 控制實機定位
enum DeviceControl {
    struct Result: Sendable {
        let ok: Bool
        let output: String
    }

    static func listDevices() async -> (devices: [Device], error: String?) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("lp-devices-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let r = await run(["devicectl", "list", "devices", "-q", "-j", file.path])
        guard let data = try? Data(contentsOf: file),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = root["result"] as? [String: Any],
              let list = result["devices"] as? [[String: Any]] else {
            return ([], r.ok ? L("讀不到裝置列表") : r.output)
        }
        let devices: [Device] = list.compactMap { d in
            let hw = d["hardwareProperties"] as? [String: Any] ?? [:]
            let dp = d["deviceProperties"] as? [String: Any] ?? [:]
            let cp = d["connectionProperties"] as? [String: Any] ?? [:]
            guard let platform = hw["platform"] as? String, platform == "iOS",
                  (hw["reality"] as? String ?? "physical") == "physical",
                  let udid = hw["udid"] as? String else { return nil }
            return Device(id: udid,
                          name: dp["name"] as? String ?? "iPhone",
                          model: hw["marketingName"] as? String ?? (hw["productType"] as? String ?? ""),
                          connected: (cp["tunnelState"] as? String) == "connected",
                          transport: cp["transportType"] as? String ?? "",
                          paired: (cp["pairingState"] as? String ?? "paired") == "paired",
                          developerMode: (dp["developerModeStatus"] as? String ?? "enabled") == "enabled")
        }
        return (devices.sorted { $0.connected && !$1.connected }, nil)
    }

    /// 檢查 Xcode 的 devicectl 是否可用
    static func xcodeReady() async -> Bool {
        await run(["--find", "devicectl"]).ok
    }

    static func setLocation(_ p: GeoPoint, device: String) async -> Result {
        await run(["devicectl", "device", "simulate", "location", "coordinate", "--device", device,
                   // 用 --x=值 的寫法，否則負數（西經、南緯）會被當成選項
                   String(format: "--latitude=%.7f", p.lat), String(format: "--longitude=%.7f", p.lon)])
    }

    /// 沿途經點以固定速度移動（在手機端執行，指令會立即返回）
    static func startRoute(_ pts: [GeoPoint], speed: Double, device: String) async -> Result {
        let body: [String: Any] = [
            "mode": "interval",
            "interval": 1.0,
            "speed": speed,
            "waypoints": pts.resampled(step: speed * 1.0).map { ["latitude": $0.lat, "longitude": $0.lon] },
        ]
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("lp-route-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            try JSONSerialization.data(withJSONObject: body).write(to: file)
        } catch {
            return Result(ok: false, output: "\(error.localizedDescription)")
        }
        return await run(["devicectl", "device", "simulate", "location", "route", "--device", device,
                          "--route-file", file.path])
    }

    /// 可選的手機端伴侶 App：如果手機上裝了會把定位記錄到 Documents/track-log.csv 的 App，
    /// 停止模擬時會先把手機移回它記錄的最後真實位置。沒有裝也不影響其他功能。
    static let companionBundleID = "local.trackrun.TrackRun"

    /// 從伴侶 App 的日誌讀出最近一次「真實」GPS 位置（不是模擬的）
    /// notBefore：比這個時間更舊的定位不採用
    static func lastRealLocation(device: String, notBefore: Date) async -> GeoPoint? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("lp-log-\(UUID().uuidString).csv")
        defer { try? FileManager.default.removeItem(at: file) }
        let r = await run(["devicectl", "device", "copy", "from", "--device", device,
                           "--domain-type", "appDataContainer", "--domain-identifier", companionBundleID,
                           "--source", "Documents/track-log.csv", "--destination", file.path, "-q"])
        guard r.ok, let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        // 欄位：記錄時間,定位時間,緯度,經度,速度,精度,前後台,是否模擬
        var fallback: GeoPoint?
        for line in text.split(separator: "\n").reversed() {
            let f = line.split(separator: ",").map(String.init)
            guard f.count >= 8, let ts = Double(f[1]) else { continue }
            // 日誌按時間排列，從最新往回讀；讀到太舊的就不用再找了
            if Date(timeIntervalSince1970: ts) < notBefore { break }
            guard f[7] == "0", let lat = Double(f[2]), let lon = Double(f[3]),
                  let acc = Double(f[5]), acc >= 0 else { continue }
            let p = GeoPoint(lat: lat, lon: lon)
            if acc <= 200 { return p }
            if fallback == nil { fallback = p }
        }
        return fallback
    }

    static func clear(device: String) async -> Result {
        await run(["devicectl", "device", "simulate", "location", "clear", "--device", device])
    }

    private static func run(_ args: [String]) async -> Result {
        await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
            p.arguments = args
            let out = FileManager.default.temporaryDirectory.appendingPathComponent("lp-out-\(UUID().uuidString).txt")
            FileManager.default.createFile(atPath: out.path, contents: nil)
            defer { try? FileManager.default.removeItem(at: out) }
            do {
                let h = try FileHandle(forWritingTo: out)
                p.standardOutput = h
                p.standardError = h
                try p.run()
                p.waitUntilExit()
                try? h.close()
            } catch {
                return Result(ok: false, output: L("無法執行 xcrun：%@。請確認已安裝 Xcode。", "\(error.localizedDescription)"))
            }
            let text = (try? String(contentsOf: out, encoding: .utf8)) ?? ""
            return Result(ok: p.terminationStatus == 0,
                          output: text.trimmingCharacters(in: .whitespacesAndNewlines))
        }.value
    }
}
