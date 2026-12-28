# Mini Orbit

原生 iOS 導航 App，最終目標是在 CarPlay 上使用。SwiftUI＋MapKit，iOS 17 以上，無第三方套件。

介面為原創設計；底圖與搜尋資料由 Apple 的 MapKit 提供。

## 執行

需要 Xcode 16 以上。

1. 開啟 `MiniOrbit.xcodeproj`，選擇 iPhone 模擬器後按 Run。
2. 模擬器的位置在 Features → Location 設定。
3. 裝到實機前，先在 Signing & Capabilities 選擇你的 Team，並把 `com.example.miniorbit` 改成自己的 Bundle ID。

測試：按 ⌘U。

## 試用導航

- 搜尋地點 → 規劃路線 → 「模擬行駛」，不必移動就能看完整趟導航。行程面板的 `1×` 可切換成 `4×`。
- 地圖右側的路徑鈕可匯入 GPX，以軌跡當作 GPS 導航到軌跡終點；軌跡偏離規劃路線時會觸發重新規劃。

CI 會把測試時的畫面存成 `screenshots` 附件，可在 GitHub Actions 的執行頁下載。

新增的檔案放進 `MiniOrbit/` 或 `MiniOrbitTests/` 就會自動加入 target。

## 文件

- [架構](docs/architecture.md)
- [CarPlay 測試與權限申請](docs/carplay.md)
- [開發階段](docs/roadmap.md)
