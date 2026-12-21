import SwiftUI
import UniformTypeIdentifiers

struct ArchiveView: View {
    @Bindable var state: AppState
    @State private var isEnvironmentPresented = false

    private var isEncrypt: Bool { state.operation == .encrypt }

    var body: some View {
        ZStack {
            AgePalette.parchment
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    sourceCard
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
        .frame(minWidth: 700, idealWidth: 820, minHeight: 520, idealHeight: 600)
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

    // MARK: - Header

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
                Text(isEncrypt ? "把文件收进一份加密归档" : "从加密归档中安全取回文件")
                    .font(.system(size: 13))
                    .foregroundStyle(AgePalette.oliveGray)
            }

            Spacer(minLength: 12)

            operationSwitcher
            environmentButton
        }
    }

    private var operationSwitcher: some View {
        HStack(spacing: 2) {
            ForEach(ArchiveOperation.allCases) { operation in
                let isSelected = state.operation == operation
                Button {
                    state.setOperation(operation)
                } label: {
                    Label(operation.title, systemImage: operation == .encrypt ? "lock.fill" : "lock.open.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(isSelected ? AgePalette.ivory : AgePalette.charcoal)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(isSelected ? AgePalette.terracotta : .clear, in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .disabled(state.isRunning)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(AgePalette.sand, in: RoundedRectangle(cornerRadius: 10))
        .animation(.easeOut(duration: 0.15), value: state.operation)
    }

    private var environmentButton: some View {
        let ready = state.environmentStatus.allAvailable
        return Button {
            state.refreshEnvironment()
            isEnvironmentPresented.toggle()
        } label: {
            Image(systemName: ready ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(ready ? AgePalette.oliveGray : AgePalette.error)
                .frame(width: 34, height: 34)
                .background(AgePalette.sand, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .help(ready ? "环境检测：已就绪" : "环境检测：缺少工具")
        .accessibilityLabel("环境检测")
        .popover(isPresented: $isEnvironmentPresented, arrowEdge: .bottom) {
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

    // MARK: - Source (drop zone + input list)

    /// Drop zone and input list share one card: empty shows the drop prompt,
    /// populated shows the list, and the whole card stays a drop target either way.
    private var sourceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                sectionTitle(isEncrypt ? "待打包内容" : "待解密归档")
                if !state.inputs.isEmpty {
                    Text("\(state.inputs.count) 项")
                        .font(.system(size: 11))
                        .foregroundStyle(AgePalette.stoneGray)
                }
                Spacer()
                if !state.inputs.isEmpty {
                    Button("清空") { state.inputs.removeAll() }
                        .buttonStyle(.borderless)
                        .foregroundStyle(AgePalette.oliveGray)
                        .disabled(state.isRunning)
                }
                Button { state.chooseInputFiles() } label: {
                    Label(isEncrypt ? "添加文件" : (state.inputs.isEmpty ? "选择归档" : "更换归档"), systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(state.isRunning)
            }

            if state.inputs.isEmpty {
                dropPrompt
            } else {
                inputRows
            }
        }
        .ageCard(highlighted: state.isDropTargeted)
        .onDrop(of: [UTType.fileURL], isTargeted: $state.isDropTargeted) { providers in
            guard !state.isRunning else { return false }
            for provider in providers {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                    guard let data, let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                    Task { @MainActor in state.addFiles([url]) }
                }
            }
            return true
        }
    }

    private var dropPrompt: some View {
        HStack(spacing: 14) {
            Image(systemName: state.isDropTargeted ? "arrow.down.circle.fill" : "tray.and.arrow.down.fill")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(state.isDropTargeted ? AgePalette.terracotta : AgePalette.stoneGray)
                .frame(width: 36)

            VStack(alignment: .leading, spacing: 3) {
                Text(isEncrypt ? "拖入文件或文件夹" : "拖入 .age 归档文件")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AgePalette.nearBlack)
                Text(isEncrypt ? "可添加多个项目，会一起打包为 tar.zst 后加密" : "每次解密一个归档，内容解压到独立文件夹")
                    .font(.system(size: 12))
                    .foregroundStyle(AgePalette.oliveGray)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 84)
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .stroke(
                    state.isDropTargeted ? AgePalette.terracotta : AgePalette.borderWarm,
                    style: StrokeStyle(lineWidth: 1, dash: [6, 5])
                )
        }
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onTapGesture { if !state.isRunning { state.chooseInputFiles() } }
    }

    private var inputRows: some View {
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
                    .disabled(state.isRunning)
                    .accessibilityLabel("移除 \(url.lastPathComponent)")
                }
                .padding(.vertical, 6)
                if index < state.inputs.count - 1 { Divider().overlay(AgePalette.borderCream) }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 2)
        .background(Color.white.opacity(0.72), in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).stroke(AgePalette.borderWarm, lineWidth: 1) }
    }

    // MARK: - Configuration

    private var configuration: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(isEncrypt ? "加密设置" : "解密设置")

            if isEncrypt {
                settingRow(label: "age 公钥", hint: "以 age1 开头") {
                    TextField("age1...", text: $state.recipient)
                        .font(.system(size: 12, design: .monospaced))
                        .textFieldStyle(.plain)
                        .ageFieldSurface()
                }
            } else {
                settingRow(label: "age 私钥", hint: "只读取本地文件") {
                    pathField(state.identityURL?.path, placeholder: "未选择私钥文件") {
                        state.chooseIdentityFile()
                    }
                }
            }

            settingRow(label: "输出目录", hint: isEncrypt ? "归档写入此目录" : "自动创建同名文件夹") {
                pathField(state.outputFolder.path, placeholder: "") { state.chooseOutputFolder() }
            }

            if isEncrypt {
                settingRow(label: "归档文件名", hint: "建议保留扩展名") {
                    TextField("archive.tar.zst.age", text: $state.outputName)
                        .font(.system(size: 12, design: .monospaced))
                        .textFieldStyle(.plain)
                        .ageFieldSurface()
                }
            } else if let extractionURL = state.extractionURL {
                settingRow(label: "解压到", hint: "由归档名生成") {
                    Text(extractionURL.path)
                        .font(.system(size: 11, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(AgePalette.oliveGray)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .ageFieldSurface(muted: true)
                }
            }
        }
        .disabled(state.isRunning)
        .ageCard()
    }

    private func pathField(_ path: String?, placeholder: String, choose: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Text(path ?? placeholder)
                .font(.system(size: 11, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(path == nil ? AgePalette.stoneGray : AgePalette.nearBlack)
            Spacer(minLength: 4)
            Button("选择", action: choose)
                .buttonStyle(.borderless)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(AgePalette.terracotta)
        }
        .ageFieldSurface()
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
            .frame(width: 104, alignment: .leading)
            content()
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.custom("Georgia", size: 17).weight(.medium))
            .foregroundStyle(AgePalette.nearBlack)
    }

    // MARK: - Action bar

    private var actionBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let resultMessage = state.resultMessage {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(AgePalette.terracotta)
                    Text(resultMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(AgePalette.nearBlack)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 8)
                    Button("在 Finder 中显示") { state.revealOutput() }
                        .buttonStyle(.borderless)
                        .foregroundStyle(AgePalette.terracotta)
                }
                .padding(10)
                .background(AgePalette.terracotta.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            }

            HStack(spacing: 12) {
                if state.isRunning {
                    ProgressView(value: state.progress)
                        .progressViewStyle(.linear)
                    Text(state.phase)
                        .font(.system(size: 11))
                        .foregroundStyle(AgePalette.oliveGray)
                        .lineLimit(1)
                    Button("取消") { state.cancel() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                } else {
                    Label(isEncrypt ? "tar → zstd → age 流式处理，不留未加密中间文件" : "age → zstd → tar 流式恢复", systemImage: "info.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(AgePalette.stoneGray)
                        .lineLimit(1)

                    Spacer(minLength: 12)

                    if let blocker = state.startBlocker {
                        Text(blocker)
                            .font(.system(size: 11))
                            .foregroundStyle(state.environmentStatus.allAvailable ? AgePalette.oliveGray : AgePalette.error)
                            .lineLimit(1)
                    }

                    Button { state.start() } label: {
                        Label(isEncrypt ? "开始加密" : "开始解压", systemImage: isEncrypt ? "lock.fill" : "arrow.down.to.line")
                            .frame(minWidth: 104)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AgePalette.terracotta)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(state.startBlocker != nil)
                }
            }
        }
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
    func ageCard(highlighted: Bool = false) -> some View {
        padding(16)
            .background(highlighted ? AgePalette.terracotta.opacity(0.06) : AgePalette.ivory, in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .stroke(highlighted ? AgePalette.terracotta : AgePalette.borderCream, lineWidth: highlighted ? 1.5 : 1)
            }
    }

    func ageFieldSurface(muted: Bool = false) -> some View {
        padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background(muted ? AgePalette.parchment : Color.white.opacity(0.72), in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).stroke(AgePalette.borderWarm, lineWidth: 1) }
    }
}
