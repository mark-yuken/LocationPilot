import SwiftUI
import MapKit
import UniformTypeIdentifiers
import AppIntents

@main
struct LocationPilotApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("LocationPilot") {
            ContentView()
                .environment(model)
                .id(model.language)          // 切換語言時整個介面用新語言重畫
                .frame(minWidth: 960, minHeight: 620)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
    }
}

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var camera: MapCameraPosition = .region(ContentView.savedRegion())
    @State private var visibleRegion: MKCoordinateRegion?
    @State private var cameraVersion = 0
    @State private var showSetup = false

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(onFocus: focus,
                    mapCenter: { visibleRegion.map { model.fromMap(GeoPoint($0.center)) } },
                    onHelp: { showSetup = true })
                .frame(width: 330)
            Divider()
            ZStack(alignment: .top) {
                mapView
                SearchBar(region: visibleRegion) { c in
                    camera = .region(MKCoordinateRegion(center: c, latitudinalMeters: 800, longitudinalMeters: 800))
                }
                .padding(12)
            }
        }
        // 隱藏標題列，地圖延伸到視窗頂端，避免頂部白條閃爍
        .ignoresSafeArea(.container, edges: .top)
        .sheet(isPresented: $showSetup) { SetupGuide() }
        .task {
            await model.runChecks()
            if !model.setupComplete { showSetup = true }
        }
    }

    private var mapView: some View {
        MapReader { proxy in
            Map(position: $camera) {
                let path = model.points.map { model.toMap($0).coord }
                if model.mode == .route, path.count >= 2 {
                    // 用路線版本號當 ID：路線一改就換成新的線，MapKit 會立即重畫
                    ForEach([model.routeVersion], id: \.self) { _ in
                        MapPolyline(coordinates: path).stroke(.orange, lineWidth: 4)
                        // 閉合路線：終點連回起點的那段用虛線
                        if model.closed, path.count > 2, let a = path.last, let b = path.first {
                            MapPolyline(coordinates: [a, b])
                                .stroke(.orange, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                        }
                    }
                }
                if model.mode == .point, let s = model.staticPoint {
                    Marker(L("定點"), systemImage: "mappin", coordinate: model.toMap(s).coord).tint(.red)
                }
                if case let .holding(p) = model.state {
                    Annotation(L("手機"), coordinate: model.toMap(p).coord, anchor: .center) { LiveDot.dot }
                }
            }
            // 移動中的手機位置畫在地圖上方的獨立圖層，避免每 0.5 秒重建整張地圖
            .overlay { LiveDot(proxy: proxy, cameraVersion: cameraVersion).allowsHitTesting(false) }
            // 途經點也畫在獨立圖層：選取、刪除會立刻更新，不用等地圖重畫
            .overlay { RouteDots(proxy: proxy, cameraVersion: cameraVersion) }
            .mapStyle(model.satellite ? .hybrid(elevation: .flat) : .standard(elevation: .flat))
            .mapControls {
                MapZoomStepper()
                MapCompass()
                MapScaleView()
            }
            .onMapCameraChange(frequency: .onEnd) {
                visibleRegion = $0.region
                let r = $0.region
                UserDefaults.standard.set([r.center.latitude, r.center.longitude, r.span.latitudeDelta, r.span.longitudeDelta],
                                          forKey: "lastRegion")
            }
            .onMapCameraChange(frequency: .continuous) { _ in cameraVersion &+= 1 }
            .onTapGesture { pt in
                // 點到已有的途經點附近（12 像素內）就選取它，否則新增一個點
                if model.mode == .route, !model.isRunning {
                    let near = model.points.indices.compactMap { i -> (Int, CGFloat)? in
                        guard let q = proxy.convert(model.toMap(model.points[i]).coord, to: .local) else { return nil }
                        return (i, hypot(q.x - pt.x, q.y - pt.y))
                    }.min { $0.1 < $1.1 }
                    if let near, near.1 <= 12 { model.select(near.0); return }
                }
                if let c = proxy.convert(pt, from: .local) { model.tapOnMap(GeoPoint(c)) }
            }
        }
    }

    /// 上次關閉時的地圖範圍；第一次打開顯示大範圍
    static func savedRegion() -> MKCoordinateRegion {
        if let a = UserDefaults.standard.array(forKey: "lastRegion") as? [Double], a.count == 4 {
            return MKCoordinateRegion(center: Coord(latitude: a[0], longitude: a[1]),
                                      span: MKCoordinateSpan(latitudeDelta: a[2], longitudeDelta: a[3]))
        }
        return MKCoordinateRegion(center: Coord(latitude: 30, longitude: 110),
                                  span: MKCoordinateSpan(latitudeDelta: 50, longitudeDelta: 60))
    }

    private func focus(_ pts: [GeoPoint]) {
        let m = pts.map { model.toMap($0) }
        guard let f = m.first else { return }
        let lats = m.map(\.lat), lons = m.map(\.lon)
        let center = Coord(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lons.min()! + lons.max()!) / 2)
        let span = MKCoordinateSpan(latitudeDelta: max(0.003, (lats.max()! - lats.min()!) * 1.6),
                                    longitudeDelta: max(0.003, (lons.max()! - lons.min()!) * 1.6))
        camera = pts.count == 1 ? .region(MKCoordinateRegion(center: f.coord, latitudinalMeters: 500, longitudinalMeters: 500))
                                : .region(MKCoordinateRegion(center: center, span: span))
    }
}

