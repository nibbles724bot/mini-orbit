# CarPlay

## 在模擬器測試

不需要 Apple 核准，模擬器建置已包含 CarPlay 權限。

1. 在 Xcode 用 iPhone 模擬器執行 App，並允許使用位置。
2. 模擬器選單：I/O → External Displays → CarPlay。
3. 在 CarPlay 畫面開啟 Mini Orbit。

不移動也能測試導航：在手機畫面規劃路線後按「模擬行駛」，車機會同步顯示。

確認項目：

- [ ] 首頁顯示地圖，並以目前位置為中心
- [ ] 搜尋、選取地點後顯示路線預覽，可切換其他路線
- [ ] 導航中顯示轉彎箭頭、距離、抵達時間，並隨行駛更新
- [ ] 接近路口時，轉彎卡片下方顯示車道，文字顯示「在第 2 個紅綠燈」
- [ ] 靜音、結束、放大、縮小、重新置中
- [ ] 平移按鈕與手指拖曳的方向、幅度正確
- [ ] 匯入會偏離路線的 GPX，車機顯示重新規劃後恢復導航
- [ ] 抵達時顯示提示，按「完成」後回到首頁
- [ ] 從手機結束導航，車機同步；導航中關閉 CarPlay 視窗，手機繼續
- [ ] 日間與夜間模式

## 裝到實車

1. 加入付費的 Apple Developer Program。
2. 到 <https://developer.apple.com/contact/carplay/> 申請，類別選 Navigation。需要由帳號持有人提出，由 Apple 審核。
3. 核准後，在開發者網站為 App 的 Bundle ID 啟用 CarPlay，並更新描述檔。
4. 在 Xcode 的 Build Settings 把 `CODE_SIGN_ENTITLEMENTS` 設為 `Config/CarPlay.entitlements`。目前只套用於模擬器，避免核准前實機無法簽署。
5. 安裝到 iPhone 後連上車輛測試。
