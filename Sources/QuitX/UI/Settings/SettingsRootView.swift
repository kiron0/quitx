import AppKit
import SwiftUI

struct SettingsRootView: View {
    @ObservedObject var navigation: SettingsNavigationModel
    @EnvironmentObject private var configStore: ConfigStore
    @StateObject private var leftoversModel = LeftoversViewModel()
    @StateObject private var appUpdatesModel = AppUpdatesViewModel()
    @StateObject private var systemHealthModel = SystemHealthViewModel()
    @StateObject private var systemJunkModel = CleanupViewModel(category: .systemJunk)
    @StateObject private var userCacheModel = CleanupViewModel(category: .userCache)
    @StateObject private var mailFilesModel = CleanupViewModel(category: .mailFiles)
    @StateObject private var trashBinsModel = CleanupViewModel(category: .trashBins)
    @StateObject private var largeOldFilesModel = CleanupViewModel(category: .largeOldFiles)
    @StateObject private var aiAppsModel = CleanupViewModel(category: .aiApps)
    @StateObject private var xcodeJunkModel = CleanupViewModel(category: .xcodeJunk)
    @StateObject private var brewCacheModel = CleanupViewModel(category: .brewCache)
    @StateObject private var nodeCacheModel = CleanupViewModel(category: .nodeCache)
    @StateObject private var dockerCacheModel = CleanupViewModel(category: .dockerCache)
    @StateObject private var installersModel = CleanupViewModel(category: .installers)
    @StateObject private var packageCachesModel = CleanupViewModel(category: .packageCaches)
    @StateObject private var projectBuildsModel = CleanupViewModel(category: .projectBuilds)
    @ObservedObject private var uninstallModel = UninstallWindowController.shared.model
    @ObservedObject private var permissionCenter = PermissionCenter.shared
    @ObservedObject private var defaultAppsModel = DefaultAppsModel.shared
    @ObservedObject private var launchItemsModel = LaunchItemsModel.shared

