import Foundation
import Observation

enum Mode: String, CaseIterable, Identifiable {
    case point = "定點"
    case route = "路線"
    var id: String { rawValue }
}

enum SpeedUnit: String, CaseIterable, Identifiable {
    case pace = "配速 (分:秒/公里)"
    case kmh = "時速 (km/h)"
    var id: String { rawValue }
}

struct SavedRoute: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var points: [GeoPoint]
    var closed: Bool
}

enum RunState: Equatable {
    case idle
    case holding(GeoPoint)                       // 定點中
    case running(start: Date, offset: Double)    // 沿路線移動中；offset = 本段開始前已走的距離
    case paused(at: Double)                      // 暫停在已走 at 米的位置
}

@MainActor
@Observable
final class AppModel {
    // 裝置
    var devices: [Device] = []
    var deviceID: String?
    var loadingDevices = false

    // 編輯
    var mode: Mode = .route
    var staticPoint: GeoPoint?
    var points: [GeoPoint] = [] { didSet { recomputeLength() } }
    /// 每個點的固定 ID（地圖標記和列表用它比對，刪一個點不會重建全部）
    private(set) var pointIDs: [UUID] = []
    var closed = false { didSet { recomputeLength() } }
    var laps = 1 { didSet { recomputeLength() } }
    /// 快取的長度（不要每次重畫都重新計算整條路線）
    private(set) var lapLength: Double = 0
    private(set) var totalLength: Double = 0
    var speedUnit: SpeedUnit = .pace
    var speedText = "6:00"

    // 設定
    var language: AppLanguage = AppLanguage.current {
        didSet {
            AppLanguage.current = language
            UserDefaults.standard.set(language.rawValue, forKey: "language")
        }
    }
    var xcodeReady: Bool?
    var chinaOffset = true
    var satellite = false

    // 狀態
    var state: RunState = .idle {
        didSet { if oldValue == .idle && state != .idle { simStartedAt = Date() } }
    }
    /// 這次模擬開始的時間；停止時只接受這之前不久的真實定位，避免跳回很久以前的位置
    private var simStartedAt: Date?
    var now = Date()
    var message = ""
    var busy = false
    var saved: [SavedRoute] = []

    /// 本次執行實際送出的完整路線（含圈數）
    private(set) var activeRoute: [GeoPoint] = []
    private(set) var activeSpeed: Double = 0
    private var ticker: Task<Void, Never>?

    init() {
        loadSaved()
    }

    // MARK: 座標換算（地圖 ↔ GPS）

    func toMap(_ p: GeoPoint) -> GeoPoint { chinaOffset ? ChinaShift.wgsToGcj(p) : p }
    func fromMap(_ p: GeoPoint) -> GeoPoint { chinaOffset ? ChinaShift.gcjToWgs(p) : p }

    // MARK: 速度

    /// 米/秒；輸入無效時為 nil
    var speed: Double? {
        switch speedUnit {
        case .pace:
            guard let sec = Pace.parse(speedText), sec >= 2 else { return nil }
            return 1000 / sec
        case .kmh:
            guard let v = Double(speedText.trimmingCharacters(in: .whitespaces)), v > 0, v <= 1800 else { return nil }
            return v / 3.6
        }
    }

    func switchUnit(to u: SpeedUnit) {
        let v = speed
        speedUnit = u
        guard let v else { return }
        speedText = u == .pace ? Pace.format(speed: v).replacingOccurrences(of: "\"", with: "")
                               : String(format: "%.1f", v * 3.6)
    }

    func applyPreset(kmh: Double) {
        speedUnit == .pace ? (speedText = Pace.format(speed: kmh / 3.6).replacingOccurrences(of: "\"", with: ""))
                           : (speedText = String(format: "%.1f", kmh))
    }

    // MARK: 路線

    var oneLap: [GeoPoint] {
        guard closed, points.count > 2, let f = points.first else { return points }
        return points + [f]
    }

    var fullRoute: [GeoPoint] {
        let lap = oneLap
        guard laps > 1, closed, points.count > 2 else { return lap }
        var r = lap
        for _ in 1..<laps { r += lap.dropFirst() }
        return r
    }

    /// 路線每次變動加一（地圖用它來強制重畫路線）
    private(set) var routeVersion = 0

    private func recomputeLength() {
        routeVersion &+= 1
        lapLength = oneLap.length
        totalLength = (closed && points.count > 2) ? lapLength * Double(laps) : lapLength
    }

    func pointID(_ i: Int) -> UUID {
        pointIDs.indices.contains(i) ? pointIDs[i] : UUID()
    }

    private func setPoints(_ pts: [GeoPoint]) {
        pointIDs = pts.map { _ in UUID() }
        points = pts
    }