struct RouteDots: View {
    @Environment(AppModel.self) private var model
    let proxy: MapProxy
    let cameraVersion: Int

    var body: some View {
        GeometryReader { _ in
            if model.mode == .route {
                let last = model.points.count - 1
                ForEach(Array(model.points.enumerated()), id: \.offset) { i, p in
                    let sel = model.selected == i
                    if model.points.count <= 80 || i == 0 || i == last || sel,
                       let pt = proxy.convert(model.toMap(p).coord, to: .local) {
                        let size: CGFloat = sel ? 18 : (i == 0 || i == last ? 14 : 9)
                        Circle()
                            .fill(i == 0 ? Color.green : (i == last ? Color.red : Color.orange))
                            .frame(width: size, height: size)
                            .overlay(Circle().stroke(sel ? Color.blue : .white, lineWidth: sel ? 3 : 2))
                            .overlay(alignment: .top) {
                                if sel {
                                    Text("\(i + 1)").font(.caption2.bold()).padding(.horizontal, 4)
                                        .background(.blue, in: Capsule()).foregroundStyle(.white)
                                        .fixedSize().offset(y: -20)
                                }
                            }
                            .padding(8)                    // 加大可點擊、可拖動的範圍
                            .contentShape(Circle())
                            .onTapGesture { model.select(i) }
                            .gesture(
                                DragGesture(minimumDistance: 2, coordinateSpace: .named("map"))
                                    .onChanged { v in
                                        if let c = proxy.convert(v.location, from: .local) {
                                            model.movePoint(i, toMap: GeoPoint(c))
                                        }
                                    }
                            )
                            .position(pt)
                            .allowsHitTesting(!model.isRunning)
                    }
                }
            }
        }
        .coordinateSpace(name: "map")
        .id(cameraVersion)
    }
}

struct LiveDot: View {
    @Environment(AppModel.self) private var model
    let proxy: MapProxy
    let cameraVersion: Int

    static var dot: some View {
        ZStack {
            Circle().fill(.blue.opacity(0.25)).frame(width: 30)
            Circle().fill(.blue).frame(width: 14).overlay(Circle().stroke(.white, lineWidth: 2.5))
        }
    }

    var body: some View {
        GeometryReader { _ in
            if model.isRunning, let p = model.livePosition,
               let pt = proxy.convert(model.toMap(p).coord, to: .local) {
                Self.dot.position(pt)
            }
        }
        .id(cameraVersion)
    }
}

// MARK: - 側邊欄

