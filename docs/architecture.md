# 架構

```
MiniOrbit/
├── App/                 進入點，建立並持有各引擎
├── Core/
│   ├── MapEngine/       地圖狀態、視角控制、MKMapView 包裝
│   └── LocationEngine/  定位權限與即時位置
├── Features/
│   ├── Map/             主畫面、控制鈕、地點卡片
│   └── Search/          搜尋建議與結果
└── DesignSystem/        配色、面板、日夜外觀
```

各階段開始時才加入的目錄：

| 目錄 | 階段 |
| --- | --- |
| `Core/RoutingEngine`、`Core/NavigationEngine`、`Features/Navigation`、`Simulation` | 2 |
| `CarPlay` | 3 |
| `DesignSystem` 的駕駛主題 | 4 |

## 原則

- **Core 不依賴 Features。** iPhone 與 CarPlay 是同一套引擎的兩個介面，導航邏輯不寫在畫面裡。
- **`MapModel` 是地圖的單一狀態來源。** 介面修改 `MapModel`，`MapCanvas` 套用到地圖；使用者手勢造成的改變再寫回 `MapModel`。
- **使用 `MKMapView` 而非 SwiftUI `Map`。** CarPlay 的地圖畫在 `CPWindow` 的 UIKit 視圖控制器上，視角控制可以沿用。
- **導航引擎只吃位置串流。** GPS 與 GPX 模擬走同一個入口，偏航與轉彎邏輯才能離線測試。