    /// 目前選取的途經點（點擊地圖上的點選取）
    var selected: Int?

    func tapOnMap(_ mapPoint: GeoPoint) {
        guard !isRunning else { return }
        let p = fromMap(mapPoint)
        switch mode {
        case .point: staticPoint = p
        case .route:
            // 有選取點時，新點插在它後面，方便補點
            if let s = selected, points.indices.contains(s) {
                pointIDs.insert(UUID(), at: s + 1)
                points.insert(p, at: s + 1)
                selected = s + 1
            } else {
                pointIDs.append(UUID())
                points.append(p)
            }
        }
    }

    func select(_ i: Int?) {
        guard !isRunning else { return }
        selected = (i == selected) ? nil : i
    }

    func deletePoint(_ i: Int) {
        guard !isRunning, points.indices.contains(i) else { return }
        if pointIDs.indices.contains(i) { pointIDs.remove(at: i) }
        points.remove(at: i)
        if let s = selected {
            selected = s == i ? (points.isEmpty ? nil : min(i, points.count - 1)) : (s > i ? s - 1 : s)
        }
    }

    /// 拖動途經點到新位置（傳入地圖座標）
    func movePoint(_ i: Int, toMap mapPoint: GeoPoint) {
        guard !isRunning, points.indices.contains(i) else { return }
        if selected != i { selected = i }
        points[i] = fromMap(mapPoint)
    }

    func deleteSelected() { if let s = selected { deletePoint(s) } }

    func undo() {
        guard !points.isEmpty else { return }
        if !pointIDs.isEmpty { pointIDs.removeLast() }
        points.removeLast()
        if let s = selected, s >= points.count { selected = nil }
    }
    func clearRoute() { pointIDs.removeAll(); points.removeAll(); selected = nil }
    func reverse() {
        pointIDs.reverse()
        points.reverse()
        if let s = selected { selected = points.count - 1 - s }
    }

    /// 在指定中心（GPS 座標）生成標準 400 米跑道（第一道，逆時針）
    func loadTrack(center: GeoPoint) {
        setPoints(Presets.track400(center: center))
        selected = nil
        closed = true
        mode = .route
        message = L("已在地圖中心生成 400 米跑道（逆時針）。可拖動點微調位置")
    }

    // MARK: 執行

    var isRunning: Bool {
        if case .running = state { return true }
        if case .paused = state { return true }
        return false
    }

    /// 已走距離（估算，以 Mac 時間 × 速度計）
    var travelled: Double {
        switch state {
        case let .running(start, offset): return min(totalActive, offset + now.timeIntervalSince(start) * activeSpeed)
        case let .paused(at): return at
        default: return 0
        }
    }

    var totalActive: Double { activeRoute.length }

    var livePosition: GeoPoint? {
        switch state {
        case let .holding(p): return p
        case .running, .paused: return activeRoute.split(at: travelled)?.point
        case .idle: return nil
        }
    }

    var finished: Bool {
        if case .running = state { return travelled >= totalActive - 0.5 }
        return false
    }

    func startPoint() async {
        guard let id = requireDevice(), let p = staticPoint else { return }
        busy = true; defer { busy = false }
        let r = await DeviceControl.setLocation(p, device: id)
        if r.ok {
            stopTicker()
            state = .holding(p)
            message = String(format: L("手機已定位在 %.6f, %.6f"), p.lat, p.lon)
        } else {
            message = L("設定失敗：%@", "\(r.output)")
        }
    }

    func startRoute() async {
        guard let id = requireDevice() else { return }
        guard points.count >= 2 else { message = L("路線至少要兩個點：在地圖上點擊加點"); return }
        guard let v = speed else { message = L("速度格式不對"); return }
        let route = fullRoute
        busy = true; defer { busy = false }
        let r = await DeviceControl.startRoute(route, speed: v, device: id)
        if r.ok {
            activeRoute = route
            activeSpeed = v
            state = .running(start: Date(), offset: 0)
            startTicker()
            message = L("開始移動：%@ 米，配速 %@/km", String(format: "%.0f", route.length), Pace.format(speed: v))
        } else {
            message = L("開始失敗：%@", "\(r.output)")
        }
    }

    func pause() async {
        guard case .running = state, let id = deviceID else { return }
        let d = travelled
        guard let pos = activeRoute.split(at: d)?.point else { return }
        busy = true; defer { busy = false }
        let r = await DeviceControl.setLocation(pos, device: id)
        if r.ok {
            state = .paused(at: d)
            message = L("已暫停（手機停在目前位置）")
        } else {
            message = L("暫停失敗：%@", "\(r.output)")
        }
    }

