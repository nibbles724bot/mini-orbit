# 架構

```
MiniOrbit/
├── App/                 進入點，建立並持有各引擎
├── Core/
│   ├── MapEngine/       地圖狀態、視角控制、MKMapView 包裝
│   ├── LocationEngine/  定位權限與即時位置
│   ├── RoutingEngine/   MapKit 路線、路線幾何與轉彎判斷
│   ├── RoadDataEngine/  OpenStreetMap 的速限與紅綠燈
│   └── NavigationEngine/ 進度追蹤、導航流程、語音
├── Features/
│   ├── Map/             主畫面、控制鈕、地點卡片
│   ├── Search/          搜尋建議與結果
│   ├── Navigation/      路線預覽、轉彎提示、行程面板
│   ├── Favorites/       常用地點與最愛路線
│   └── Settings/        主題、行駛資訊、車機螢幕
├── CarPlay/             車機場景、地圖與按鈕、導航資訊、搜尋
├── Simulation/          GPX 讀取與模擬行駛
└── DesignSystem/        配色、面板、日夜外觀
```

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
- 車機的轉彎卡片、抵達時間與按鈕由系統排版，App 只能控制底圖與卡片底色。「行駛資訊」設定因此只影響手機。
- 圓形螢幕模式把地圖內容收進畫面橢圓的內接矩形，是尚未經實車校正的估計。

## 儲存的資料

設定、常用地點與最愛路線都存在手機的 `UserDefaults`。最愛路線會保存完整路徑：在路線 150 公尺內就照原路導航，否則改為規劃到同一個目的地。

## 速限與紅綠燈

MapKit 不提供這兩項資料，因此向 Overpass API 查詢 OpenStreetMap（ODbL 授權，須標示來源）。

- 路線每 10 公里查一段，查詢失敗 30 秒後重試，不影響導航。
- `RoadMatcher` 依距離與行進方向比對道路。高架與平面重疊時，先保留與前一段路相連的道路（車子不經過匝道就不會換層）；仍分不清就不顯示，並提供「高架／平面」按鈕讓駕駛確認。離開重疊路段後恢復自動。
- 只有紅綠燈位置，沒有即時燈號。
- 臺北市內圖資沒標速限時，先套用「[臺北市市區道路速限表](https://data.gov.tw/dataset/121671)」中能靠路名確定的路段；其餘主要道路推定為 50，畫面以灰框標示「推定」。匝道、高架、地下道、巷弄與速限隨車道變化的道路不推定。表更新時要同步修改 `TaipeiSpeedLimits`。
- Overpass 公開伺服器有用量限制，適合個人使用；正式上架前應改用自架伺服器或商業資料。

## 測速照相

使用內政部警政署「[測速執法設置點](https://data.gov.tw/dataset/7320)」（政府資料開放授權條款第 1 版），官方每天更新，App 每天最多下載一次並保留舊檔備用。

- 下載的是全國清單，在手機上比對路線，不送出位置。
- 拍攝方向的寫法不一；能判斷方向時排除對向，否則兩個方向都提醒。
- 高架與平面重疊時，只排除能確定在另一層的測速照相。
- 不含流動測速。

## 省電與過熱保護

`PowerMonitor` 依系統溫度、低耗電模式與電量決定地圖精細度。低電量（未充電且 20% 以下）或低耗電模式時改為平面地圖並取消動畫；過熱時再把地圖更新降為每 2 秒一次。定位、轉彎提示與語音不受影響。
