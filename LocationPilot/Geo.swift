import Foundation
import CoreLocation

typealias Coord = CLLocationCoordinate2D

/// 經緯度點（一律存 WGS-84，也就是 GPS 真實座標）
struct GeoPoint: Codable, Hashable {
    var lat: Double
    var lon: Double
    init(lat: Double, lon: Double) { self.lat = lat; self.lon = lon }
    init(_ c: Coord) { lat = c.latitude; lon = c.longitude }
    var coord: Coord { Coord(latitude: lat, longitude: lon) }

    func distance(to o: GeoPoint) -> Double {
        CLLocation(latitude: lat, longitude: lon).distance(from: CLLocation(latitude: o.lat, longitude: o.lon))
    }
}

extension Array where Element == GeoPoint {
    var length: Double {
        zip(self, dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
    }

    /// 沿路線每隔 step 米取一點（devicectl 每秒最多前進一個途經點，所以點距必須等於每秒移動距離）
    func resampled(step: Double) -> [GeoPoint] {
        guard count >= 2, step > 0 else { return self }
        var out = [self[0]]
        var need = step              // 距離下一個取樣點還差多少米
        for (a, b) in zip(self, dropFirst()) {
            let seg = a.distance(to: b)
            var pos = 0.0
            while seg - pos >= need {
                pos += need
                let t = pos / seg
                out.append(GeoPoint(lat: a.lat + (b.lat - a.lat) * t, lon: a.lon + (b.lon - a.lon) * t))
                need = step
            }
            need -= seg - pos
        }
        if let l = last, need < step - 0.01 { out.append(l) }
        return out
    }

    /// 沿路線走 d 米後的位置，以及剩下的路線（含該位置）
    func split(at d: Double) -> (point: GeoPoint, rest: [GeoPoint])? {
        guard var prev = first else { return nil }
        var left = Swift.max(0, d)
        for (i, p) in enumerated().dropFirst() {
            let seg = prev.distance(to: p)
            if left <= seg, seg > 0 {
                let t = left / seg
                let q = GeoPoint(lat: prev.lat + (p.lat - prev.lat) * t, lon: prev.lon + (p.lon - prev.lon) * t)
                return (q, [q] + self[i...])
            }
            left -= seg
            prev = p
        }
        return last.map { ($0, [$0]) }
    }
}

/// 中國大陸地圖用 GCJ-02（火星座標），GPS 用 WGS-84，兩者差約 300–500 米
enum ChinaShift {
    private static let a = 6378245.0
    private static let ee = 0.00669342162296594323

    static func inChina(_ p: GeoPoint) -> Bool {
        p.lon > 72.004 && p.lon < 137.8347 && p.lat > 0.8293 && p.lat < 55.8271
    }

    static func wgsToGcj(_ p: GeoPoint) -> GeoPoint {
        guard inChina(p) else { return p }
        let d = delta(p)
        return GeoPoint(lat: p.lat + d.lat, lon: p.lon + d.lon)
    }

    static func gcjToWgs(_ p: GeoPoint) -> GeoPoint {
        guard inChina(p) else { return p }
        var w = p
        for _ in 0..<6 {
            let g = wgsToGcj(w)
            w = GeoPoint(lat: w.lat - (g.lat - p.lat), lon: w.lon - (g.lon - p.lon))
        }
        return w
    }

    private static func delta(_ p: GeoPoint) -> GeoPoint {
        let x = p.lon - 105, y = p.lat - 35
        var dLat = -100 + 2 * x + 3 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        dLat += (20 * sin(6 * x * .pi) + 20 * sin(2 * x * .pi)) * 2 / 3
        dLat += (20 * sin(y * .pi) + 40 * sin(y / 3 * .pi)) * 2 / 3
        dLat += (160 * sin(y / 12 * .pi) + 320 * sin(y * .pi / 30)) * 2 / 3
        var dLon = 300 + x + 2 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        dLon += (20 * sin(6 * x * .pi) + 20 * sin(2 * x * .pi)) * 2 / 3
        dLon += (20 * sin(x * .pi) + 40 * sin(x / 3 * .pi)) * 2 / 3
        dLon += (150 * sin(x / 12 * .pi) + 300 * sin(x / 30 * .pi)) * 2 / 3
        let rad = p.lat / 180 * .pi
        var magic = sin(rad)
        magic = 1 - ee * magic * magic
        let sq = sqrt(magic)
        dLat = dLat * 180 / ((a * (1 - ee)) / (magic * sq) * .pi)
        dLon = dLon * 180 / (a / sq * cos(rad) * .pi)
        return GeoPoint(lat: dLat, lon: dLon)
    }
}

/// 內建範例路線：全部是公開的知名地標，座標為近似值
struct ExampleRoute: Identifiable {
    let name: String
    let points: [GeoPoint]
    let closed: Bool
    var id: String { name }
}

enum Presets {
    static let examples: [ExampleRoute] = [
        ExampleRoute(name: "紐約中央公園水庫環線（約 2.5 公里）",
                     points: ellipse(40.7853, -73.9626, a: 430, b: 330, bearing: 0), closed: true),
        ExampleRoute(name: "東京皇居環線（約 5 公里）",
                     points: ellipse(35.6852, 139.7528, a: 950, b: 650, bearing: 10), closed: true),
        ExampleRoute(name: "倫敦海德公園蛇形湖環線（約 3 公里）",
                     points: ellipse(51.5052, -0.1682, a: 700, b: 180, bearing: 62), closed: true),
        ExampleRoute(name: "舊金山金門大橋（單程約 2.7 公里）",
                     points: line([(37.8078, -122.4750), (37.8199, -122.4783), (37.8324, -122.4796)]), closed: false),
        ExampleRoute(name: "杭州西湖蘇堤（單程約 2.8 公里）",
                     points: line([(30.2577, 120.1441), (30.2480, 120.1430), (30.2400, 120.1438), (30.2318, 120.1452)], gcj: true), closed: false),
        ExampleRoute(name: "上海外灘（單程約 1.5 公里）",
                     points: line([(31.2440, 121.4905), (31.2395, 121.4902), (31.2350, 121.4895), (31.2310, 121.4890)], gcj: true), closed: false),
    ]