    func resume() async {
        guard case let .paused(at) = state, let id = deviceID,
              let rest = activeRoute.split(at: at)?.rest, rest.count >= 2 else { return }
        busy = true; defer { busy = false }
        let r = await DeviceControl.startRoute(rest, speed: activeSpeed, device: id)
        if r.ok {
            state = .running(start: Date(), offset: at)
            message = L("繼續移動")
        } else {
            message = L("繼續失敗：%@", "\(r.output)")
        }
    }

    /// 停止模擬，手機恢復真實 GPS
    func stop() async {
        guard let id = deviceID else { state = .idle; return }
        busy = true; defer { busy = false }
        stopTicker()
        message = L("正在恢復真實定位…")
        // 手機靜止時 iOS 很久才會重新取得 GPS，App 會一直顯示最後的模擬座標。
        // 所以先把手機移到最近一次的真實位置，再解除模擬，App 就能立刻顯示正確位置。
        // 只接受模擬開始前 10 分鐘內的真實定位；更舊的位置（例如幾天前）不可信，直接解除模擬
        let since = (simStartedAt ?? Date()).addingTimeInterval(-600)
        let real = await DeviceControl.lastRealLocation(device: id, notBefore: since)
        if let real { _ = await DeviceControl.setLocation(real, device: id) }
        let r = await DeviceControl.clear(device: id)
        state = .idle
        simStartedAt = nil
        guard r.ok else { message = L("停止時出錯：%@", "\(r.output)"); return }
        if real != nil {
            message = L("已停止，手機已回到真實位置")
        } else {
            message = L("已停止模擬。手機上的 App 可能還顯示舊位置，重新打開地圖類 App 即可刷新")
        }
    }

    private func requireDevice() -> String? {
        guard let id = deviceID else { message = L("沒有選擇裝置：用 USB 連上 iPhone 後按「重新整理」"); return nil }
        return id
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self else { return }
                self.now = Date()
                if self.finished, case .running = self.state {
                    self.message = L("已到達終點，手機停在終點。按「停止」恢復真實定位")
                }
            }
        }
    }

    private func stopTicker() { ticker?.cancel(); ticker = nil }

    // MARK: 裝置

    /// 設定指南用：目前選中的裝置
    var currentDevice: Device? { devices.first { $0.id == deviceID } }
    var setupComplete: Bool {
        xcodeReady == true && currentDevice.map { $0.paired && $0.developerMode && $0.connected } == true
    }

    func runChecks() async {
        xcodeReady = await DeviceControl.xcodeReady()
        if xcodeReady == true { await refreshDevices() }
    }

    func refreshDevices() async {
        loadingDevices = true; defer { loadingDevices = false }
        let (list, err) = await DeviceControl.listDevices()
        devices = list
        if let err { message = L("找不到裝置：%@", "\(err)") }
        if deviceID == nil || !list.contains(where: { $0.id == deviceID }) {
            deviceID = list.first(where: \.connected)?.id ?? list.first?.id
        }
        if list.isEmpty && err == nil { message = L("沒有找到 iPhone：請用 USB 連接並解鎖手機，確認已開啟開發者模式") }
    }

    // MARK: 儲存路線

    private var savedURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LocationPilot", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("routes.json")
    }

    private func loadSaved() {
        guard let data = try? Data(contentsOf: savedURL),
              let list = try? JSONDecoder().decode([SavedRoute].self, from: data) else { return }
        saved = list
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(saved) { try? data.write(to: savedURL) }
    }

    func saveCurrent(name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, points.count >= 2 else { return }
        saved.removeAll { $0.name == n }
        saved.append(SavedRoute(name: n, points: points, closed: closed))
        persist()
        message = L("已儲存路線「%@」", "\(n)")
    }

    func load(_ r: SavedRoute) {
        setPoints(r.points)
        selected = nil
        closed = r.closed
        mode = .route
        message = L("已載入路線「%@」", "\(r.name)")
    }

    func delete(_ r: SavedRoute) {
        saved.removeAll { $0.id == r.id }
        persist()
    }

    func importGPX(_ url: URL) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { message = L("讀不到檔案"); return }
        let pts = GPX.parse(text)
        guard pts.count >= 2 else { message = L("GPX 裡沒有足夠的座標點"); return }
        setPoints(pts)
        selected = nil
        closed = false
        mode = .route
        message = L("已匯入 %@ 個點（GPX 視為 WGS-84 座標）", "\(pts.count)")
    }

    func exportGPX(to url: URL) {
        do {
            try GPX.make(oneLap, name: url.deletingPathExtension().lastPathComponent)
                .write(to: url, atomically: true, encoding: .utf8)
            message = L("已匯出到 %@", "\(url.lastPathComponent)")
        } catch {
            message = L("匯出失敗：%@", "\(error.localizedDescription)")
        }
    }
}
