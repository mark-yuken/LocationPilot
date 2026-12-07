# LocationPilot

[![Release](https://img.shields.io/github/v/release/mark-yuken/LocationPilot)](https://github.com/mark-yuken/LocationPilot/releases/latest)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![iOS 17+](https://img.shields.io/badge/iOS-17%2B-black?logo=apple)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

A macOS app for simulating your iPhone's GPS location during development: hold a fixed point, or move along a route you draw on a map at a pace you choose.

**[Download the latest release](https://github.com/mark-yuken/LocationPilot/releases/latest)** · [中文說明](#中文說明)

![LocationPilot running a loop in Central Park on the Mac (left) while the iPhone's Apple Maps follows it (right), sped up 6×](docs/demo.gif)

## Why LocationPilot

- **Uses Apple's own tooling.** It drives `xcrun devicectl`, the tool that ships with Xcode. No jailbreak, no helper app on the phone, no third-party device drivers or Python packages.
- **Works with iOS 17 and later**, over USB or Wi-Fi pairing, including the newest iOS releases that Xcode supports.
- **Realistic movement for testing.** Routes are resampled to one point per second at the speed you set, so a 5:00 /km pace really runs at 5:00 /km (measured on a real phone: 5:01).
- **Native SwiftUI app.** Small, fast, open source (MIT), no account and no tracking.

Useful for testing location-based features: geofences, maps and navigation, run and ride tracking, delivery and ride-hailing flows, region-specific content.

## Features

- **Fixed point**: click the map or enter coordinates, and the phone stays there.
- **Routes**: click to add waypoints, drag them to adjust, select and delete any point; optional closed loops with multiple laps.
- **Speed**: running pace (min:sec per km) or km/h, with presets from walking to driving. Speed accuracy was measured on a real phone (5'01"/km against a 5'00" target).
- **Pause, resume, stop**: stopping restores the phone's real GPS.
- **Search**: places worldwide (OpenStreetMap) plus Apple Maps.
- **Route library**: save routes, import and export GPX, generate a standard 400 m track, and load built-in example routes (Central Park, Tokyo Imperial Palace, Hyde Park, Golden Gate Bridge, West Lake, the Bund).
- **China map offset**: converts between the GCJ-02 map coordinates used in mainland China and real GPS (WGS-84).
- **Languages**: Traditional Chinese, Simplified Chinese, English.
- **Setup guide**: checks Xcode, the phone connection and Developer Mode, and explains each fix.

<img src="docs/screenshot.png" alt="LocationPilot main window with a route drawn in Central Park" width="800">

## Requirements

- macOS 14 or later, with **Xcode installed** (the app uses Xcode's `devicectl` tool; Xcode doesn't need to be open).
- An iPhone with iOS 17 or later, **Developer Mode** on, connected by USB (or paired over Wi-Fi) and trusted.

## Download

Get `LocationPilot-macOS.zip` from [Releases](https://github.com/mark-yuken/LocationPilot/releases/latest), unzip it and move `LocationPilot.app` to Applications. It runs on both Apple silicon and Intel Macs.

The app isn't notarized, so the first time macOS will say it can't verify the developer. Right-click the app, choose **Open**, then click **Open** again. If that option is missing, go to System Settings → Privacy & Security and click **Open Anyway**.

## Build and install

```bash
git clone https://github.com/mark-yuken/LocationPilot.git
cd LocationPilot
./tools/install.sh
```

The script builds a Release version and copies it to `/Applications`. The app is signed ad hoc for local use; to share a prebuilt app, sign and notarize it with your own Developer ID.

## How it works

The app calls `xcrun devicectl device simulate location` to set a coordinate, run a route, or clear the simulation. `devicectl` advances at most one waypoint per second, so routes are resampled to one point per second of travel at the chosen speed.

## Disclaimer

For development and testing only. Don't use it with games, check-ins, fitness challenges or any service that relies on your real location; that may break their terms of use. You are responsible for how you use it.

---

## 中文說明

LocationPilot 是一個 macOS App，用來在開發時模擬 iPhone 的 GPS 位置：可以定在某一點，也可以沿著你在地圖上畫的路線、用指定的配速移動。

![示範：Mac 上沿中央公園路線移動，iPhone 的 Apple 地圖同步跟著走](docs/demo.gif)

**功能**：定點；畫路線（拖動、刪除任意點、閉合繞圈）；配速或時速；暫停、繼續、停止並恢復真實定位；全球地點搜尋；路線庫與 GPX 匯入匯出；400 米跑道產生器；內建範例路線；中國地圖 GCJ-02 座標校正；繁體中文、簡體中文、英文介面；首次使用設定指南。

**需求**：macOS 14 以上並**安裝 Xcode**（不用打開）；iOS 17 以上的 iPhone，開啟**開發者模式**，用 USB 連接並信任這部電腦。

**下載**：到 [Releases](https://github.com/mark-yuken/LocationPilot/releases/latest) 下載 `LocationPilot-macOS.zip`，解壓後把 App 拖到「應用程式」。App 沒有經過 Apple 公證，第一次打開時請按右鍵 →「打開」；如果沒有這個選項，到「系統設定 → 隱私權與安全性」按「仍要打開」。

**自行編譯**：在專案資料夾執行 `./tools/install.sh`，會編譯並安裝到「應用程式」。

**免責聲明**：僅供開發與測試使用。請勿用於遊戲、打卡、校園跑等需要真實位置的服務，這可能違反其使用條款，後果由使用者自行承擔。
