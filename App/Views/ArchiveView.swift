import SwiftUI

struct ArchiveView: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar(state: state)
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 14)

            HStack(alignment: .top, spacing: 14) {
                SourcePanel(state: state)
                    .frame(minWidth: 340)
                SettingsPanel(state: state)
                    .frame(width: 320)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 18)

            ActionFooter(state: state)
        }
        .frame(minWidth: 760, idealWidth: 880, minHeight: 540, idealHeight: 600)
        .background(AgePalette.canvas)
        .tint(AgePalette.accent)
        .alert("无法完成操作", isPresented: Binding(
            get: { state.errorMessage != nil },
            set: { if !$0 { state.errorMessage = nil } }
        )) {
            Button("好") { state.errorMessage = nil }
        } message: {
            Text(state.errorMessage ?? "未知错误")
        }
    }
}