struct Sidebar: View {
    @Environment(AppModel.self) private var model
    let onFocus: ([GeoPoint]) -> Void
    let mapCenter: () -> GeoPoint?
    let onHelp: () -> Void
    @State private var saveName = ""
    @State private var latText = ""
    @State private var lonText = ""

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    deviceSection
                    Picker(L("模式"), selection: $model.mode) {
                        ForEach(Mode.allCases) { Text(L($0.rawValue)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .disabled(model.isRunning)

                    if model.mode == .point { pointSection } else { routeSection }

                    GroupBox(L("地圖")) {
                        VStack(alignment: .leading, spacing: 6) {
                            Picker(L("語言"), selection: $model.language) {
                                ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
                            }
                            Toggle(L("衛星圖"), isOn: $model.satellite)
                            Toggle(L("中國地圖座標校正（GCJ-02）"), isOn: $model.chinaOffset)
                            Text(L("在中國大陸使用時請保持開啟，否則手機位置會偏移約 500 米。"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(16)
                .padding(.top, 22)   // 讓出左上角的紅綠燈按鈕
            }
            Divider()
            controlBar.padding(16)
        }
        .background(.background)
    }

    // 裝置
    private var deviceSection: some View {
        @Bindable var model = model
        return GroupBox("iPhone") {
            HStack {
                if model.devices.isEmpty {
                    Text(model.loadingDevices ? L("搜尋中…") : L("未找到裝置")).foregroundStyle(.secondary)
                    Spacer()
                } else {
                    Picker(L("裝置"), selection: $model.deviceID) {
                        ForEach(model.devices) { Text($0.label).tag(Optional($0.id)) }
                    }
                    .labelsHidden()
                }
                Button {
                    Task { await model.refreshDevices() }
                } label: { Image(systemName: "arrow.clockwise") }
                .help(L("重新整理裝置"))
                Button(action: onHelp) { Image(systemName: "questionmark.circle") }
                    .help(L("設定指南"))
                .disabled(model.loadingDevices)
            }
        }
    }

    // 定點
    private var pointSection: some View {
        GroupBox(L("定點位置")) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("在地圖上點一下選擇位置，或輸入 GPS 座標（WGS-84）。"))
                    .font(.caption).foregroundStyle(.secondary)
                if let p = model.staticPoint {
                    Text(String(format: "%.6f, %.6f", p.lat, p.lon)).monospaced().textSelection(.enabled)
                }
                HStack {
                    TextField(L("緯度"), text: $latText)
                    TextField(L("經度"), text: $lonText)
                    Button(L("設定")) {
                        if let a = Double(latText), let o = Double(lonText), abs(a) <= 90, abs(o) <= 180 {
                            model.staticPoint = GeoPoint(lat: a, lon: o)
                            onFocus([GeoPoint(lat: a, lon: o)])
                        } else {
                            model.message = L("座標格式不對")
                        }
                    }
                }
                .textFieldStyle(.roundedBorder)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // 路線
    private var routeSection: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 16) {
            GroupBox(L("路線")) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("在地圖上依序點擊加入途經點。綠點起點、紅點終點。"))
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Text(L("%@ 個點", "\(model.points.count)"))
                        Spacer()
                        Text(String(format: L("一圈 %.0f 米"), model.lapLength)).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button(L("撤銷")) { model.undo() }.disabled(model.points.isEmpty)
                        Button(L("反向")) { model.reverse() }.disabled(model.points.count < 2)
                        Button(L("清除")) { model.clearRoute() }.disabled(model.points.isEmpty)
                        Spacer()
                        Button { onFocus(model.points) } label: { Image(systemName: "scope") }
                            .help(L("移到路線")).disabled(model.points.isEmpty)
                    }
                    if let s = model.selected, model.points.indices.contains(s) {
                        HStack {
                            Label(L("已選第 %@ 點", "\(s + 1)"), systemImage: "smallcircle.filled.circle").foregroundStyle(.blue)
                            Spacer()
                            Button(L("刪除這個點"), role: .destructive) { model.deleteSelected() }
                            Button(L("取消")) { model.select(nil) }
                        }
                        Text(L("在地圖上點擊會把新點插在這個點後面。")).font(.caption).foregroundStyle(.secondary)
                    } else if !model.points.isEmpty {
                        Text(L("點地圖上已有的點可以選取或拖動它。")).font(.caption).foregroundStyle(.secondary)
                    }
                    if !model.points.isEmpty {
                        DisclosureGroup(L("途經點列表（%@）", "\(model.points.count)")) {
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 0) {
                                    ForEach(Array(model.points.enumerated().map { (id: model.pointID($0.offset), i: $0.offset, p: $0.element) }), id: \.id) { item in
                        let i = item.i, p = item.p
                                        HStack {
                                            Text("\(i + 1)").monospacedDigit().frame(width: 30, alignment: .trailing)
                                            Text(String(format: "%.5f, %.5f", p.lat, p.lon)).font(.caption).monospaced()
                                            Spacer()
                                            Button { model.deletePoint(i) } label: { Image(systemName: "trash") }
                                                .buttonStyle(.borderless).help(L("刪除第 %@ 點", "\(i + 1)"))
                                        }
                                        .padding(.vertical, 3).padding(.horizontal, 4)
                                        .background(model.selected == i ? Color.blue.opacity(0.15) : .clear,
                                                    in: RoundedRectangle(cornerRadius: 4))
                                        .contentShape(Rectangle())
                                        .onTapGesture { model.select(i); if model.selected == i { onFocus([p]) } }
                                    }
                                }
                            }
                            .frame(maxHeight: 160)
                        }
                    }
                    Toggle(L("閉合路線（終點連回起點，可繞圈）"), isOn: $model.closed)
                    Stepper(L("圈數：%@", "\(model.laps)"), value: $model.laps, in: 1...200)
                        .disabled(!model.closed)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .disabled(model.isRunning)
            }

            GroupBox(L("速度")) {
                VStack(alignment: .leading, spacing: 8) {
                    Picker(L("單位"), selection: Binding(get: { model.speedUnit }, set: { model.switchUnit(to: $0) })) {
                        ForEach(SpeedUnit.allCases) { Text(L($0.rawValue)).tag($0) }
                    }
                    .labelsHidden()
                    HStack {
                        TextField(model.speedUnit == .pace ? L("例如 5:30 或 0:45") : L("例如 10"), text: $model.speedText)
                            .textFieldStyle(.roundedBorder)
                        if let v = model.speed {
                            Text(String(format: "%.1f km/h · %@/km", v * 3.6, Pace.format(speed: v)))
                                .font(.caption).foregroundStyle(.secondary).fixedSize()
                        } else {
                            Text(L("格式不對")).font(.caption).foregroundStyle(.red)
                        }
                    }
                    HStack(spacing: 6) {
                        ForEach([(L("步行"), 5.0), (L("慢跑"), 9.0), (L("跑步"), 12.0), (L("騎車"), 18.0), (L("開車"), 40.0)], id: \.0) { name, kmh in
                            Button(name) { model.applyPreset(kmh: kmh) }.controlSize(.small)
                        }
                    }
                    if let v = model.speed, model.points.count >= 2 {
                        Text(String(format: L("全程 %.2f 公里，約 %@"), model.totalLength / 1000,
                                    Pace.duration(model.totalLength / v)))
                            .font(.callout)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .disabled(model.isRunning)
            }

            GroupBox(L("路線庫")) {
                VStack(alignment: .leading, spacing: 8) {
                    Button(L("在地圖中心生成 400 米跑道")) {
                        if let c = mapCenter() { model.loadTrack(center: c); onFocus(model.points) }
                    }
                    Menu(L("範例路線")) {
                        ForEach(Presets.examples) { e in
                            Button(L(e.name)) {
                                model.load(SavedRoute(name: L(e.name), points: e.points, closed: e.closed))
                                onFocus(e.points)
                            }
                        }
                    }
                    .fixedSize()
                    HStack {
                        TextField(L("路線名稱"), text: $saveName).textFieldStyle(.roundedBorder)
                        Button(L("儲存")) { model.saveCurrent(name: saveName); saveName = "" }
                            .disabled(saveName.trimmingCharacters(in: .whitespaces).isEmpty || model.points.count < 2)
                    }
                    ForEach(model.saved) { r in
                        HStack {
                            Button(r.name) { model.load(r); onFocus(r.points) }.buttonStyle(.link)
                            Spacer()
                            Text(String(format: L("%.0f 米"), (r.closed && r.points.count > 2 ? r.points + [r.points[0]] : r.points).length))
                                .font(.caption).foregroundStyle(.secondary)
                            Button { model.delete(r) } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                        }
                    }
                    HStack {
                        Button(L("匯入 GPX…")) { importGPX() }
                        Button(L("匯出 GPX…")) { exportGPX() }.disabled(model.points.count < 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .disabled(model.isRunning)
            }
        }
    }

    // 底部控制列
    private var controlBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            status
            HStack {
                switch model.state {
                case .running:
                    Button(L("暫停")) { Task { await model.pause() } }.disabled(model.finished)
                case .paused:
                    Button(L("繼續")) { Task { await model.resume() } }.keyboardShortcut(.defaultAction)
                case .idle, .holding:
                    if model.mode == .point {
                        Button(L("定位到這裡")) { Task { await model.startPoint() } }
                            .keyboardShortcut(.defaultAction)
                            .disabled(model.staticPoint == nil)
                    } else {
                        Button(L("開始移動")) { Task { await model.startRoute() } }
                            .keyboardShortcut(.defaultAction)
                            .disabled(model.points.count < 2 || model.speed == nil)
                    }
                }
                Spacer()
                Button(L("停止 / 恢復真實定位"), role: .destructive) { Task { await model.stop() } }
                    .disabled(model.state == .idle)
            }
            .controlSize(.large)
            .disabled(model.busy || model.deviceID == nil)
            if !model.message.isEmpty {
                Text(model.message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var status: some View {
        switch model.state {
        case .running, .paused:
            let total = max(model.totalActive, 1)
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: min(model.travelled, total), total: total)
                HStack {
                    Text(String(format: L("%.0f / %.0f 米"), model.travelled, model.totalActive))
                    Spacer()
                    Text(L("剩餘 %@", Pace.duration(max(0, model.totalActive - model.travelled) / max(model.activeSpeed, 0.1))))
                }
                .font(.caption).monospacedDigit()
                if model.closed, model.lapLength > 0 {
                    Text(String(format: L("第 %d 圈"), min(model.laps, Int(model.travelled / model.lapLength) + 1)))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        case .holding:
            Label(L("定點模擬中"), systemImage: "mappin.circle.fill").foregroundStyle(.red)
        case .idle:
            Label(L("未模擬（手機使用真實定位）"), systemImage: "location").foregroundStyle(.secondary)
        }
    }

    private func importGPX() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "gpx") ?? .xml, .xml]
        if panel.runModal() == .OK, let url = panel.url {
            model.importGPX(url)
            onFocus(model.points)
        }
    }

    private func exportGPX() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "gpx") ?? .xml]
        panel.nameFieldStringValue = L("路線.gpx")
        if panel.runModal() == .OK, let url = panel.url { model.exportGPX(to: url) }
    }
}

