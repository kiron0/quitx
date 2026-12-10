import AppKit
import SwiftUI

struct KeepAwakeTabView: View {
    @EnvironmentObject private var configStore: ConfigStore
    @ObservedObject private var service = KeepAwakeService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            statusCard

            row(label: "Keep awake:") {
                SettingsChoiceTiles(selection: Binding(
                    get: { Optional<KeepAwakeService.Duration>.none },
                    set: { duration in
                        if let duration { service.start(duration) }
                    }
                ), options: KeepAwakeService.Duration.choices.map {
                    SettingsChoiceOption<KeepAwakeService.Duration?>(
                        value: $0,
                        title: $0.minutes == nil ? "Until Off" : $0.title.replacingOccurrences(of: "Minutes", with: "min").replacingOccurrences(of: "Hours", with: "hr").replacingOccurrences(of: "Hour", with: "hr"),
                        symbol: $0.minutes == nil ? "infinity" : "timer"
                    )
                })
            } help: {
                HelpPopoverButton(text: "Stops your Mac from going to sleep on its own. Closing the lid still sleeps a MacBook unless an external display is connected.")
            }

            row(label: "Display:") {
                toggle("Keep the display on too", isOn: Binding(
                    get: { configStore.config.keepAwakeDisplay },
                    set: { service.setKeepDisplayOn($0) }
                ))
            } help: {
                HelpPopoverButton(text: "Off: the screen can still dim and turn off, but the Mac keeps running. On: the screen stays on as well.")
            }

            Text("A cup appears in the menu bar while Keep Awake is on. Click it to change or stop the session. You can also use the right-click menu or a shortcut in Shortcuts.")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var statusCard: some View {
        HStack(spacing: 12) {
            Image(systemName: service.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(service.isActive ? QuitXTheme.accent : Color.secondary)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(service.isActive ? "Your Mac is staying awake" : "Your Mac can sleep normally")
                    .font(.system(size: 13, weight: .semibold))
                Text(service.isActive ? service.statusText + (service.keepsDisplayOn ? ", display on" : "") : "Choose how long to stay awake below.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                if let error = service.errorMessage {
                    Text(error)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color(nsColor: .systemRed))
                }
            }
            Spacer()
            if service.isActive {
                Button("Turn Off") { service.stop() }
                    .buttonStyle(UninstallSecondaryButtonStyle())
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
    }
}

@MainActor
final class AppUpdatesViewModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case checking(String)
        case ready
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var updates: [AppUpdate] = []
    @Published private(set) var checkedCount = 0
    @Published private(set) var homebrewInstalled = AppUpdateScanner.brewExecutable() != nil
    @Published private(set) var upgrading: Set<String> = []
    @Published var message: String?
    @Published private(set) var checkedAt: Date?
    private var task: Task<Void, Never>?

    func check() {
        task?.cancel()
        message = nil
        phase = .checking("Looking at installed apps…")
        task = Task { [weak self] in
            let apps = await Task.detached(priority: .userInitiated) { AppUpdateScanner.installedApps() }.value
            guard let self, !Task.isCancelled else { return }
            self.checkedCount = apps.count
            self.phase = .checking("Checking \(apps.count) apps for updates…")
            async let brew = AppUpdateScanner.checkHomebrew()
            async let sparkle = AppUpdateScanner.checkSparkle(apps)
            async let store = AppUpdateScanner.checkAppStore(apps)
            let (brewUpdates, sparkleUpdates, storeUpdates) = await (brew, sparkle, store)
            guard !Task.isCancelled else { return }
            self.homebrewInstalled = brewUpdates != nil
            self.updates = AppUpdateScanner.merge(homebrew: brewUpdates ?? [], sparkle: sparkleUpdates, appStore: storeUpdates)
            self.checkedAt = Date()
            self.phase = .ready
        }
    }

    func upgrade(_ update: AppUpdate) {
        guard let token = update.caskToken, !upgrading.contains(update.id) else { return }
        upgrading.insert(update.id)
        message = nil
        Task { [weak self] in
            let error = await AppUpdateScanner.upgradeCask(token)
            guard let self else { return }
            self.upgrading.remove(update.id)
            if let error {
                self.message = "\(update.name): \(error)"
            } else {
                self.updates.removeAll { $0.id == update.id }
                self.message = "\(update.name) updated to \(update.latestVersion)."
            }
        }
    }

    func updates(for source: AppUpdate.Source) -> [AppUpdate] {
        updates.filter { $0.source == source }
    }
}

