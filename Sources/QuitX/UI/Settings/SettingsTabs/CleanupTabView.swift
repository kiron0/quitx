import AppKit
import SwiftUI

@MainActor
final class CleanupViewModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case scanning
        case ready
        case removing
    }

    let category: CleanupCategory
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var items: [CleanupItem] = [] {
        didSet { refilter() }
    }
    @Published var selected: Set<String> = []
    @Published var confirmationShown = false
    @Published var errorMessage: String?
    @Published var resultMessage: String?
    private var task: Task<Void, Never>?
    private(set) var scannedAt: Date?

    init(category: CleanupCategory) {
        self.category = category
    }

    deinit {
        task?.cancel()
    }

    var selectedItems: [CleanupItem] { items.filter { selected.contains($0.id) } }
    var totalBytes: Int64 { items.reduce(0) { $0 + $1.bytes } }
    var selectedBytes: Int64 { selectedItems.reduce(0) { $0 + $1.bytes } }

    func scan() {
        guard phase != .removing else { return }
        task?.cancel()
        phase = .scanning
        errorMessage = nil
        resultMessage = nil
        task = Task { [weak self] in
            guard let self else { return }
            let roots = category == .projectBuilds ? ProjectFolders.effective() : nil
            let found = await CleanupService.scan(category, projectRoots: roots)
            guard !Task.isCancelled else { return }
            items = found
            selected = Set(found.filter(\.isSelectedByDefault).map(\.id))
            scannedAt = Date()
            phase = .ready
        }
    }

    func refreshIfStale(now: Date = Date()) {
        switch phase {
        case .idle:
            scan()
        case .ready:
            guard !confirmationShown else { return }
            let maxAge = CleanupService.rescanInterval(for: category)
            if let scannedAt, now.timeIntervalSince(scannedAt) < maxAge { return }
            scan()
        case .scanning, .removing:
            return
        }
    }

    func toggle(_ item: CleanupItem) {
        if selected.contains(item.id) {
            selected.remove(item.id)
        } else {
            selected.insert(item.id)
        }
    }

    @Published var searchText: String = "" {
        didSet { if searchText != oldValue { refilter() } }
    }
    @Published var sizeFilter: ItemSizeFilter = .any {
        didSet { if sizeFilter != oldValue { refilter() } }
    }
    @Published var ageFilter: ItemAgeFilter = .any {
        didSet { if ageFilter != oldValue { refilter() } }
    }
    @Published var sortOrder: ItemSortOrder = .largest {
        didSet { if sortOrder != oldValue { refilter() } }
    }
    @Published private(set) var filteredItems: [CleanupItem] = []

    private func refilter() {
        filteredItems = ItemFilterHelper.filterAndSort(
            items: items,
            query: searchText,
            size: sizeFilter,
            age: ageFilter,
            sort: sortOrder
        )
    }

    var isFiltered: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || sizeFilter != .any
            || ageFilter != .any
    }

    var allSelected: Bool {
        let visible = filteredItems
        return !visible.isEmpty && visible.allSatisfy { selected.contains($0.id) }
    }
    var noneSelected: Bool {
        !filteredItems.contains { selected.contains($0.id) }
    }

    func selectAll() { selected.formUnion(filteredItems.map(\.id)) }
    func deselectAll() { selected.subtract(filteredItems.map(\.id)) }

    func resetFilters() {
        searchText = ""
        sizeFilter = .any
        ageFilter = .any
        sortOrder = .largest
    }

    /// Trash items have nowhere else to go, so the Trash Bins page always deletes for good.
    var movesToTrash: Bool {
        category != .trashBins && ConfigStore.shared.config.cleanupMoveToTrash
    }

    func requestRemoval() {
        guard phase == .ready, !selected.isEmpty else { return }
        confirmationShown = true
    }

    func removeSelected() {
        guard phase == .ready, !selectedItems.isEmpty else { return }
        confirmationShown = false
        phase = .removing
        errorMessage = nil
        let chosen = selectedItems
        let toTrash = movesToTrash
        task = Task { [weak self] in
            guard let self else { return }
            let checked = await Task.detached(priority: .userInitiated) {
                chosen.map { ($0, CleanupService.isStillEligible($0)) }
            }.value
            let eligible = checked.filter(\.1).map(\.0)
            var result = await AppUninstaller.remove(eligible.map(\.url), moveToTrash: toTrash)
            result.failed.append(contentsOf: checked.filter { !$0.1 }.map {
                AppUninstaller.RemovalFailure(url: $0.0.url, message: "Changed since the scan, so it was left alone")
            })
            guard !Task.isCancelled else { return }
            let removedPaths = Set(result.trashed.map { $0.standardizedFileURL.path })
            let failedPaths = Set(result.failed.map { $0.url.standardizedFileURL.path })
            let leftovers = await CleanupService.remeasure(chosen.filter { failedPaths.contains($0.id) })
            guard !Task.isCancelled else { return }
            let gone = removedPaths.union(failedPaths.subtracting(leftovers.map(\.id)))
            let updated = Dictionary(uniqueKeysWithValues: leftovers.map { ($0.id, $0) })
            items = items.compactMap { item in
                if gone.contains(item.id) { return nil }
                return updated[item.id] ?? item
            }
            selected.subtract(gone)
            if result.failed.isEmpty {
                let verb = toTrash ? "Moved" : "Permanently removed"
                let suffix = toTrash ? " to the Trash" : ""
                resultMessage = "\(verb) \(result.trashed.count) \(result.trashed.count == 1 ? "item" : "items")\(suffix)."
            } else {
                let hasFDAIssue = result.failed.contains { $0.message.contains("Full Disk Access") } || (!FullDiskAccessManager.checkFullDiskAccess() && (category == .mailFiles || category == .systemJunk))
                if hasFDAIssue {
                    errorMessage = "\(result.failed.count) \(result.failed.count == 1 ? "item couldn't" : "items couldn't") be removed. Full Disk Access is required."
                } else if let first = result.failed.first, result.failed.count == 1 {
                    errorMessage = "\(first.url.lastPathComponent): \(first.message)"
                } else {
                    errorMessage = "\(result.failed.count) items couldn't be removed."
                }
            }
            phase = .ready
        }
    }
}