    /// 橢圓環線：a 沿 bearing 方向的半軸、b 垂直方向的半軸（米）
    static func ellipse(_ lat0: Double, _ lon0: Double, a: Double, b: Double, bearing: Double, n: Int = 72) -> [GeoPoint] {
        let ax = bearing * .pi / 180
        let k = 111320 * cos(lat0 * .pi / 180)
        return (0..<n).map { i in
            let t = 2 * Double.pi * Double(i) / Double(n)
            let u = a * cos(t), v = b * sin(t)
            let e = u * sin(ax) + v * cos(ax), nn = u * cos(ax) - v * sin(ax)
            return GeoPoint(lat: lat0 + nn / 111320, lon: lon0 + e / k)
        }
    }

    /// 折線；gcj 為 true 表示座標取自中國地圖（GCJ-02），轉回 GPS 座標
    static func line(_ c: [(Double, Double)], gcj: Bool = false) -> [GeoPoint] {
        c.map { let p = GeoPoint(lat: $0.0, lon: $0.1); return gcj ? ChinaShift.gcjToWgs(p) : p }
    }

    /// 以 center 為中心的標準 400 米跑道（第一道跑線，直道南北向，逆時針，WGS-84）
    static func track400(center: GeoPoint, bearing: Double = 0) -> [GeoPoint] {
        let lat0 = center.lat, lon0 = center.lon
        let axis = bearing * .pi / 180
        let s = 84.39, r = 36.80
        let lap = 2 * s + 2 * .pi * r
        func local(_ d: Double) -> (Double, Double) {
            var d = d.truncatingRemainder(dividingBy: lap)
            if d < s { return (r, -s / 2 + d) }
            d -= s
            if d < .pi * r { let a = d / r; return (r * cos(a), s / 2 + r * sin(a)) }
            d -= .pi * r
            if d < s { return (-r, s / 2 - d) }
            d -= s
            let a = d / r
            return (-r * cos(a), -s / 2 - r * sin(a))
        }
        let ux = sin(axis), uy = cos(axis)
        let vx = sin(axis + .pi / 2), vy = cos(axis + .pi / 2)
        let k = 111320 * cos(lat0 * .pi / 180)
        let n = 160
        return (0..<n).map { i in
            let (x, y) = local(Double(i) * lap / Double(n))
            let e = x * vx + y * ux, nn = x * vy + y * uy
            return GeoPoint(lat: lat0 + nn / 111320, lon: lon0 + e / k)
        }
    }
}

enum GPX {
    static func parse(_ text: String) -> [GeoPoint] {
        let re = try! NSRegularExpression(pattern: #"<(?:trkpt|rtept|wpt)\b[^>]*>"#)
        let latRe = try! NSRegularExpression(pattern: #"lat\s*=\s*["']([-0-9.]+)["']"#)
        let lonRe = try! NSRegularExpression(pattern: #"lon\s*=\s*["']([-0-9.]+)["']"#)
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            let tag = ns.substring(with: m.range)
            let t = tag as NSString
            guard let a = latRe.firstMatch(in: tag, range: NSRange(location: 0, length: t.length)),
                  let o = lonRe.firstMatch(in: tag, range: NSRange(location: 0, length: t.length)),
                  let lat = Double(t.substring(with: a.range(at: 1))),
                  let lon = Double(t.substring(with: o.range(at: 1))) else { return nil }
            return GeoPoint(lat: lat, lon: lon)
        }
    }

    static func make(_ pts: [GeoPoint], name: String) -> String {
        var s = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<gpx version=\"1.1\" creator=\"LocationPilot\">\n<trk><name>\(name)</name><trkseg>\n"
        for p in pts { s += String(format: "<trkpt lat=\"%.7f\" lon=\"%.7f\"/>\n", p.lat, p.lon) }
        return s + "</trkseg></trk>\n</gpx>\n"
    }
}

enum Pace {
    /// "3:10"、"3'10"、"3'10\"" → 秒/公里
    static func parse(_ s: String) -> Double? {
        let parts = s.split(whereSeparator: { ":'′\"″ ".contains($0) }).compactMap { Double($0) }
        switch parts.count {
        case 1: return parts[0] * 60
        case 2: return parts[0] * 60 + parts[1]
        default: return nil
        }
    }

    static func format(speed: Double) -> String {
        guard speed > 0.05 else { return "--" }
        let sec = Int((1000 / speed).rounded())
        return String(format: "%d'%02d\"", sec / 60, sec % 60)
    }

    static func duration(_ t: Double) -> String {
        let s = Int(t.rounded())
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}
