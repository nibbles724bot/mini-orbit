import SwiftUI

struct MapControls: View {
    let map: MapModel
    @Binding var appearance: Appearance
    /// nil 時不顯示匯入鈕。
    let importGPX: (() -> Void)?
    let locate: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            if let importGPX {
                Button(action: importGPX) {
                    RoundControl { Image(systemName: "point.topleft.down.to.point.bottomright.curvepath") }
                }
                .accessibilityLabel("匯入 GPX 模擬行駛")
            }

            Menu {
                Picker("外觀", selection: $appearance) {
                    ForEach(Appearance.allCases, id: \.self) { option in
                        Label(option.title, systemImage: option.symbol).tag(option)
                    }
                }
            } label: {
                RoundControl { Image(systemName: appearance.symbol) }
            }
            .accessibilityLabel("外觀：\(appearance.title)")

            Button {
                map.dimension = map.dimension.toggled
            } label: {
                // 顯示按下後會切換到的模式。
                RoundControl { Text(map.dimension == .flat ? "3D" : "2D") }
            }
            .accessibilityLabel(map.dimension == .flat ? "切換到 3D" : "切換到 2D")

            Button(action: locate) {
                RoundControl { Image(systemName: trackingSymbol) }
            }
            .accessibilityLabel("目前位置")
        }
    }

    private var trackingSymbol: String {
        switch map.tracking {
        case .none: "location"
        case .follow: "location.fill"
        case .heading: "location.north.line.fill"
        }
    }
}

private struct RoundControl<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .font(.headline)
            .foregroundStyle(Theme.accent)
            .frame(width: Theme.controlSize, height: Theme.controlSize)
            .background(Theme.panel, in: Circle())
            .overlay(Circle().strokeBorder(Theme.accent.opacity(0.35), lineWidth: 2))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
    }
}
