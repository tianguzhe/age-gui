import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Drop zone and input list share one panel: empty shows the drop prompt,
/// populated shows the list, and the whole panel stays a drop target either way.
struct SourcePanel: View {
    @Bindable var state: AppState

    private var isEncrypt: Bool { state.operation == .encrypt }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if state.inputs.isEmpty {
                DropPrompt(isEncrypt: isEncrypt, isTargeted: state.isDropTargeted) {
                    if !state.isRunning { state.chooseInputFiles() }
                }
                .transition(.opacity)
            } else {
                inputList
                    .transition(.opacity)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ageCard(highlighted: state.isDropTargeted && !state.inputs.isEmpty)
        .animation(.easeOut(duration: 0.18), value: state.inputs)
        .animation(.easeOut(duration: 0.15), value: state.isDropTargeted)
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

    private var header: some View {
        PanelTitle(title: isEncrypt ? "待打包内容" : "待解密归档") {
            if !state.inputs.isEmpty {
                Text("\(state.inputs.count) 项")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(AgePalette.textSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(AgePalette.sunken, in: Capsule())
            }
            Spacer()
            if !state.inputs.isEmpty {
                Button("清空") { state.inputs.removeAll() }
                    .buttonStyle(.borderless)
                    .foregroundStyle(AgePalette.textSecondary)
            }
            Button { state.chooseInputFiles() } label: {
                Label(isEncrypt ? "添加" : (state.inputs.isEmpty ? "选择归档" : "更换归档"),
                      systemImage: isEncrypt ? "plus" : "doc.badge.arrow.up")
            }
            .controlSize(.small)
        }
        .disabled(state.isRunning)
    }

    private var inputList: some View {
        VStack(spacing: 8) {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(state.inputs, id: \.self) { url in
                        InputRow(url: url, isRemovable: !state.isRunning) {
                            state.removeInput(url)
                        }
                    }
                }
                .padding(4)
            }
            .scrollIndicators(.automatic)
            .background(AgePalette.field, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(AgePalette.border) }

            Label(isEncrypt ? "继续拖入可追加更多文件或文件夹" : "拖入另一个 .age 文件即可替换",
                  systemImage: "arrow.down.doc")
                .font(.system(size: 11))
                .foregroundStyle(AgePalette.textTertiary)
                .frame(maxWidth: .infinity)
        }
    }
}

private struct DropPrompt: View {
    let isEncrypt: Bool
    let isTargeted: Bool
    let choose: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: isTargeted ? "arrow.down.circle.fill" : (isEncrypt ? "tray.and.arrow.down.fill" : "lock.doc.fill"))
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(isTargeted ? AgePalette.onAccent : AgePalette.accent)
                .frame(width: 68, height: 68)
                .background(isTargeted ? AgePalette.accent : AgePalette.accent.opacity(0.12), in: Circle())
                .scaleEffect(isTargeted ? 1.08 : 1)
                .contentTransition(.symbolEffect(.replace))

            VStack(spacing: 5) {
                Text(isTargeted ? "松开以添加" : (isEncrypt ? "拖入文件或文件夹" : "拖入 .age 归档文件"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AgePalette.textPrimary)
                Text(isEncrypt ? "可添加多个项目，会一起打包为 tar.zst 后加密" : "每次解密一个归档，内容解压到独立文件夹")
                    .font(.system(size: 12))
                    .foregroundStyle(AgePalette.textSecondary)
                    .multilineTextAlignment(.center)
            }

            Button(isEncrypt ? "或点击选择文件…" : "或点击选择归档…", action: choose)
                .buttonStyle(.borderless)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AgePalette.accent)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isTargeted ? AgePalette.accent.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    isTargeted ? AgePalette.accent : AgePalette.border,
                    style: StrokeStyle(lineWidth: isTargeted ? 1.5 : 1.2, dash: [7, 5])
                )
        }
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture(perform: choose)
    }
}

private struct InputRow: View {
    let url: URL
    let isRemovable: Bool
    let remove: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 1) {
                Text(url.lastPathComponent)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AgePalette.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(url.deletingLastPathComponent().path.abbreviatingHome)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(AgePalette.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 6)

            Button(action: remove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .symbolRenderingMode(.hierarchical)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(AgePalette.textTertiary)
            .opacity(isHovered && isRemovable ? 1 : 0)
            .disabled(!isRemovable)
            .help("移除")
            .accessibilityLabel("移除 \(url.lastPathComponent)")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(isHovered ? AgePalette.sunken.opacity(0.7) : .clear, in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .help(url.path)
    }
}
