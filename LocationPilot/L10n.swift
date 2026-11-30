import Foundation

/// 介面語言。原文是繁體中文；簡體由系統轉換，英文查下面的表。
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, zhHant = "zh-Hant", zhHans = "zh-Hans", en
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return L("跟隨系統")
        case .zhHant: return "繁體中文"
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }

    /// 實際使用的語言（system 時依 macOS 偏好）
    var resolved: AppLanguage {
        guard self == .system else { return self }
        let pref = Locale.preferredLanguages.first ?? "en"
        if pref.hasPrefix("zh-Hans") || pref.hasPrefix("zh-CN") || pref.hasPrefix("zh-SG") { return .zhHans }
        if pref.hasPrefix("zh") { return .zhHant }
        return .en
    }

    nonisolated(unsafe) static var current: AppLanguage = {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: "language") ?? "") ?? .system
    }()
}

/// 取得翻譯後的字串；有參數時當作格式字串（%@、%d、%.0f…）
func L(_ key: String, _ args: CVarArg...) -> String {
    let text: String
    switch AppLanguage.current.resolved {
    case .zhHant, .system: text = key
    case .zhHans: text = key.applyingTransform(StringTransform(rawValue: "Hant-Hans"), reverse: false) ?? key
    case .en: text = english[key] ?? key
    }
    return args.isEmpty ? text : String(format: text, arguments: args)
}

