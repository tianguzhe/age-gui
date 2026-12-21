import SwiftUI
import UniformTypeIdentifiers

struct ArchiveView: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    operationPicker
                    dropZone
                    inputList
                    configuration
                    actionBar
                }
                .padding(28)
            }
        }
        .frame(minWidth: 700, minHeight: 620)
        .alert("无法完成操作", isPresented: Binding(
            get: { state.errorMessage != nil },
            set: { if !$0 { state.errorMessage = nil } }
        )) {
            Button("好") { state.errorMessage = nil }
        } message: {
            Text(state.errorMessage ?? "未知错误")
        }
    }

    private var operationPicker: some View {
        Picker("操作", selection: Binding(
            get: { state.operation },
            set: { state.setOperation($0) }
        )) {
            ForEach(ArchiveOperation.allCases) { operation in
                Text(operation.title).tag(operation)
            }
        }
        .pickerStyle(.segmented)
    }

    private var header: some View {
        HStack {
            Image(systemName: "archivebox.fill")
                .font(.title2)
                .foregroundStyle(.blue)
            VStack(alignment: .leading, spacing: 2) {
                Text("Age Archive")
                    .font(.title2.weight(.semibold))
                Text(state.operation == .encrypt ? "tar.zst 打包与 age 加密" : "age 解密与 tar.zst 解压")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if state.isRunning {
                ProgressView(value: state.progress)
                    .frame(width: 130)
                Text(state.phase)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 18)
    }

    private var dropZone: some View {
        VStack(spacing: 10) {
            Image(systemName: state.isDropTargeted ? "arrow.down.circle.fill" : "tray.and.arrow.down")
                .font(.system(size: 38))
                .foregroundStyle(state.isDropTargeted ? .blue : .secondary)
            Text(state.operation == .encrypt ? "拖入文件或文件夹" : "拖入 .tar.zst.age 文件")
                .font(.headline)
            Text(state.operation == .encrypt ? "支持多个项目，完成后会生成一个 .tar.zst.age 文件" : "选择 age 私钥后解压到指定目录")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 145)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .stroke(state.isDropTargeted ? .blue : .secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1.5, dash: [7]))
        }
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
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(state.operation == .encrypt ? "待打包内容" : "待解密归档")
                    .font(.headline)
                Spacer()
                Text("\(state.inputs.count) 项")
                    .foregroundStyle(.secondary)
            }
            if state.inputs.isEmpty {
                Text("还没有添加内容")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                ForEach(state.inputs, id: \.self) { url in
                    HStack(spacing: 10) {
                        Image(systemName: url.hasDirectoryPath ? "folder.fill" : "doc.fill")
                            .foregroundStyle(url.hasDirectoryPath ? .orange : .blue)
                        Text(url.lastPathComponent)
                            .lineLimit(1)
                        Spacer()
                        Button("移除") { state.removeInput(url) }
                            .buttonStyle(.borderless)
                    }
                    .padding(.vertical, 5)
                }
            }
        }
    }

    private var configuration: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(state.operation == .encrypt ? "加密设置" : "解密设置")
                .font(.headline)
            if state.operation == .encrypt {
                LabeledContent("age 公钥") {
                    TextField("age1...", text: $state.recipient)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                }
            } else {
                LabeledContent("age 私钥") {
                    HStack {
                        Text(state.identityURL?.path ?? "未选择私钥文件")
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(state.identityURL == nil ? .secondary : .primary)
                        Button("选择") { state.chooseIdentityFile() }
                    }
                }
            }
            LabeledContent("输出目录") {
                HStack {
                    Text(state.outputFolder.path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                    Button("选择") { state.chooseOutputFolder() }
                }
            }
            if state.operation == .decrypt, let extractionURL = state.extractionURL {
                LabeledContent("实际解压目录") {
                    Text(extractionURL.path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                }
            }
            if state.operation == .encrypt {
                LabeledContent("文件名") {
                    TextField("archive.tar.zst.age", text: $state.outputName)
                        .textFieldStyle(.roundedBorder)
                }
            }
            Text(state.operation == .encrypt ? "程序通过 tar → zstd → age 流式处理，不会在磁盘留下未加密的中间归档。" : "程序通过 age → zstd → tar 流式恢复文件。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var actionBar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if let resultMessage = state.resultMessage {
                    HStack(spacing: 8) {
                        Label(resultMessage, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.callout)
                        Button("在 Finder 中显示") { state.revealOutput() }
                            .buttonStyle(.link)
                    }
                }
                Spacer()
                if state.isRunning {
                    Button("取消") { state.cancel() }
                        .keyboardShortcut(.cancelAction)
                } else {
                    Button(state.operation == .encrypt ? "开始加密" : "开始解压") { state.start() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(state.operation == .encrypt ? (state.inputs.isEmpty || state.recipient.isEmpty) : (state.inputs.count != 1 || state.identityURL == nil))
                }
            }
            if state.isRunning {
                ProgressView(value: state.progress)
            }
        }
    }
}
