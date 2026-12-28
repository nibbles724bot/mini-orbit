import SwiftUI

struct SettingsScreen: View {
    @Bindable var settings: AppSettings
    let favorites: FavoritesStore
    @Binding var appearance: Appearance
    @Environment(\.dismiss) private var dismiss

    @State private var renaming: UUID?
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("外觀") {
                    Picker("日夜模式", selection: $appearance) {
                        ForEach(Appearance.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("主題", selection: $settings.theme) {
                        ForEach(ThemeStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
                Section("路線") {
                    Toggle("顯示即時路況", isOn: $settings.showsTraffic)
                    Toggle("避開收費路段", isOn: $settings.avoidsTolls)
                    Toggle("避開高速公路", isOn: $settings.avoidsHighways)
                }
                Section {
                    Toggle("速限與紅綠燈", isOn: $settings.showsRoadData)
                    Toggle("超速語音提醒", isOn: $settings.warnsOfSpeeding)
                        .disabled(!settings.showsRoadData)
                    Link("資料來源：© OpenStreetMap 貢獻者", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                        .font(.footnote)
                    Link("臺北市速限：臺北市交通管制工程處", destination: URL(string: "https://data.gov.tw/dataset/121671")!)
                        .font(.footnote)
                } header: {
                    Text("道路資料")
                } footer: {
                    Text("導航時會將路線座標傳送到 Overpass 公開伺服器查詢，下次導航生效。灰框「推定」表示圖資沒有標示、依臺北市規定推定為 50，慢車道與未劃車道線的道路可能更低。資料可能缺漏或過時，請以現場標誌與燈號為準。")
                }
                Section {
                    Toggle("測速照相提醒", isOn: $settings.warnsOfCameras)
                    Link("資料來源：內政部警政署「測速執法設置點」", destination: URL(string: "https://data.gov.tw/dataset/7320")!)
                        .font(.footnote)
                } footer: {
                    Text("依政府資料開放授權條款第 1 版使用。只下載全國清單，不會送出你的位置。清單不含流動測速，下次導航生效。")
                }
                Section("行駛資訊") {
                    ForEach(TripField.allCases, id: \.self) { field in
                        Toggle(field.title, isOn: Binding(
                            get: { settings.tripFields.contains(field) },
                            set: { settings.setField(field, visible: $0) }
                        ))
                        .disabled(settings.tripFields == [field])
                    }
                }
                Section {
                    Toggle("圓形螢幕", isOn: $settings.usesRoundCarDisplay)
                    if let display = settings.carDisplay {
                        LabeledContent("上次連接的畫面", value: display)
                    }
                } header: {
                    Text("CarPlay")
                } footer: {
                    Text("將路線與地圖標示收進圓形可見範圍。轉彎資訊與按鈕的位置由 CarPlay 決定。")
                }
                if !favorites.places.isEmpty {
                    Section("常用地點") {
                        ForEach(favorites.places) { row($0.name, id: $0.id) }
                            .onDelete { favorites.removePlaces(at: $0) }
                    }
                }
                if !favorites.recents.isEmpty {
                    Section {
                        Button("清除最近目的地", role: .destructive) { favorites.clearRecents() }
                    } footer: {
                        Text("最近 \(favorites.recents.count) 個目的地只存在這支手機上。")
                    }
                }
                if !favorites.routes.isEmpty {
                    Section("最愛路線") {
                        ForEach(favorites.routes) { row($0.name, id: $0.id) }
                            .onDelete { favorites.removeRoutes(at: $0) }
                    }
                }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .alert("重新命名", isPresented: Binding(
                get: { renaming != nil },
                set: { if !$0 { renaming = nil } }
            )) {
                TextField("名稱", text: $newName)
                Button("儲存") {
                    if let renaming { favorites.rename(renaming, to: newName) }
                }
                Button("取消", role: .cancel) {}
            }
        }
        .tint(Theme.accent)
    }

    private func row(_ name: String, id: UUID) -> some View {
        Button {
            newName = name
            renaming = id
        } label: {
            HStack {
                Text(name).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "pencil").foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("重新命名")
    }
}