struct CleanupTabView: View {
    let category: CleanupCategory
    @ObservedObject private var model: CleanupViewModel
    @ObservedObject private var fdaManager = FullDiskAccessManager.shared

    init(model: CleanupViewModel) {
        category = model.category
        self.model = model
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                if category.needsFullDiskAccess && !fdaManager.hasFullDiskAccess {
                    fullDiskAccessBanner
                        .padding(.bottom, 12)
                }

                if category == .projectBuilds {
                    ProjectFoldersBar(onChange: model.scan)
                }

                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if model.phase == .ready, !model.items.isEmpty {
                    Divider()
                    footer
                        .padding(.vertical, 12)
                }
            }

            if model.phase == .removing {
                QuitProgressOverlay(
                    title: "Removing Selected Files…",
                    subtitle: "\(model.movesToTrash ? "Moving to Trash" : "Permanently deleting") \(model.selectedItems.count) \(model.selectedItems.count == 1 ? "item" : "items") (\(formatBytes(model.selectedBytes)))",
                    style: .settings,
                    cardWidth: 320
                )
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }

            if model.confirmationShown {
                QuitConfirmationOverlay(
                    title: model.movesToTrash ? "Move selected files to the Trash?" : "Permanently remove selected files?",
                    subtitle: model.movesToTrash
                        ? "\(model.selectedItems.count) items (\(formatBytes(model.selectedBytes))) go to the Trash. Put them back from there until you empty it."
                        : "\(model.selectedItems.count) items (\(formatBytes(model.selectedBytes))) will be deleted immediately. This can't be undone.",
                    confirmTitle: model.movesToTrash ? "Move to Trash" : "Delete Permanently",
                    systemImage: "trash.fill",
                    isForced: true,
                    style: .settings,
                    cardWidth: 330,
                    onConfirm: { model.removeSelected() },
                    onCancel: { model.confirmationShown = false }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
        .frame(width: SettingsTab.contentWidth, alignment: .topLeading)
        .animation(.easeInOut(duration: 0.18), value: model.confirmationShown)
        .animation(.easeInOut(duration: 0.18), value: model.phase == .removing)
        .onAppear {
            model.refreshIfStale()
        }
    }

    private var fullDiskAccessBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(category == .trashBins ? "Full Disk Access Required to See the Trash" : "Full Disk Access Required to Clean Mail Files")
                    .font(.system(size: 11.5, weight: .semibold))
                Text(category == .trashBins ? "macOS hides Trash contents from apps without Full Disk Access." : "macOS requires Full Disk Access permission to remove protected mail attachments.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button("Grant Access") {
                FullDiskAccessManager.shared.openSettingsAndReveal()
            }
            .buttonStyle(UninstallSecondaryButtonStyle())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.orange.opacity(0.25), lineWidth: 0.8))
    }



    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .idle:
            emptyState(
                symbol: category.symbol,
                title: "Ready to Scan",
                detail: "QuitX scans locally and shows every item before removing anything.",
                tint: category.tint,
                actionTitle: "Scan \(category.rawValue)",
                action: model.scan
            )
        case .scanning:
            QuitXLoadingView(text: "Scanning \(category.rawValue.lowercased())…", detail: "Large folders may take a moment.")
        case .ready, .removing:
            if model.items.isEmpty {
                emptyState(
                    symbol: "checkmark.circle.fill",
                    title: model.resultMessage == nil ? "Nothing to Clean" : "Cleanup Complete",
                    detail: model.resultMessage ?? (category.needsFullDiskAccess && !fdaManager.hasFullDiskAccess
                        ? "QuitX can't look inside this location until you grant Full Disk Access."
                        : "No removable items were found in this category."),
                    tint: Color(nsColor: .systemGreen),
                    actionTitle: "Scan Again",
                    action: model.scan
                )
            } else {
                VStack(spacing: 6) {
                    CleanupFilterBar(
                        query: $model.searchText,
                        size: $model.sizeFilter,
                        age: $model.ageFilter,
                        sort: $model.sortOrder,
                        visibleCount: model.filteredItems.count,
                        totalCount: model.items.count,
                        isFiltered: model.isFiltered,
                        onReset: model.resetFilters
                    )

                    if model.filteredItems.isEmpty {
                        emptyState(
                            symbol: "line.3.horizontal.decrease.circle",
                            title: "No Matching Files",
                            detail: "Try another search term, size threshold, or modified date range.",
                            tint: category.tint,
                            actionTitle: "Reset Filters",
                            action: model.resetFilters
                        )
                    } else {
                        itemList
                    }
                }
            }
        }
    }

    private var itemList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(model.filteredItems) { item in
                    cleanupRow(item)
                    Divider().padding(.leading, 54)
                }
            }
        }
    }

    private func cleanupRow(_ item: CleanupItem) -> some View {
        HStack(spacing: 10) {
            Button { model.toggle(item) } label: {
                QuitXSelectionCheckbox(isSelected: model.selected.contains(item.id))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Select \(item.name)")
            .accessibilityValue(model.selected.contains(item.id) ? "Selected" : "Not selected")

            Image(systemName: item.isDirectory ? "folder.fill" : "doc.fill")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(item.isDirectory ? category.tint : Color.secondary)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(displayPath(item.url))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            if !item.isSelectedByDefault {
                Text("Review")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.07), in: Capsule())
            }

            if let date = item.lastModified {
                Text(date, style: .date)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .frame(width: 80, alignment: .trailing)
            }

            Text(formatBytes(item.bytes))
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 62, alignment: .trailing)

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            } label: {
                Image(systemName: "arrow.up.forward.square")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Reveal in Finder")
            .accessibilityLabel("Reveal \(item.name) in Finder")
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture { model.toggle(item) }
        .contextMenu {
            Button("Reveal in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.url.path, forType: .string)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let error = model.errorMessage {
                HStack(spacing: 8) {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color(nsColor: .systemRed))
                    if !fdaManager.hasFullDiskAccess {
                        Button("Grant Access") {
                            FullDiskAccessManager.shared.openSettingsAndReveal()
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .buttonStyle(.link)
                    }
                }
            } else if let message = model.resultMessage {
                Label(message, systemImage: "checkmark.circle.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(nsColor: .systemGreen))
            }
            HStack(spacing: 8) {
                Button("Select All") { model.selectAll() }
                    .buttonStyle(UninstallSecondaryButtonStyle())
                    .disabled(model.allSelected)
                Button("Deselect All") { model.deselectAll() }
                    .buttonStyle(UninstallSecondaryButtonStyle())
                    .disabled(model.noneSelected)
                Spacer()
                Button {
                    model.requestRemoval()
                } label: {
                    Label(
                        model.selected.isEmpty
                            ? (model.movesToTrash ? "Move to Trash" : "Delete Permanently")
                            : "\(model.movesToTrash ? "Trash" : "Delete") \(model.selected.count) (\(formatBytes(model.selectedBytes)))",
                        systemImage: "trash.fill"
                    )
                    .monospacedDigit()
                }
                .buttonStyle(UninstallDestructiveButtonStyle(isEnabled: !model.selected.isEmpty))
                .disabled(model.selected.isEmpty)
            }
        }
    }

    private func emptyState(
        symbol: String,
        title: String,
        detail: String,
        tint: Color,
        actionTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 11) {
            Spacer()
            ZStack {
                Circle().fill(tint.opacity(0.10)).frame(width: 82, height: 82)
                Circle().stroke(tint.opacity(0.16), lineWidth: 1).frame(width: 82, height: 82)
                Image(systemName: symbol)
                    .font(.system(size: 32, weight: .medium))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(tint)
            }
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(detail)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            Button(actionTitle, action: action)
                .buttonStyle(UninstallPrimaryButtonStyle(isEnabled: true))
                .padding(.top, 3)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func displayPath(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return url.path.hasPrefix(home + "/") ? "~" + String(url.path.dropFirst(home.count)) : url.path
    }
}

private extension CleanupCategory {
    var needsFullDiskAccess: Bool {
        self == .mailFiles || self == .trashBins
    }

    var symbol: String {
        switch self {
        case .systemJunk: return "gearshape.2"
        case .userCache: return "internaldrive"
        case .mailFiles: return "envelope"
        case .trashBins: return "trash"
        case .largeOldFiles: return "clock"
        case .aiApps: return "cpu"
        case .xcodeJunk: return "hammer"
        case .brewCache: return "mug"
        case .nodeCache: return "leaf"
        case .dockerCache: return "shippingbox"
        case .installers: return "archivebox"
        case .packageCaches: return "cube.box"
        case .projectBuilds: return "folder.badge.gearshape"
        }
    }

    var tint: Color {
        switch self {
        case .systemJunk: return Color(nsColor: .systemOrange)
        case .userCache: return Color(nsColor: .systemBlue)
        case .mailFiles: return Color(nsColor: .systemIndigo)
        case .trashBins: return Color(nsColor: .systemRed)
        case .largeOldFiles: return Color(nsColor: .systemYellow)
        case .aiApps: return Color(nsColor: .systemPurple)
        case .xcodeJunk: return Color(nsColor: .systemBlue)
        case .brewCache: return Color(nsColor: .systemBrown)
        case .nodeCache: return Color(nsColor: .systemGreen)
        case .dockerCache: return Color(nsColor: .systemCyan)
        case .installers: return Color(nsColor: .systemPink)
        case .packageCaches: return Color(nsColor: .systemTeal)
        case .projectBuilds: return Color(nsColor: .systemMint)
        }
    }

    var detail: String {
        switch self {
        case .systemJunk: return "System caches, logs and temporary files."
        case .userCache: return "Regenerable cache data created by apps."
        case .mailFiles: return "Downloaded attachments stored by Mail."
        case .trashBins: return "Items already in your user Trash."
        case .largeOldFiles: return "Files over 100 MB or old files over 10 MB. Nothing starts selected."
        case .aiApps: return "Ollama and LM Studio caches, logs and optional history."
        case .xcodeJunk: return "DerivedData, archives, device support and simulator caches."
        case .brewCache: return "Homebrew downloads and logs."
        case .nodeCache: return "npm, Yarn and pnpm package caches."
        case .dockerCache: return "Docker Desktop caches and logs. Images, containers and volumes stay untouched."
        case .installers: return "Disk images and packages in Downloads and Desktop. Only real installers older than 7 days start selected."
        case .packageCaches: return "Package and tool caches for pip, uv, Bun, Go, Cargo, Gradle, CocoaPods, JetBrains and more."
        case .projectBuilds: return "node_modules, target, .venv and other build folders. Only projects idle for 30 days start selected."
        }
    }
}

@MainActor
enum ProjectFolders {
    static var home: URL { FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL }

    static func saved() -> [URL] {
        ConfigStore.shared.config.projectBuildFolders.map { URL(fileURLWithPath: $0).standardizedFileURL }
    }

    static func effective() -> [URL] {
        let folders = saved()
        return folders.isEmpty ? ProjectBuildScanner.defaultRoots(home: home) : folders
    }

    static func add(_ url: URL) -> String? {
        let folder = url.standardizedFileURL.resolvingSymlinksInPath()
        guard ProjectBuildScanner.canSearch(folder, home: home) else {
            return SyncedFolders.isSynced(folder, home: home)
                ? "\(folder.lastPathComponent) is kept in sync by a cloud service. QuitX leaves synced folders alone."
                : "Choose a folder inside your home folder."
        }
        var folders = ConfigStore.shared.config.projectBuildFolders
        guard !folders.contains(folder.path) else { return nil }
        folders.append(folder.path)
        ConfigStore.shared.config.projectBuildFolders = folders
        ConfigStore.shared.save()
        return nil
    }

    static func remove(_ url: URL) {
        ConfigStore.shared.config.projectBuildFolders.removeAll { $0 == url.standardizedFileURL.path }
        ConfigStore.shared.save()
    }
}

struct ProjectFoldersBar: View {
    let onChange: () -> Void
    @ObservedObject private var configStore = ConfigStore.shared
    @State private var error: String?

    private var folders: [URL] {
        _ = configStore.config.projectBuildFolders
        return ProjectFolders.effective()
    }

    private var usingDefaults: Bool { configStore.config.projectBuildFolders.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(usingDefaults ? "Looking in common project folders" : "Looking in your project folders")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Add Folder…", action: chooseFolder)
                    .buttonStyle(UninstallSecondaryButtonStyle())
            }
            if folders.isEmpty {
                Text("No project folders found. Add the folder you keep your code in.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(folders, id: \.path) { folder in
                            folderChip(folder)
                        }
                    }
                }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(nsColor: .systemRed))
            }
        }
        .padding(.bottom, 10)
    }

    private func folderChip(_ folder: URL) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "folder.fill")
                .font(.system(size: 9.5))
                .foregroundStyle(Color(nsColor: .systemMint))
            Text(displayPath(folder))
                .font(.system(size: 10.5, weight: .medium))
                .lineLimit(1)
            if !usingDefaults {
                Button {
                    ProjectFolders.remove(folder)
                    onChange()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stop looking in \(folder.lastPathComponent)")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.primary.opacity(0.06), in: Capsule())
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.directoryURL = ProjectFolders.home
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        error = panel.urls.compactMap { ProjectFolders.add($0) }.first
        onChange()
    }

    private func displayPath(_ url: URL) -> String {
        let home = ProjectFolders.home.path
        return url.path.hasPrefix(home + "/") ? "~" + String(url.path.dropFirst(home.count)) : url.path
    }
}
