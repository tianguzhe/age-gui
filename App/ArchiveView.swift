import SwiftUI
import UniformTypeIdentifiers

struct ArchiveView: View {
    @Bindable var state: AppState
    @State private var isEnvironmentPresented = false

    var body: some View {
        ZStack {
            AgePalette.parchment
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    workflowBar
                    dropZone
                    inputList
                    configuration
                    actionBar
                }
                .frame(maxWidth: 820)
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
        .frame(minWidth: 700, idealWidth: 820, minHeight: 560, idealHeight: 640)
        .tint(AgePalette.terracotta)
        .alert("无法完成操作", isPresented: Binding(
            get: { state.errorMessage != nil },
            set: { if !$0 { state.errorMessage = nil } }
        )) {
            Button("好") { state.errorMessage = nil }
        } message: {
            Text(state.errorMessage ?? "未知错误")
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "archivebox.fill")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(AgePalette.ivory)
                .frame(width: 38, height: 38)
                .background(AgePalette.terracotta, in: RoundedRectangle(cornerRadius: 11))

            VStack(alignment: .leading, spacing: 2) {
                Text("Age Archive")
                    .font(.custom("Georgia", size: 24).weight(.medium))
                    .foregroundStyle(AgePalette.nearBlack)
                Text(state.operation == .encrypt ? "把文件收进一份加密归档" : "从加密归档中安全取回文件")
                    .font(.system(size: 13))
                    .foregroundStyle(AgePalette.oliveGray)
            }

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                environmentButton
                if state.isRunning {
                    statusBadge(title: state.phase, systemImage: "arrow.triangle.2.circlepath")
                } else if state.resultMessage != nil {
                    statusBadge(title: "已完成", systemImage: "checkmark.circle.fill")
                }
            }
        }
    }

    private var environmentButton: some View {
        Button {
            state.refreshEnvironment()
            isEnvironmentPresented.toggle()
        } label: {
            Label("环境检测", systemImage: state.environmentStatus.allAvailable ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .foregroundStyle(state.environmentStatus.allAvailable ? AgePalette.charcoal : AgePalette.terracotta)
        .popover(isPresented: $isEnvironmentPresented, arrowEdge: .top) {
            environmentPopover
        }
    }

    private var environmentPopover: some View {
        VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 3) {
                Text("运行环境")
                    .font(.custom("Georgia", size: 19).weight(.medium))
                    .foregroundStyle(AgePalette.nearBlack)
                Text("加密和解密需要以下命令行工具。")
                    .font(.system(size: 12))
                    .foregroundStyle(AgePalette.oliveGray)
            }

            VStack(spacing: 0) {
                ForEach(state.environmentStatus.tools) { status in
                    HStack(spacing: 9) {
                        Image(systemName: status.isAvailable ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(status.isAvailable ? AgePalette.terracotta : AgePalette.error)
                        Text(status.tool.displayName)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(AgePalette.nearBlack)
                        Spacer(minLength: 8)
                        Text(status.path ?? "未找到")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(status.isAvailable ? AgePalette.stoneGray : AgePalette.error)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .padding(.vertical, 6)
                    if status.id != state.environmentStatus.tools.last?.id {
                        Divider().overlay(AgePalette.borderCream)
                    }
                }
            }

            HStack(spacing: 8) {
                Image(systemName: state.environmentStatus.allAvailable ? "checkmark.shield" : "info.circle")
                    .foregroundStyle(state.environmentStatus.allAvailable ? AgePalette.terracotta : AgePalette.oliveGray)
                Text(state.environmentStatus.allAvailable ? "环境已就绪" : "请安装缺少的工具")
                    .font(.system(size: 12))
                    .foregroundStyle(AgePalette.oliveGray)
                Spacer(minLength: 4)
                Button("重新检测") { state.refreshEnvironment() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(16)
        .frame(width: 330)
        .background(AgePalette.ivory)
    }

    private var workflowBar: some View {
        HStack(spacing: 10) {
            Text("操作")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AgePalette.stoneGray)
                .textCase(.uppercase)
                .tracking(0.4)

            HStack(spacing: 2) {
                ForEach(ArchiveOperation.allCases) { operation in
                    let isSelected = state.operation == operation
                    Button {
                        state.setOperation(operation)
                    } label: {
                        Label(operation.title, systemImage: operation == .encrypt ? "lock.fill" : "lock.open.fill")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(isSelected ? AgePalette.ivory : AgePalette.charcoal)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(isSelected ? AgePalette.terracotta : .clear, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .disabled(state.isRunning)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(3)
            .background(AgePalette.sand, in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AgePalette.ivory, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(AgePalette.borderCream, lineWidth: 1) }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var dropZone: some View {
        HStack(spacing: 16) {
            Image(systemName: state.isDropTargeted ? "arrow.down.circle.fill" : "tray.and.arrow.down.fill")
                .font(.system(size: 29, weight: .medium))
                .foregroundStyle(state.isDropTargeted ? AgePalette.terracotta : AgePalette.oliveGray)
                .frame(width: 42)

            VStack(alignment: .leading, spacing: 4) {
                Text(state.operation == .encrypt ? "拖入文件或文件夹" : "拖入 .age 归档文件")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AgePalette.nearBlack)
                Text(state.operation == .encrypt ? "多个项目会自动打包为 tar.zst 后加密" : "选择对应的 age 私钥，文件会解压到独立文件夹")
                    .font(.system(size: 12))
                    .foregroundStyle(AgePalette.oliveGray)
                    .lineLimit(1)
            }

            Spacer(minLength: 10)

            Button { state.chooseInputFiles() } label: {
                Label(state.operation == .encrypt ? "选择文件" : "选择归档", systemImage: "folder")
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
        }
        .frame(maxWidth: .infinity, minHeight: 106)
        .padding(.horizontal, 18)
        .background(state.isDropTargeted ? AgePalette.terracotta.opacity(0.10) : AgePalette.ivory, in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .stroke(
                    state.isDropTargeted ? AgePalette.terracotta : AgePalette.borderWarm,
                    style: StrokeStyle(lineWidth: state.isDropTargeted ? 2 : 1, dash: [7, 6])
                )
        }
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onDrop(of: [UTType.fileURL], isTargeted: $state.isDropTargeted) { providers in
            for provider in providers {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                    guard let data, let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                    Task { @MainActor in state.addFiles([url]) }
                }
            }
            return true
        }
    }

    private var inputList: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(state.operation == .encrypt ? "待打包内容" : "待解密归档")
                    .font(.custom("Georgia", size: 18).weight(.medium))
                    .foregroundStyle(AgePalette.nearBlack)
                Text(state.inputs.isEmpty ? "尚未添加" : "(state.inputs.count) 项")
                    .font(.system(size: 11))
                    .foregroundStyle(AgePalette.stoneGray)
                Spacer()
                if !state.inputs.isEmpty {
                    Button("清空") { state.inputs.removeAll() }
                        .buttonStyle(.borderless)
                        .foregroundStyle(AgePalette.oliveGray)
                }
            }

            if state.inputs.isEmpty {
                Label("添加内容后会显示在这里", systemImage: "tray")
                    .font(.system(size: 12))
                    .foregroundStyle(AgePalette.stoneGray)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(state.inputs.enumerated()), id: \.element) { index, url in
                        HStack(spacing: 10) {
                            Image(systemName: url.hasDirectoryPath ? "folder.fill" : "doc.fill")
                                .foregroundStyle(url.hasDirectoryPath ? AgePalette.terracotta : AgePalette.oliveGray)
                                .frame(width: 20)
                            Text(url.lastPathComponent)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(AgePalette.nearBlack)
                                .lineLimit(1)
                            Text(url.deletingLastPathComponent().path)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(AgePalette.stoneGray)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 6)
                            Button { state.removeInput(url) } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(AgePalette.stoneGray)
                            .accessibilityLabel("移除 \(url.lastPathComponent)")
                        }
                        .padding(.vertical, 4)
                        if index < state.inputs.count - 1 { Divider().overlay(AgePalette.borderCream) }
                    }
                }
            }
        }
        .padding(14)
        .background(AgePalette.ivory, in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).stroke(AgePalette.borderCream, lineWidth: 1) }
    }

    private var configuration: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(state.operation == .encrypt ? "加密设置" : "解密设置")
                .font(.custom("Georgia", size: 18).weight(.medium))
                .foregroundStyle(AgePalette.nearBlack)

            if state.operation == .encrypt {
                settingRow(label: "age 公钥", hint: "以 age1 开头") {
                    TextField("age1...", text: $state.recipient)
                        .font(.system(size: 12, design: .monospaced))
                        .ageTextField()
                }
            } else {
                settingRow(label: "age 私钥", hint: "只读取本地文件") {
                    HStack(spacing: 8) {
                        Text(state.identityURL?.path ?? "未选择私钥文件")
                            .font(.system(size: 11, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(state.identityURL == nil ? AgePalette.stoneGray : AgePalette.nearBlack)
                        Spacer(minLength: 4)
                        Button("选择") { state.chooseIdentityFile() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    .ageFieldSurface()
                }
            }

            settingRow(label: "输出目录", hint: state.operation == .decrypt ? "自动创建同名文件夹" : "归档写入此目录") {
                HStack(spacing: 8) {
                    Text(state.outputFolder.path)
                        .font(.system(size: 11, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(AgePalette.nearBlack)
                    Spacer(minLength: 4)
                    Button("选择") { state.chooseOutputFolder() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                .ageFieldSurface()
            }

            if state.operation == .decrypt, let extractionURL = state.extractionURL {
                settingRow(label: "实际解压目录", hint: "完成后可查看") {
                    Text(extractionURL.path)
                        .font(.system(size: 11, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(AgePalette.oliveGray)
                        .ageFieldSurface()
                }
            }

            if state.operation == .encrypt {
                settingRow(label: "归档文件名", hint: "建议保留扩展名") {
                    TextField("archive.tar.zst.age", text: $state.outputName)
                        .font(.system(size: 12, design: .monospaced))
                        .ageTextField()
                }
            }

            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "info.circle")
                    .foregroundStyle(AgePalette.terracotta)
                Text(state.operation == .encrypt ? "tar → zstd → age 流式处理，不留下未加密中间文件。" : "age → zstd → tar 流式恢复到独立文件夹。")
                    .font(.system(size: 11))
                    .foregroundStyle(AgePalette.oliveGray)
            }
        }
        .padding(14)
        .background(AgePalette.ivory, in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).stroke(AgePalette.borderCream, lineWidth: 1) }
    }

    private func settingRow(label: String, hint: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AgePalette.charcoal)
                Text(hint)
                    .font(.system(size: 10))
                    .foregroundStyle(AgePalette.stoneGray)
            }
            .frame(width: 118, alignment: .leading)
            content()
        }
    }

    private var actionBar: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let resultMessage = state.resultMessage {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(AgePalette.terracotta)
                    Text(resultMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(AgePalette.nearBlack)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Button("在 Finder 中显示") { state.revealOutput() }
                        .buttonStyle(.borderless)
                        .foregroundStyle(AgePalette.terracotta)
                }
                .padding(10)
                .background(AgePalette.terracotta.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            }

            HStack(spacing: 10) {
                if state.isRunning {
                    ProgressView(value: state.progress)
                        .progressViewStyle(.linear)
                    Text(state.phase)
                        .font(.system(size: 11))
                        .foregroundStyle(AgePalette.oliveGray)
                    Button("取消") { state.cancel() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                } else {
                    Spacer()
                    Button { state.start() } label: {
                        Label(state.operation == .encrypt ? "开始加密" : "开始解压", systemImage: state.operation == .encrypt ? "lock.fill" : "arrow.down.to.line")
                            .frame(minWidth: 112)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AgePalette.terracotta)
                    .controlSize(.regular)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!state.environmentStatus.allAvailable || (state.operation == .encrypt ? (state.inputs.isEmpty || state.recipient.isEmpty) : (state.inputs.count != 1 || state.identityURL == nil)))
                }
            }
        }
    }

    private func statusBadge(title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(AgePalette.charcoal)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(AgePalette.sand, in: Capsule())
    }
}

private enum AgePalette {
    static let parchment = Color(red: 245 / 255, green: 244 / 255, blue: 237 / 255)
    static let ivory = Color(red: 250 / 255, green: 249 / 255, blue: 245 / 255)
    static let sand = Color(red: 232 / 255, green: 230 / 255, blue: 220 / 255)
    static let terracotta = Color(red: 201 / 255, green: 100 / 255, blue: 66 / 255)
    static let nearBlack = Color(red: 20 / 255, green: 20 / 255, blue: 19 / 255)
    static let charcoal = Color(red: 77 / 255, green: 76 / 255, blue: 72 / 255)
    static let oliveGray = Color(red: 94 / 255, green: 93 / 255, blue: 89 / 255)
    static let stoneGray = Color(red: 135 / 255, green: 134 / 255, blue: 127 / 255)
    static let borderCream = Color(red: 240 / 255, green: 238 / 255, blue: 230 / 255)
    static let borderWarm = Color(red: 232 / 255, green: 230 / 255, blue: 220 / 255)
    static let error = Color(red: 181 / 255, green: 51 / 255, blue: 51 / 255)
}

private extension View {
    func ageFieldSurface() -> some View {
        padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.72), in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).stroke(AgePalette.borderWarm, lineWidth: 1) }
    }

    func ageTextField() -> some View {
        textFieldStyle(.plain)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.72), in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).stroke(AgePalette.borderWarm, lineWidth: 1) }
    }
}