struct AppUpdatesTabView: View {
    @ObservedObject var model: AppUpdatesViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            switch model.phase {
            case .idle:
                emptyState(symbol: "arrow.down.app", title: "Check for App Updates", detail: "QuitX asks each app's update feed\(model.homebrewInstalled ? ", Homebrew" : "") and the App Store for newer versions. Nothing is sent until you press Check.")
            case .checking(let text):
                QuitXLoadingView(text: text, detail: "Each app's update feed is asked once.")
            case .ready:
                if model.updates.isEmpty {
                    emptyState(symbol: "checkmark.circle.fill", title: "Everything Is Up to Date", detail: "\(model.checkedCount) apps checked.")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(AppUpdate.Source.allCases, id: \.self) { source in
                                let items = model.updates(for: source)
                                if !items.isEmpty {
                                    section(source, items)
                                }
                            }
                        }
                    }
                }
            }
            if let message = model.message {
                Label(message, systemImage: "info.circle")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: SettingsTab.contentWidth, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var header: some View {
        HStack {
            if let checkedAt = model.checkedAt {
                Text("Checked \(checkedAt.formatted(date: .omitted, time: .shortened)) · \(model.updates.count) update\(model.updates.count == 1 ? "" : "s")")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Open App Store Updates") {
                if let url = URL(string: "macappstore://showUpdatesPage") { NSWorkspace.shared.open(url) }
            }
            .buttonStyle(UninstallSecondaryButtonStyle())
            Button(model.phase == .idle ? "Check" : "Check Again") { model.check() }
                .buttonStyle(UninstallPrimaryButtonStyle(isEnabled: !isChecking))
                .disabled(isChecking)
        }
    }

    private var isChecking: Bool {
        if case .checking = model.phase { return true }
        return false
    }

    private func section(_ source: AppUpdate.Source, _ items: [AppUpdate]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(source.rawValue.uppercased())
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.secondary)
            ForEach(items) { update in
                updateRow(update)
                Divider()
            }
        }
    }

    private func updateRow(_ update: AppUpdate) -> some View {
        HStack(spacing: 10) {
            Group {
                if let appURL = update.appURL {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                        .resizable()
                } else {
                    Image(systemName: "shippingbox.fill")
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(Color(nsColor: .systemOrange))
                        .padding(4)
                }
            }
            .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(update.name)
                    .font(.system(size: 12.5, weight: .medium))
                Text("\(update.installedVersion) → \(update.latestVersion)")
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let notes = update.releaseNotesURL {
                Button("Notes") { NSWorkspace.shared.open(notes) }
                    .buttonStyle(.link)
                    .font(.system(size: 10.5))
            }
            actions(update)
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func actions(_ update: AppUpdate) -> some View {
        switch update.source {
        case .homebrew:
            if model.upgrading.contains(update.id) {
                ProgressView().controlSize(.small)
            } else {
                Button("Upgrade") { model.upgrade(update) }
                    .buttonStyle(UninstallPrimaryButtonStyle(isEnabled: true))
            }
        case .sparkle:
            if let appURL = update.appURL {
                Button("Open App") { NSWorkspace.shared.open(appURL) }
                    .buttonStyle(UninstallSecondaryButtonStyle())
                    .help("Most apps offer the update when they open, or from their app menu.")
            }
            if let download = update.downloadURL {
                Button("Download") { NSWorkspace.shared.open(download) }
                    .buttonStyle(UninstallPrimaryButtonStyle(isEnabled: true))
            }
        case .appStore:
            Button("App Store") {
                if let url = update.storeURL ?? URL(string: "macappstore://showUpdatesPage") { NSWorkspace.shared.open(url) }
            }
            .buttonStyle(UninstallPrimaryButtonStyle(isEnabled: true))
        }
    }

    private func emptyState(symbol: String, title: String, detail: String) -> some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: symbol)
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(QuitXTheme.accent)
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(detail)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

@MainActor
final class SystemHealthViewModel: ObservableObject {
    @Published private(set) var checks: [HealthCheck] = []
    @Published private(set) var isChecking = false
    @Published private(set) var checkedAt: Date?

    func refreshIfNeeded() {
        guard checkedAt == nil, !isChecking else { return }
        run()
    }

    func run() {
        guard !isChecking else { return }
        isChecking = true
        Task { [weak self] in
            let checks = await Task.detached(priority: .userInitiated) { SystemHealthService.run() }.value
            guard let self else { return }
            self.checks = checks
            self.checkedAt = Date()
            self.isChecking = false
        }
    }

    var noteCount: Int { checks.filter { $0.state == .note }.count }
}

struct SystemHealthTabView: View {
    @ObservedObject var model: SystemHealthViewModel
    var openTab: (SettingsTab) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(summaryText)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button("Check Again") { model.run() }
                    .buttonStyle(UninstallSecondaryButtonStyle())
                    .disabled(model.isChecking)
            }
            if model.isChecking && model.checks.isEmpty {
                QuitXLoadingView(text: "Checking your Mac…", detail: "Read-only. Nothing is changed.")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(model.checks) { check in
                            checkRow(check)
                            Divider().padding(.leading, 34)
                        }
                    }
                }
            }
            Text("These checks only look. QuitX changes nothing here and needs no administrator rights.")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        .frame(width: SettingsTab.contentWidth, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear { model.refreshIfNeeded() }
    }

    private var summaryText: String {
        if model.isChecking { return "Checking…" }
        switch model.noteCount {
        case 0: return model.checks.isEmpty ? "Not checked yet" : "Nothing needs attention"
        case 1: return "1 thing worth knowing"
        default: return "\(model.noteCount) things worth knowing"
        }
    }

    private func icon(_ state: HealthCheck.State) -> (String, Color) {
        switch state {
        case .ok: ("checkmark.circle.fill", Color(nsColor: .systemGreen))
        case .note: ("exclamationmark.circle.fill", Color(nsColor: .systemOrange))
        case .unknown: ("questionmark.circle.fill", Color.secondary)
        }
    }

    private func checkRow(_ check: HealthCheck) -> some View {
        let (symbol, color) = icon(check.state)
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .foregroundStyle(color)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(check.title)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(check.summary)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(check.items) { item in
                    HStack(spacing: 6) {
                        Text(item.name)
                            .font(.system(size: 10.5, weight: .medium))
                        Text(item.detail)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button("Reveal") {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 10.5))
                    }
                }
                if let advice = check.advice {
                    HStack(spacing: 8) {
                        Text(advice)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let target = target(for: check.id) {
                            Button("Open \(target.title)") { openTab(target) }
                                .buttonStyle(.link)
                                .font(.system(size: 10.5))
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 9)
    }

    private func target(for id: HealthCheck.ID) -> SettingsTab? {
        switch id {
        case .startupItems: .loginItems
        case .logs: .systemJunk
        case .diskSpace: .largeOldFiles
        default: nil
        }
    }
}
