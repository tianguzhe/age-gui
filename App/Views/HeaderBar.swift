import SwiftUI

struct HeaderBar: View {
    let state: AppState

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "archivebox.fill")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(AgePalette.onAccent)
                .frame(width: 38, height: 38)
                .background(AgePalette.accent.gradient, in: RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 2) {
                Text("Age Archive")
                    .font(AgeFont.display(22))
                    .foregroundStyle(AgePalette.textPrimary)
                Text(state.operation == .encrypt ? "把文件收进一份加密归档" : "从加密归档中安全取回文件")
                    .font(.system(size: 12))
                    .foregroundStyle(AgePalette.textSecondary)
                    .contentTransition(.opacity)
            }

            Spacer(minLength: 16)

            OperationSwitcher(state: state)
            EnvironmentButton(state: state)
        }
    }
}

private struct OperationSwitcher: View {
    let state: AppState
    @Namespace private var selection

    var body: some View {
        HStack(spacing: 2) {
            ForEach(ArchiveOperation.allCases) { operation in
                let isSelected = state.operation == operation
                Button {
                    withAnimation(.snappy(duration: 0.22)) { state.setOperation(operation) }
                } label: {
                    Label(operation.title, systemImage: operation == .encrypt ? "lock.fill" : "lock.open.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(isSelected ? AgePalette.onAccent : AgePalette.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(AgePalette.accent)
                                    .matchedGeometryEffect(id: "selection", in: selection)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(AgePalette.sunken, in: RoundedRectangle(cornerRadius: 10))
        .disabled(state.isRunning)
        .opacity(state.isRunning ? 0.6 : 1)
    }
}

private struct EnvironmentButton: View {
    let state: AppState
    @State private var isPresented = false

    var body: some View {
        let ready = state.environmentStatus.allAvailable
        Button {
            state.refreshEnvironment()
            isPresented.toggle()
        } label: {
            Image(systemName: ready ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(ready ? AgePalette.success : AgePalette.error)
                .frame(width: 34, height: 34)
                .background(AgePalette.sunken, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .help(ready ? "环境检测：已就绪" : "环境检测：缺少工具")
        .accessibilityLabel("环境检测")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            EnvironmentPopover(state: state)
        }
    }
}

private struct EnvironmentPopover: View {
    let state: AppState

    var body: some View {
        let status = state.environmentStatus
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("运行环境")
                    .font(AgeFont.display(18))
                    .foregroundStyle(AgePalette.textPrimary)
                Text("加密和解密需要 tar、zstd 和 age，KeySentry 可选。")
                    .font(.system(size: 12))
                    .foregroundStyle(AgePalette.textSecondary)
            }

            VStack(spacing: 0) {
                ForEach(status.tools) { tool in
                    EnvironmentRow(
                        name: tool.tool.displayName,
                        path: tool.path,
                        missingText: "未找到",
                        missingSymbol: "xmark.circle.fill",
                        missingColor: AgePalette.error
                    )
                    Divider().overlay(AgePalette.border)
                }
                EnvironmentRow(
                    name: "KeySentry",
                    path: state.keySentryHelpers?.path,
                    missingText: "未找到（可选）",
                    missingSymbol: "minus.circle",
                    missingColor: AgePalette.textTertiary
                )
            }
            .background(AgePalette.field, in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(AgePalette.border) }

            if !status.allAvailable {
                Text("可通过 Homebrew 安装：brew install age zstd")
                    .font(AgeFont.monoSmall)
                    .foregroundStyle(AgePalette.textSecondary)
                    .textSelection(.enabled)
            }

            HStack(spacing: 8) {
                Image(systemName: status.allAvailable ? "checkmark.shield" : "info.circle")
                    .foregroundStyle(status.allAvailable ? AgePalette.success : AgePalette.textSecondary)
                Text(status.allAvailable ? "环境已就绪" : "请安装缺少的工具")
                    .font(.system(size: 12))
                    .foregroundStyle(AgePalette.textSecondary)
                Spacer(minLength: 4)
                Button("重新检测") { state.refreshEnvironment() }
                    .controlSize(.small)
            }
        }
        .padding(16)
        .frame(width: 340)
        .background(AgePalette.surface)
    }
}

private struct EnvironmentRow: View {
    let name: String
    let path: String?
    let missingText: String
    let missingSymbol: String
    let missingColor: Color

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: path == nil ? missingSymbol : "checkmark.circle.fill")
                .foregroundStyle(path == nil ? missingColor : AgePalette.success)
            Text(name)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(AgePalette.textPrimary)
            Spacer(minLength: 8)
            Text(path ?? missingText)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(path == nil ? missingColor : AgePalette.textTertiary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }
}
