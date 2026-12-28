# 架構

```
MiniOrbit/
├── App/                 進入點，建立並持有各引擎
├── Core/
│   ├── MapEngine/       地圖狀態、視角控制、MKMapView 包裝
│   ├── LocationEngine/  定位權限與即時位置
│   ├── RoutingEngine/   MapKit 路線、路線幾何與轉彎判斷
│   └── NavigationEngine/ 進度追蹤、導航流程、語音
├── Features/
│   ├── Map/             主畫面、控制鈕、地點卡片
│   ├── Search/          搜尋建議與結果
│   └── Navigation/      路線預覽、轉彎提示、行程面板
├── CarPlay/             車機場景、地圖與按鈕、導航資訊、搜尋
├── Simulation/          GPX 讀取與模擬行駛
└── DesignSystem/        配色、面板、日夜外觀
```

各階段開始時才加入的目錄：

| 目錄 | 階段 |
| --- | --- |
| `DesignSystem` 的駕駛主題 | 4 |

## 原則

- **Core 不依賴 Features。** iPhone 與 CarPlay 是同一套引擎的兩個介面，導航邏輯不寫在畫面裡。
- **`MapModel` 是地圖的單一狀態來源。** 介面修改 `MapModel`，`MapCanvas` 套用到地圖；使用者手勢造成的改變再寫回 `MapModel`。
- **使用 `MKMapView` 而非 SwiftUI `Map`。** CarPlay 的地圖畫在 `CPWindow` 的 UIKit 視圖控制器上，視角控制可以沿用。
- **導航引擎只吃位置串流。** GPS 與 GPX 模擬走同一個入口，偏航與轉彎邏輯才能離線測試。

## 導航流程

`LocationEngine`（GPS 或 `DriveSimulator`）→ `NavigationSession` → `NavigationTracker` → 指示、語音、重新規劃。

- `NavigationTracker` 是純邏輯：輸入位置，輸出提示、偏航或抵達事件。
- 離開路線 40 公尺以上（GPS 誤差較大時放寬）且連續 3 次定位，才算偏航。重新規劃至少間隔 10 秒。
- 提示點：時速約 58 公里以上時在 1 公里前、300 公尺前，以及轉彎前。
- **MapKit 的步驟指示是在該步驟終點執行。** `RoutingLiveTests` 用真實路線驗證這一點。
- 剩餘時間依剩餘里程比例估算，行駛中不會反映新的路況；重新規劃時才更新。

## CarPlay

- 車機場景由系統依 `Config/Info.plist` 建立，透過 `AppServices.shared` 取得與手機相同的 `NavigationSession`。從任一邊開始或結束導航，另一邊都會同步。
- 地圖視角各自獨立：手機與車機各有一個 `MapModel`，共用 `MapCanvas`。
- `CarPlayMapController` 負責畫面與按鈕，`CarPlayNavigationManager` 把導航狀態轉成 CarPlay 的行程與轉彎資訊。
- 拔除車機時只結束車機畫面，導航在手機上繼續。
