import SwiftUI

/// Pinned below the panels so the primary action and progress never scroll away.
struct ActionFooter: View {
    let state: AppState

    private var isEncrypt: Bool { state.operation == .encrypt }

    var body: some View {
        HStack(spacing: 14) {
            if state.isRunning {
                progress
            } else {
                status
                Spacer(minLength: 12)
                startButton
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .frame(minHeight: 64)
        .background(AgePalette.surface)
        .overlay(alignment: .top) { Divider().overlay(AgePalette.border) }
        .animation(.easeOut(duration: 0.2), value: state.isRunning)
    }

    private var progress: some View {
        HStack(spacing: 14) {
            ProgressView()
                .controlSize(.small)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(state.phase)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AgePalette.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    Text(state.progress, format: .percent.precision(.fractionLength(0)))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(AgePalette.textSecondary)
                        .contentTransition(.numericText())
                }
                ProgressView(value: state.progress)
                    .progressViewStyle(.linear)
            }
            Button("取消") { state.cancel() }
                .keyboardShortcut(.cancelAction)
        }
    }

    @ViewBuilder
    private var status: some View {
        if let resultMessage = state.resultMessage {
            HStack(spacing: 10) {
                StatusIcon(symbol: "checkmark", color: AgePalette.success)
                Text(resultMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(AgePalette.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(resultMessage)
                Button("在 Finder 中显示") { state.revealOutput() }
                    .buttonStyle(.borderless)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AgePalette.accent)
                    .fixedSize()
            }
        } else if let blocker = state.startBlocker {
            let missingTools = !state.environmentStatus.allAvailable
            HStack(spacing: 10) {
                StatusIcon(
                    symbol: missingTools ? "exclamationmark" : "info",
                    color: missingTools ? AgePalette.error : AgePalette.textTertiary
                )
                Text(blocker)
                    .font(.system(size: 12))
                    .foregroundStyle(missingTools ? AgePalette.error : AgePalette.textSecondary)
                    .lineLimit(1)
            }
        } else {
            HStack(spacing: 10) {
                StatusIcon(symbol: "checkmark", color: AgePalette.accent)
                Text(isEncrypt ? "准备就绪，按 ⏎ 开始加密" : "准备就绪，按 ⏎ 开始解压")
                    .font(.system(size: 12))
                    .foregroundStyle(AgePalette.textSecondary)
            }
        }
    }

    private var startButton: some View {
        Button { state.start() } label: {
            Label(isEncrypt ? "开始加密" : "开始解压", systemImage: isEncrypt ? "lock.fill" : "arrow.down.to.line")
                .font(.system(size: 13, weight: .semibold))
                .frame(minWidth: 108)
        }
        .buttonStyle(.borderedProminent)
        .tint(AgePalette.accent)
        .controlSize(.large)
        .keyboardShortcut(.defaultAction)
        .disabled(state.startBlocker != nil)
    }
}

private struct StatusIcon: View {
    let symbol: String
    let color: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(color)
            .frame(width: 22, height: 22)
            .background(color.opacity(0.14), in: Circle())
    }
}