// MARK: - 搜尋

struct Place: Identifiable {
    let id = UUID()
    let name: String
    let detail: String
    let mapCoord: Coord      // 已換算成地圖座標
    let source: String
}

struct SearchBar: View {
    @Environment(AppModel.self) private var model
    let region: MKCoordinateRegion?
    let onPick: (Coord) -> Void
    @State private var text = ""
    @State private var results: [Place] = []
    @State private var searching = false
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L("搜尋地點或地址…"), text: $text)
                    .textFieldStyle(.plain)
                    .onSubmit { Task { await search() } }
                if searching {
                    ProgressView().controlSize(.small)
                } else if !results.isEmpty || note != nil {
                    Button { results = []; note = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless)
                }
                Button(L("搜尋")) { Task { await search() } }
                    .disabled(searching || text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(10)
            if let note {
                Divider()
                Text(note).font(.callout).foregroundStyle(.secondary).padding(10)
            }
            if !results.isEmpty {
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(results) { place in
                            Button {
                                onPick(place.mapCoord)
                                results = []
                            } label: {
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(place.name).foregroundStyle(.primary).lineLimit(1)
                                        Text(place.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    Text(place.source).font(.caption2).foregroundStyle(.tertiary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 300)
            }
        }
        .frame(maxWidth: 460)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .shadow(radius: 4)
    }

    /// 同時查 Apple 地圖（在中國只有國內地點）和 OpenStreetMap（全球）
    private func search() async {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true; note = nil; results = []
        defer { searching = false }
        async let apple = appleSearch(q)
        async let osm = osmSearch(q)
        let (a, o) = await (apple, osm)
        let hasCJK = q.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
        results = hasCJK ? a + o : o + a
        if results.isEmpty { note = L("找不到「%@」。試試英文名稱或更完整的地址。", "\(q)") }
    }

    private func appleSearch(_ q: String) async -> [Place] {
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = q
        if let region { req.region = region }
        let items = (try? await MKLocalSearch(request: req).start().mapItems) ?? []
        return items.prefix(8).map {
            Place(name: $0.name ?? "", detail: $0.placemark.title ?? "", mapCoord: $0.placemark.coordinate, source: "Apple")
        }
    }

    private func osmSearch(_ q: String) async -> [Place] {
        struct Hit: Decodable { let lat: String; let lon: String; let name: String?; let display_name: String }
        var c = URLComponents(string: "https://nominatim.openstreetmap.org/search")!
        c.queryItems = [.init(name: "q", value: q), .init(name: "format", value: "jsonv2"), .init(name: "limit", value: "8")]
        var req = URLRequest(url: c.url!, timeoutInterval: 10)
        req.setValue("LocationPilot/1.0 (personal desktop app)", forHTTPHeaderField: "User-Agent")
        req.setValue("zh-TW,zh,en", forHTTPHeaderField: "Accept-Language")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let hits = try? JSONDecoder().decode([Hit].self, from: data) else { return [] }
        return hits.compactMap { h in
            guard let lat = Double(h.lat), let lon = Double(h.lon) else { return nil }
            let name = (h.name?.isEmpty == false ? h.name! : h.display_name.components(separatedBy: ",").first ?? "")
            // OpenStreetMap 是 GPS 座標，換成地圖座標
            return Place(name: name, detail: h.display_name, mapCoord: model.toMap(GeoPoint(lat: lat, lon: lon)).coord, source: "OSM")
        }
    }
}

// MARK: - 設定指南

struct SetupGuide: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var checking = false

    var body: some View {
        let d = model.currentDevice
        VStack(alignment: .leading, spacing: 14) {
            Text(L("設定指南")).font(.title2.bold())
            step(1, L("安裝 Xcode"), model.xcodeReady,
                 L("從 Mac App Store 安裝 Xcode 並打開一次，同意授權條款。本 App 使用 Xcode 內建的 devicectl 工具控制手機定位。")) {
                Button(L("打開 App Store")) {
                    NSWorkspace.shared.open(URL(string: "macappstore://apps.apple.com/app/xcode/id497799835")!)
                }
            }
            step(2, L("連接 iPhone"), model.xcodeReady == true ? (d != nil && d!.paired) : nil,
                 L("用 USB 線連接 iPhone 並解鎖。第一次連接時，手機上會問「要信任這部電腦嗎？」，請點「信任」並輸入密碼。"))
            step(3, L("開啟開發者模式"), d.map { $0.developerMode },
                 L("在 iPhone 上打開「設定 → 隱私權與安全性 → 開發者模式」，打開開關後手機會重新開機。如果看不到這個選項，先用 Xcode 連接一次手機。"))
            step(4, L("建立連線"), d.map { $0.connected },
                 L("保持手機解鎖並連著線，按「重新檢查」。如果一直不行，打開 Xcode 的 Window → Devices and Simulators 等它準備好手機。"))
            if model.setupComplete {
                Label(L("全部就緒，可以開始使用了。"), systemImage: "checkmark.seal.fill").foregroundStyle(.green)
            }
            Divider()
            Text(L("僅供開發與測試使用。請勿用於遊戲、打卡、校園跑等需要真實位置的服務，這可能違反其使用條款。"))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Picker(L("語言"), selection: Binding(get: { model.language }, set: { model.language = $0 })) {
                    ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
                }
                .frame(width: 200)
                Spacer()
                if checking { ProgressView().controlSize(.small) }
                Button(L("重新檢查")) {
                    Task { checking = true; await model.runChecks(); checking = false }
                }
                .disabled(checking)
                Button(L("完成")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520)
    }

    @ViewBuilder
    private func step(_ n: Int, _ title: String, _ ok: Bool?, _ help: String,
                      @ViewBuilder action: () -> some View = { EmptyView() }) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: ok == true ? "checkmark.circle.fill" : (ok == false ? "exclamationmark.circle.fill" : "circle.dashed"))
                .font(.title2)
                .foregroundStyle(ok == true ? Color.green : (ok == false ? Color.orange : Color.secondary))
            VStack(alignment: .leading, spacing: 4) {
                Text("\(n). \(title)").font(.headline)
                if ok != true {
                    Text(help).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    action()
                }
            }
        }
    }
}
