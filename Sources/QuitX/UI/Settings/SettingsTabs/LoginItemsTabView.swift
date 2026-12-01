import AppKit
import SwiftUI

struct LoginItemsTabView: View {
    @ObservedObject var model: LaunchItemsModel

    var body: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 0) {
                toolbar
                    .padding(.bottom, 10)

                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                if let message = model.message {
                    Divider()
                    Label(message.text, systemImage: message.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color(nsColor: message.isError ? .systemRed : .systemGreen))
                        .lineLimit(2)
                        .padding(.vertical, 10)
                }
            }
            .accessibilityHidden(model.pendingRemoval != nil)

            if let item = model.pendingRemoval {
                QuitConfirmationOverlay(
                    title: "Remove \(item.plistURL.lastPathComponent)?",
                    subtitle: item.domain.needsAdministrator
                        ? "\(item.displayName) stops now and the file is deleted. This needs an administrator and can't be undone. The app may add it back the next time it runs."
                        : "\(item.displayName) stops now and the file moves to the Trash. The app may add it back the next time it runs.",
                    confirmTitle: item.domain.needsAdministrator ? "Delete" : "Move to Trash",
                    systemImage: "trash.fill",
                    isForced: true,
                    style: .settings,
                    cardWidth: 330,
                    onConfirm: { model.removeConfirmed() },
                    onCancel: { model.pendingRemoval = nil }
                )
            }
        }
        .frame(width: SettingsTab.contentWidth, alignment: .topLeading)
        .onAppear { model.refreshIfNeeded() }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            toggle("Only show items whose app is gone", isOn: $model.showOrphansOnly)
            Spacer()
            Button("Open Login Items Settings") {
                LaunchAtLoginService.shared.openLoginItemsSettings()
            }
            .buttonStyle(UninstallSecondaryButtonStyle())
            .help("Apps that register with macOS directly are listed under General ▸ Login Items & Extensions.")
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.phase == .idle || (model.phase == .scanning && model.items.isEmpty) {
            VStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Reading launch agents and daemons…")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            if model.visibleItems.isEmpty {
                SettingsInlineNote(
                    symbol: "checkmark.seal",
                    title: model.showOrphansOnly ? "No orphaned items" : "No third-party launch items",
                    detail: model.showOrphansOnly
                        ? "Every launch agent and daemon still points at a program that exists."
                        : "Nothing outside macOS starts from the launch agent or daemon folders."
                )
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(model.grouped(), id: \.domain) { group in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(group.domain.title)
                                        .font(.system(size: 11.5, weight: .semibold))
                                    Text(group.domain.detail)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Color.secondary)
                                }
                                VStack(spacing: 0) {
                                    ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                                        if index > 0 { Divider().padding(.leading, 40) }
                                        LaunchItemRow(
                                            item: item,
                                            isBusy: model.busy.contains(item.id),
                                            onToggle: { model.setEnabled($0, item) },
                                            onRemove: { model.confirmRemoval(item) }
                                        )
                                    }
                                }
                                .background(QuitXTheme.cardBackground, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                                )
                            }
                        }
                    }
                    .padding(.bottom, 12)
                }
            }
        }
    }
}

private struct LaunchItemRow: View {
    let item: LaunchItem
    let isBusy: Bool
    let onToggle: (Bool) -> Void
    let onRemove: () -> Void

    private var statusText: String {
        if item.isDisabled { return "Off" }
        switch item.state {
        case .running: return "Running"
        case .loaded: return "Loaded"
        case .notLoaded: return "Not loaded"
        }
    }

    private var statusColor: Color {
        if item.isDisabled { return .secondary }
        switch item.state {
        case .running: return Color(nsColor: .systemGreen)
        case .loaded: return QuitXTheme.accent
        case .notLoaded: return .secondary
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let url = item.ownerURL {
                    AppIconView(bundleId: nil, url: url, size: 22, cornerRadius: 5)
                } else {
                    Image(systemName: item.isOrphan ? "questionmark.app.dashed" : "gearshape.2")
                        .font(.system(size: 14))
                        .foregroundStyle(item.isOrphan ? Color(nsColor: .systemOrange) : Color.secondary)
                }
            }
            .frame(width: 22, height: 22)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.displayName)
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                    if item.isOrphan {
                        Text("App gone")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color(nsColor: .systemOrange))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color(nsColor: .systemOrange).opacity(0.14), in: Capsule())
                    }
                }
                Text(item.label)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(item.program ?? item.plistURL.path)
            }

            Spacer(minLength: 8)

            Text(statusText)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(statusColor)
                .frame(width: 64, alignment: .trailing)

            if isBusy {
                ProgressView().controlSize(.small).frame(width: 34)
            } else {
                Button {
                    onToggle(item.isDisabled)
                } label: {
                    SettingsSwitchIndicator(isOn: !item.isDisabled)
                }
                .buttonStyle(.plain)
                .disabled(!item.canChange)
                .help(item.isDisabled ? "Let it start automatically" : "Stop it and keep it from starting")
                .accessibilityLabel(item.isDisabled ? "Turn on \(item.displayName)" : "Turn off \(item.displayName)")
            }

            Menu {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([item.plistURL])
                }
                if let program = item.program, !item.isOrphan {
                    Button("Show Program in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: program)])
                    }
                }
                Divider()
                Button("Remove…", role: .destructive) { onRemove() }
                    .disabled(!item.canChange || isBusy)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("More for \(item.displayName)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }
}
