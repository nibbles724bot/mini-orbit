# 開發階段

## 待辦：本機 Mac 開發環境

- [ ] 預留足夠硬碟空間（Xcode 加模擬器約需幾十 GB）
- [ ] 選擇 Xcode 版本
  - 建議：macOS 更新到 26.6 以上，安裝 Xcode 27
  - 不更新系統：從 Apple Developer 下載頁安裝 Xcode 26.6（macOS 26.2 可用）；iPhone 已是 iOS 27 時建議走上面那條
- [ ] 開啟 Xcode、同意授權並安裝 iOS 平台；漏裝時執行 `xcodebuild -downloadPlatform iOS`
- [ ] 安裝或更新 Claude 桌面版，在 Code 分頁選 Local 環境與本專案資料夾
- [ ] 請 Claude 建置 App、在模擬器執行並檢查首頁（一次開 1 台模擬器，最多 2 台）
- [ ] 接上 iPhone，從 Xcode 執行實機測試（免費 Apple ID 的簽章約 7 天到期，需重新安裝）
- [ ] 要上 TestFlight 或 App Store 時，加入付費開發者計畫

## Phase 1：地圖（程式已完成，待在模擬器或實機操作確認）

- [ ] 原生 MapKit 地圖
- [ ] GPS 即時定位
- [ ] 地址與 POI 搜尋
- [ ] 2D／3D 切換
- [ ] 日間／夜間模式

## Phase 2：導航引擎（程式已完成，核心邏輯有自動測試，待實機操作確認）

- [ ] 路線規劃與 ETA
- [ ] 即時轉彎提示
- [ ] GPX 模擬行駛
- [ ] 偏離路線重新規劃
- [ ] 語音導航

## Phase 3：CarPlay（程式已完成，待 CarPlay Simulator 與實車確認）

- [ ] 申請 CarPlay Navigation Entitlement（見 [carplay.md](carplay.md)）
- [ ] `CPMapTemplate`
- [ ] CarPlay Simulator 測試
- [ ] MINI F66 JCW 實車測試（需先取得 Entitlement）

## Phase 4：車款體驗（程式已完成，圓形螢幕待實車校正）

- [ ] 圓形 OLED 顯示區域適配（先在實車確認畫面範圍：設定 → CarPlay 會顯示車機提供的大小）
- [ ] 運動風格配色（原創，不使用車廠商標與圖樣）
- [ ] 自訂導航資訊
- [ ] 常用地點與最愛路線