    private var trimmedQuery: String {
        navigation.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var searchResults: [SettingsTab] {
        SettingsTab.allCases.filter { $0.matches(navigation.searchText) }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            detail
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if LiquidGlass.enabled {
                LiquidGlassFill(shape: Rectangle())
                    .ignoresSafeArea()
            } else {
                QuitXTheme.windowBackground
                    .ignoresSafeArea()
            }
        }
        .ignoresSafeArea()
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            searchHeader

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if trimmedQuery.isEmpty {
                        ForEach(SettingsTab.byCategory, id: \.category) { group in
                            VStack(alignment: .leading, spacing: 2) {
                                if !group.category.rawValue.isEmpty {
                                    sectionTitle(group.category.rawValue)
                                }
                                ForEach(group.tabs) { tab in
                                    sidebarRow(tab)
                                }
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            sectionTitle("Search Results (\(searchResults.count))")
                            if searchResults.isEmpty {
                                VStack(spacing: 6) {
                                    Image(systemName: "magnifyingglass")
                                        .font(.system(size: 18))
                                        .foregroundStyle(Color.secondary.opacity(0.5))
                                    Text("No matching settings")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(Color.secondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.top, 24)
                            } else {
                                ForEach(searchResults) { tab in
                                    sidebarRow(tab)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
            }
            .padding(.top, 6)
            .padding(.bottom, 12)
        }
        .frame(width: SettingsTab.sidebarWidth)
        .frame(maxHeight: .infinity)
        .background(QuitXTheme.cardBackground)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(Color.secondary)
            .padding(.horizontal, 10)
            .padding(.bottom, 2)
    }

    private var searchHeader: some View {
        VStack(spacing: 0) {
            QuitXSearchField(
                placeholder: "Search settings…",
                text: $navigation.searchText,
                onSubmit: {
                    if let first = searchResults.first { navigation.select(first) }
                }
            )
            .padding(.horizontal, 10)
            .padding(.top, 38)
            .padding(.bottom, 8)

            Divider()
                .opacity(0.35)
        }
    }

    private func sidebarRow(_ tab: SettingsTab) -> some View {
        let isSelected = navigation.selection == tab
        return Button {
            navigation.select(tab)
        } label: {
            HStack(spacing: 8) {
                Group {
                    if tab == .marquee {
                        MarqueeIconView(size: 16)
                    } else if tab == .hopilo {
                        HopiloIconView(size: 16)
                    } else if tab == .keyli {
                        KeyliIconView(size: 16)
                    } else {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(isSelected ? QuitXTheme.accent : Color.secondary)
                    }
                }
                .frame(width: 18)

                Text(tab.title)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)

                Spacer(minLength: 0)

                if tab == .ports && !configStore.config.portsEnabled {
                    Text("Off")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Color.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                }

                if tab == .permissions && permissionCenter.attentionCount > 0 {
                    Text("\(permissionCenter.attentionCount)")
                        .font(.system(size: 9.5, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.orange, in: Capsule())
                        .accessibilityLabel("\(permissionCenter.attentionCount) permissions need attention")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? QuitXTheme.accent.opacity(0.18) : (navigation.hoveredTab == tab ? Color.primary.opacity(0.05) : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onHover { hovering in
            if hovering {
                navigation.hoveredTab = tab
            } else if navigation.hoveredTab == tab {
                navigation.hoveredTab = nil
            }
        }
    }

    private var detail: some View {
        let tab = navigation.selection
        return VStack(alignment: .leading, spacing: 16) {
            header(for: tab)
            page(for: tab)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, SettingsTab.detailHorizontalPadding)
        .padding(.top, 40)
        .padding(.bottom, tab == .exclude ? 20 : 0)
        .frame(width: SettingsTab.detailWidth, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(QuitXTheme.paneBackground)
        .id(tab)
    }

    private func header(for tab: SettingsTab) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(tab.headerTitle)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color.primary)

                Text(tab.headerSummary)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 16)

            headerAccessory(for: tab)
        }
        .frame(width: SettingsTab.contentWidth)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func headerAccessory(for tab: SettingsTab) -> some View {
        switch tab {
        case .systemJunk: cleanupHeaderAccessory(systemJunkModel)
        case .userCache: cleanupHeaderAccessory(userCacheModel)
        case .mailFiles: cleanupHeaderAccessory(mailFilesModel)
        case .trashBins: cleanupHeaderAccessory(trashBinsModel)
        case .largeOldFiles: cleanupHeaderAccessory(largeOldFilesModel)
        case .aiApps: cleanupHeaderAccessory(aiAppsModel)
        case .xcodeJunk: cleanupHeaderAccessory(xcodeJunkModel)
        case .brewCache: cleanupHeaderAccessory(brewCacheModel)
        case .nodeCache: cleanupHeaderAccessory(nodeCacheModel)
        case .dockerCache: cleanupHeaderAccessory(dockerCacheModel)
        case .installers: cleanupHeaderAccessory(installersModel)
        case .packageCaches: cleanupHeaderAccessory(packageCachesModel)
        case .projectBuilds: cleanupHeaderAccessory(projectBuildsModel)
        case .leftovers: leftoversHeaderAccessory(leftoversModel)
        case .uninstallApps: uninstallHeaderAccessory(uninstallModel)
        case .permissions: permissionsHeaderAccessory
        case .defaultApps: defaultAppsHeaderAccessory
        case .loginItems: loginItemsHeaderAccessory
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func cleanupHeaderAccessory(_ model: CleanupViewModel) -> some View {
        HStack(spacing: 12) {
            if model.phase == .ready {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(UninstallViewModel.formatBytes(model.totalBytes))
                        .font(.system(size: 14, weight: .semibold))
                        .monospacedDigit()
                    Text("\(model.items.count) \(model.items.count == 1 ? "item" : "items")")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }

            Button(model.phase == .scanning ? "Scanning…" : (model.phase == .idle ? "Scan" : "Scan Again")) {
                model.scan()
            }
            .buttonStyle(UninstallPrimaryButtonStyle(isEnabled: model.phase != .scanning && model.phase != .removing))
            .disabled(model.phase == .scanning || model.phase == .removing)
        }
    }

    @ViewBuilder
    private func leftoversHeaderAccessory(_ model: LeftoversViewModel) -> some View {
        HStack(spacing: 12) {
            if model.phase == .ready {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(UninstallViewModel.formatBytes(model.totalBytes))
                        .font(.system(size: 14, weight: .semibold))
                        .monospacedDigit()
                    Text("\(model.items.count) \(model.items.count == 1 ? "item" : "items")")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }

            Button(model.phase == .scanning ? "Scanning…" : (model.phase == .idle ? "Scan" : "Scan Again")) {
                model.scan()
            }
            .buttonStyle(UninstallPrimaryButtonStyle(isEnabled: model.phase != .scanning && model.phase != .removing))
            .disabled(model.phase == .scanning || model.phase == .removing)
        }
    }

    private var permissionsHeaderAccessory: some View {
        HStack(spacing: 12) {
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(permissionCenter.grantedCount) of \(PermissionKind.allCases.count)")
                    .font(.system(size: 14, weight: .semibold))
                    .monospacedDigit()
                Text("allowed")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Button("Refresh") {
                permissionCenter.refresh()
            }
            .buttonStyle(UninstallPrimaryButtonStyle(isEnabled: true))
        }
    }

    private var loginItemsHeaderAccessory: some View {
        HStack(spacing: 12) {
            if launchItemsModel.phase == .ready {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(launchItemsModel.items.count)")
                        .font(.system(size: 14, weight: .semibold))
                        .monospacedDigit()
                    Text(launchItemsModel.orphanCount > 0 ? "\(launchItemsModel.orphanCount) orphaned" : "items")
                        .font(.system(size: 10))
                        .foregroundStyle(launchItemsModel.orphanCount > 0 ? Color(nsColor: .systemOrange) : Color.secondary)
                }
            }

            Button(launchItemsModel.phase == .scanning ? "Scanning…" : "Scan Again") {
                launchItemsModel.scan()
            }
            .buttonStyle(UninstallPrimaryButtonStyle(isEnabled: launchItemsModel.phase != .scanning))
            .disabled(launchItemsModel.phase == .scanning)
        }
    }

    private var defaultAppsHeaderAccessory: some View {
        HStack(spacing: 10) {
            if let last = defaultAppsModel.history.last {
                Button("Undo") {
                    defaultAppsModel.undoLast()
                }
                .buttonStyle(UninstallSecondaryButtonStyle())
                .disabled(defaultAppsModel.isBusy)
                .help("Give \(last.previous.count == 1 ? last.previous[0].target.title : "\(last.previous.count) types") back to the app that opened them before \(last.app.name).")
            }

            Button(defaultAppsModel.isLoading ? "Refreshing…" : "Refresh") {
                defaultAppsModel.refresh()
            }
            .buttonStyle(UninstallPrimaryButtonStyle(isEnabled: !defaultAppsModel.isLoading && !defaultAppsModel.isBusy))
            .disabled(defaultAppsModel.isLoading || defaultAppsModel.isBusy)
            .help("Read the current default apps from macOS again.")
        }
    }

    @ViewBuilder
    private func uninstallHeaderAccessory(_ model: UninstallViewModel) -> some View {
        if model.screen == .picker {
            HStack(spacing: 12) {
                if model.hasLoadedApps && !model.isLoadingApps {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(UninstallViewModel.formatBytes(model.pickerTotalBytes))
                            .font(.system(size: 14, weight: .semibold))
                            .monospacedDigit()
                        Text("\(model.pickerApps.count) \(model.pickerApps.count == 1 ? "app" : "apps")")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }

                Button(model.isLoadingApps ? "Scanning…" : (model.hasLoadedApps ? "Scan Again" : "Scan")) {
                    model.loadApps(forceRefresh: true)
                }
                .buttonStyle(UninstallPrimaryButtonStyle(isEnabled: !model.isLoadingApps && model.phase != .removing))
                .disabled(model.isLoadingApps || model.phase == .removing)
            }
        }
    }

    @ViewBuilder
    private func page(for tab: SettingsTab) -> some View {
        switch tab {
        case .overview:
            SettingsOverviewView(navigation: navigation)
        case .marquee:
            MarqueePromoView()
        case .hopilo:
            HopiloPromoView()
        case .keyli:
            KeyliPromoView()
        case .general:
            scrolling(GeneralTabView())
        case .automation:
            scrolling(AutomationTabView())
        case .advanced:
            scrolling(AdvancedTabView())
        case .ports:
            scrolling(PortsTabView())
        case .exclude:
            ExcludeTabView()
        case .uninstallApps:
            UninstallView(
                model: uninstallModel,
                embedded: true,
                onDismiss: {
                    uninstallModel.showPicker()
                    navigation.select(.overview)
                }
            )
        case .leftovers:
            LeftoversTabView(model: leftoversModel)
        case .loginItems:
            LoginItemsTabView(model: launchItemsModel)
        case .defaultApps:
            DefaultAppsTabView()
        case .appUpdates:
            AppUpdatesTabView(model: appUpdatesModel)
        case .systemHealth:
            SystemHealthTabView(model: systemHealthModel) { navigation.select($0) }
        case .keepAwake:
            scrolling(KeepAwakeTabView())
        case .systemJunk:
            CleanupTabView(model: systemJunkModel)
        case .userCache:
            CleanupTabView(model: userCacheModel)
        case .mailFiles:
            CleanupTabView(model: mailFilesModel)
        case .trashBins:
            CleanupTabView(model: trashBinsModel)
        case .largeOldFiles:
            CleanupTabView(model: largeOldFilesModel)
        case .aiApps:
            CleanupTabView(model: aiAppsModel)
        case .xcodeJunk:
            CleanupTabView(model: xcodeJunkModel)
        case .brewCache:
            CleanupTabView(model: brewCacheModel)
        case .nodeCache:
            CleanupTabView(model: nodeCacheModel)
        case .dockerCache:
            CleanupTabView(model: dockerCacheModel)
        case .installers:
            CleanupTabView(model: installersModel)
        case .packageCaches:
            CleanupTabView(model: packageCachesModel)
        case .projectBuilds:
            CleanupTabView(model: projectBuildsModel)
        case .shortcuts:
            scrolling(ShortcutsTabView())
        case .permissions:
            scrolling(PermissionsTabView())
        case .about:
            scrolling(AboutTabView())
        }
    }

    private func scrolling<Content: View>(_ content: Content) -> some View {
        ScrollView(.vertical, showsIndicators: true) {
            content
                .padding(.bottom, 28)
                .frame(width: SettingsTab.contentWidth, alignment: .topLeading)
        }
    }
}
