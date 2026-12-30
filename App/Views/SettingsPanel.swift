import SwiftUI

struct SettingsPanel: View {
    @Bindable var state: AppState
    @FocusState private var focusedField: Field?

    private enum Field { case recipient, outputName }

    private var isEncrypt: Bool { state.operation == .encrypt }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PanelTitle(isEncrypt ? "加密设置" : "解密设置")

            if isEncrypt {
                encryptFields
            } else {
                decryptFields
            }

            Spacer(minLength: 0)

            PipelineDiagram(isEncrypt: isEncrypt)
        }
        .disabled(state.isRunning)
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
        .ageCard()
    }

    @ViewBuilder
    private var encryptFields: some View {
        FieldGroup(label: "age 公钥", hint: recipientHint.text, hintColor: recipientHint.color) {
            HStack(spacing: 6) {
                TextField("age1… 或 age1pq1…", text: $state.recipient, axis: .vertical)
                    .lineLimit(1 ... 5)
                    .font(AgeFont.mono)
                    .textFieldStyle(.plain)
                    .focused($focusedField, equals: .recipient)
                    .autocorrectionDisabled()
                if let kind = state.recipientKind, kind != .other {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(AgePalette.success)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.15), value: state.recipientKind)
            .ageFieldSurface(focused: focusedField == .recipient)
        }

        FieldGroup(label: "输出目录", hint: "归档写入此目录") {
            PathField(path: state.outputFolder.path, placeholder: "", symbol: "folder") {
                state.chooseOutputFolder()
            }
        }

        FieldGroup(label: "归档文件名", hint: "建议保留 .tar.zst.age") {
            TextField("archive.tar.zst.age", text: $state.outputName)
                .font(AgeFont.mono)
                .textFieldStyle(.plain)
                .focused($focusedField, equals: .outputName)
                .autocorrectionDisabled()
                .ageFieldSurface(focused: focusedField == .outputName)
        }

        DestinationPreview(title: "将写入", path: state.outputURL.path)
    }

    @ViewBuilder
    private var decryptFields: some View {
        FieldGroup(label: "age 私钥", hint: state.usesKeySentry ? "无需选择文件" : "只读取本地文件") {
            Picker("私钥来源", selection: $state.usesKeySentry) {
                Text("KeySentry").tag(true)
                Text("本地私钥文件").tag(false)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .onChange(of: state.usesKeySentry) { state.refreshEnvironment() }
            if state.usesKeySentry {
                let isInstalled = state.keySentryHelpers != nil
                Text(isInstalled ? "自动查找能解密的密钥，由 KeySentry 弹窗审批" : "未找到可用的 KeySentry（未安装、版本过旧或签名无效），请重新安装，或改用本地私钥文件")
                    .font(.system(size: 11))
                    .foregroundStyle(isInstalled ? AgePalette.textSecondary : AgePalette.error)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                PathField(path: state.identityURL?.path, placeholder: "未选择私钥文件", symbol: "key") {
                    state.chooseIdentityFile()
                }
            }
        }

        FieldGroup(label: "输出目录", hint: "自动创建同名文件夹") {
            PathField(path: state.outputFolder.path, placeholder: "", symbol: "folder") {
                state.chooseOutputFolder()
            }
        }

        if let extractionURL = state.extractionURL {
            DestinationPreview(title: "将解压到", path: extractionURL.path)
        }
    }

    private var recipientHint: (text: String, color: Color) {
        if state.normalizedRecipient.isEmpty { return ("以 age1 开头，支持后量子公钥", AgePalette.textTertiary) }
        return switch state.recipientKind {
        case .classic: ("标准公钥，校验通过", AgePalette.success)
        case .postQuantum: ("后量子公钥，校验通过", AgePalette.success)
        case .other: ("格式校验通过，需由 age 确认", AgePalette.textSecondary)
        case nil: ("公钥无效或不完整", AgePalette.error)
        }
    }
}

private struct FieldGroup<Content: View>: View {
    let label: String
    let hint: String
    var hintColor: Color = AgePalette.textTertiary
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AgePalette.textPrimary)
                Spacer(minLength: 8)
                Text(hint)
                    .font(.system(size: 10))
                    .foregroundStyle(hintColor)
            }
            content
        }
    }
}

private struct PathField: View {
    let path: String?
    let placeholder: String
    let symbol: String
    let choose: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11))
                .foregroundStyle(AgePalette.textTertiary)
            Text(path?.abbreviatingHome ?? placeholder)
                .font(AgeFont.monoSmall)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(path == nil ? AgePalette.textTertiary : AgePalette.textPrimary)
                .help(path ?? "")
            Spacer(minLength: 4)
            Button("选择…", action: choose)
                .buttonStyle(.borderless)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(AgePalette.accent)
        }
        .ageFieldSurface()
    }
}

private struct DestinationPreview: View {
    let title: String
    let path: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "arrow.turn.down.right")
                .font(.system(size: 10, weight: .semibold))
            Text(title)
                .font(.system(size: 11))
            Text(path.abbreviatingHome)
                .font(AgeFont.monoSmall)
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .foregroundStyle(AgePalette.textSecondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AgePalette.sunken.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// Visualizes the streaming chain so users see that no plaintext archive touches disk.
private struct PipelineDiagram: View {
    let isEncrypt: Bool

    private var steps: [String] { isEncrypt ? ["tar", "zstd", "age"] : ["age", "zstd", "tar"] }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    if index > 0 {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(AgePalette.textTertiary)
                    }
                    Text(step)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(step == "age" ? AgePalette.accent : AgePalette.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            step == "age" ? AgePalette.accent.opacity(0.12) : AgePalette.sunken,
                            in: Capsule()
                        )
                }
            }
            Text(isEncrypt ? "流式处理，不落地任何未加密的中间文件" : "流式解密并解压，私钥仅由 age 或 KeySentry 使用")
                .font(.system(size: 10))
                .foregroundStyle(AgePalette.textTertiary)
        }
    }
}