private let english: [String: String] = [
    "定位模擬": "LocationPilot",
    "定點": "Point", "路線": "Route", "手機": "Phone", "模式": "Mode", "地圖": "Map",
    "配速 (分:秒/公里)": "Pace (min:sec / km)", "時速 (km/h)": "Speed (km/h)",
    "衛星圖": "Satellite", "中國地圖座標校正（GCJ-02）": "China map offset correction (GCJ-02)",
    "在中國大陸使用時請保持開啟，否則手機位置會偏移約 500 米。": "Keep this on in mainland China, or the phone's position will be off by about 500 m.",
    "搜尋中…": "Searching…", "未找到裝置": "No device found", "裝置": "Device", "重新整理裝置": "Refresh devices",
    "（未連線）": " (not connected)",
    "定點位置": "Fixed point",
    "在地圖上點一下選擇位置，或輸入 GPS 座標（WGS-84）。": "Click the map to pick a spot, or enter GPS coordinates (WGS-84).",
    "緯度": "Latitude", "經度": "Longitude", "設定": "Set", "座標格式不對": "Invalid coordinates",
    "在地圖上依序點擊加入途經點。綠點起點、紅點終點。": "Click the map to add waypoints in order. Green is the start, red is the end.",
    "%@ 個點": "%@ points", "一圈 %.0f 米": "%.0f m per lap",
    "撤銷": "Undo", "反向": "Reverse", "清除": "Clear", "移到路線": "Show route",
    "已選第 %@ 點": "Point %@ selected", "刪除這個點": "Delete point", "取消": "Cancel",
    "在地圖上點擊會把新點插在這個點後面。": "New clicks on the map insert points after this one.",
    "點地圖上已有的點可以選取或拖動它。": "Click a point to select it, or drag it to move it.",
    "途經點列表（%@）": "Waypoints (%@)", "刪除第 %@ 點": "Delete point %@",
    "閉合路線（終點連回起點，可繞圈）": "Closed loop (end connects back to start)",
    "圈數：%@": "Laps: %@",
    "速度": "Speed", "單位": "Unit", "例如 5:30 或 0:45": "e.g. 5:30 or 0:45", "例如 10": "e.g. 10",
    "格式不對": "Invalid", "步行": "Walk", "慢跑": "Jog", "跑步": "Run", "騎車": "Bike", "開車": "Drive",
    "全程 %.2f 公里，約 %@": "Total %.2f km, about %@",
    "路線庫": "Route library", "在地圖中心生成 400 米跑道": "Add a 400 m track at map center",
    "路線名稱": "Route name", "儲存": "Save", "%.0f 米": "%.0f m",
    "匯入 GPX…": "Import GPX…", "匯出 GPX…": "Export GPX…", "路線.gpx": "route.gpx",
    "暫停": "Pause", "繼續": "Resume", "定位到這裡": "Set location", "開始移動": "Start",
    "停止 / 恢復真實定位": "Stop / restore real GPS",
    "%.0f / %.0f 米": "%.0f / %.0f m", "剩餘 %@": "%@ left", "第 %d 圈": "Lap %d",
    "定點模擬中": "Holding a fixed location", "未模擬（手機使用真實定位）": "Not simulating (phone uses real GPS)",
    "搜尋": "Search", "搜尋地點或地址…": "Search places or addresses…",
    "找不到「%@」。試試英文名稱或更完整的地址。": "Nothing found for “%@”. Try an English name or a fuller address.",
    "手機已定位在 %.6f, %.6f": "Phone set to %.6f, %.6f", "設定失敗：%@": "Couldn't set location: %@",
    "路線至少要兩個點：在地圖上點擊加點": "A route needs at least two points. Click the map to add them.",
    "速度格式不對": "Invalid speed", "開始移動：%@ 米，配速 %@/km": "Moving: %@ m at %@/km",
    "開始失敗：%@": "Couldn't start: %@", "已暫停（手機停在目前位置）": "Paused (phone holds its current position)",
    "暫停失敗：%@": "Couldn't pause: %@", "繼續移動": "Resumed", "繼續失敗：%@": "Couldn't resume: %@",
    "正在恢復真實定位…": "Restoring real GPS…", "停止時出錯：%@": "Error while stopping: %@",
    "已停止，手機已回到真實位置": "Stopped. The phone is back at its real position.",
    "已停止模擬。手機上的 App 可能還顯示舊位置，重新打開地圖類 App 即可刷新": "Simulation stopped. Apps may show the old position until they refresh. Reopen a maps app to update it.",
    "沒有選擇裝置：用 USB 連上 iPhone 後按「重新整理」": "No device selected. Connect your iPhone by USB, then click Refresh.",
    "已到達終點，手機停在終點。按「停止」恢復真實定位": "Reached the end. The phone holds there until you click Stop.",
    "找不到裝置：%@": "Couldn't list devices: %@",
    "沒有找到 iPhone：請用 USB 連接並解鎖手機，確認已開啟開發者模式": "No iPhone found. Connect and unlock it, and make sure Developer Mode is on.",
    "已儲存路線「%@」": "Saved route “%@”", "已載入路線「%@」": "Loaded route “%@”",
    "讀不到檔案": "Couldn't read the file", "GPX 裡沒有足夠的座標點": "The GPX file doesn't have enough points",
    "已匯入 %@ 個點（GPX 視為 WGS-84 座標）": "Imported %@ points (GPX treated as WGS-84)",
    "已匯出到 %@": "Exported to %@", "匯出失敗：%@": "Export failed: %@",
    "讀不到裝置列表": "Couldn't read the device list",
    "無法執行 xcrun：%@。請確認已安裝 Xcode。": "Couldn't run xcrun: %@. Make sure Xcode is installed.",
    "已在地圖中心生成 400 米跑道（逆時針）。可拖動點微調位置": "Added a 400 m track at the map center (counterclockwise). Drag points to adjust it.",
    "跟隨系統": "System", "語言": "Language",
    "範例路線": "Example routes",
    "紐約中央公園水庫環線（約 2.5 公里）": "Central Park Reservoir loop, New York (about 2.5 km)",
    "東京皇居環線（約 5 公里）": "Imperial Palace loop, Tokyo (about 5 km)",
    "倫敦海德公園蛇形湖環線（約 3 公里）": "Serpentine loop, Hyde Park, London (about 3 km)",
    "舊金山金門大橋（單程約 2.7 公里）": "Golden Gate Bridge, San Francisco (about 2.7 km one way)",
    "杭州西湖蘇堤（單程約 2.8 公里）": "Su Causeway, West Lake, Hangzhou (about 2.8 km one way)",
    "上海外灘（單程約 1.5 公里）": "The Bund, Shanghai (about 1.5 km one way)",
    // 設定指南
    "設定指南": "Setup guide", "重新檢查": "Check again", "完成": "Done",
    "全部就緒，可以開始使用了。": "All set. You're ready to go.",
    "安裝 Xcode": "Install Xcode",
    "從 Mac App Store 安裝 Xcode 並打開一次，同意授權條款。本 App 使用 Xcode 內建的 devicectl 工具控制手機定位。": "Install Xcode from the Mac App Store and open it once to accept the license. This app uses Xcode's built-in devicectl tool to control the phone's location.",
    "打開 App Store": "Open App Store",
    "連接 iPhone": "Connect your iPhone",
    "用 USB 線連接 iPhone 並解鎖。第一次連接時，手機上會問「要信任這部電腦嗎？」，請點「信任」並輸入密碼。": "Connect your iPhone with a USB cable and unlock it. The first time, tap Trust on the phone and enter your passcode.",
    "開啟開發者模式": "Turn on Developer Mode",
    "在 iPhone 上打開「設定 → 隱私權與安全性 → 開發者模式」，打開開關後手機會重新開機。如果看不到這個選項，先用 Xcode 連接一次手機。": "On the iPhone, go to Settings → Privacy & Security → Developer Mode and turn it on. The phone restarts. If the option is missing, connect the phone to Xcode once first.",
    "建立連線": "Establish connection",
    "保持手機解鎖並連著線，按「重新檢查」。如果一直不行，打開 Xcode 的 Window → Devices and Simulators 等它準備好手機。": "Keep the phone unlocked and connected, then click Check again. If it still fails, open Xcode's Window → Devices and Simulators and wait for it to prepare the phone.",
    "僅供開發與測試使用。請勿用於遊戲、打卡、校園跑等需要真實位置的服務，這可能違反其使用條款。": "For development and testing only. Don't use it with games, check-ins or other services that require your real location; that may break their terms of use.",
]
