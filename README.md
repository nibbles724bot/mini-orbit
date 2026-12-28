# Mini Orbit

原生 iOS 導航 App，最終目標是在 CarPlay 上使用。SwiftUI＋MapKit，iOS 17 以上，無第三方套件。

介面為原創設計；底圖與搜尋資料由 Apple 的 MapKit 提供。

## 執行

需要 Xcode 16 以上。

1. 開啟 `MiniOrbit.xcodeproj`，選擇 iPhone 模擬器後按 Run。
2. 模擬器的位置在 Features → Location 設定。
3. 裝到實機前，先在 Signing & Capabilities 選擇你的 Team，並把 `com.example.miniorbit` 改成自己的 Bundle ID。

測試：按 ⌘U。

新增的檔案放進 `MiniOrbit/` 或 `MiniOrbitTests/` 就會自動加入 target。

## 文件

- [架構](docs/architecture.md)
- [開發階段](docs/roadmap.md)
