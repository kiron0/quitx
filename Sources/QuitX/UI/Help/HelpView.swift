import AppKit
import SwiftUI

enum QuitXHelpCategory: String, CaseIterable, Identifiable, Sendable {
    case essentials = "Essentials"
    case automation = "Automation"
    case preferences = "Settings"
    case support = "Support"

    var id: String { rawValue }
}

struct QuitXHelpSection: Hashable, Sendable {
    let title: String
    let body: String
    let bullets: [String]

    init(title: String, body: String, bullets: [String] = []) {
        self.title = title
        self.body = body
        self.bullets = bullets
    }
}

struct QuitXHelpTopic: Identifiable, Hashable, Sendable {
    let id: String
    let category: QuitXHelpCategory
    let title: String
    let symbol: String
    let summary: String
    let sections: [QuitXHelpSection]
    let searchableContent: String

    init(
        id: String,
        category: QuitXHelpCategory,
        title: String,
        symbol: String,
        summary: String,
        sections: [QuitXHelpSection]
    ) {
        self.id = id
        self.category = category
        self.title = title
        self.symbol = symbol
        self.summary = summary
        self.sections = sections
        self.searchableContent = ([title, summary] + sections.flatMap { [$0.title, $0.body] + $0.bullets })
            .joined(separator: " ")
    }

    func matches(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        return searchableContent.localizedCaseInsensitiveContains(trimmed)
    }

    static let all: [QuitXHelpTopic] = [
        QuitXHelpTopic(
            id: "quick-start",
            category: .essentials,
            title: "Quick Start",
            symbol: "bolt.fill",
            summary: "Open QuitX, choose running apps, then quit them together or one at a time.",
            sections: [
                QuitXHelpSection(
                    title: "Open QuitX",
                    body: "Click the QuitX menu bar icon or use the configured Open QuitX shortcut. Type in Search to filter the current app list."
                ),
                QuitXHelpSection(
                    title: "Choose apps",
                    body: "Select each app checkbox, or use the checkbox beside Search to select or deselect the visible list. Configure Select apps by default in Settings > Advanced or the welcome guide."
                ),
                QuitXHelpSection(
                    title: "Quit apps",
                    body: "Use Quit Selected for the current selection. Use the power button on a row for one app. QuitX shows progress and keeps failed apps selected."
                )
            ]
        ),
        QuitXHelpTopic(
            id: "app-list",
            category: .essentials,
            title: "App List and Actions",
            symbol: "list.bullet.rectangle",
            summary: "Understand resource values, background apps, and row actions.",
            sections: [
                QuitXHelpSection(
                    title: "Resource values",
                    body: "Each row shows live CPU or memory usage, rolling up descendant helper processes, workers, and renderers into their parent app without double-counting. The displayed value follows the current Sort setting and refreshes continuously while the popover is open."
                ),
                QuitXHelpSection(
                    title: "Row actions",
                    body: "Open the three-dot menu beside the quit button to quit, force quit, restart, exclude, reveal an app in Finder, or uninstall it."
                ),
                QuitXHelpSection(
                    title: "Uninstall apps",
                    body: "Choose Uninstall in an app row's menu or open Settings > Applications > Uninstall Apps. It finds each app and its application support, caches, preferences, containers, saved state, logs, and launch items. Everything starts selected; uncheck anything you want to keep, then click Remove and confirm. Hover a file to show it in Finder or remove only that file. An app that's running can't be selected or removed: quit it first, and the page unlocks by itself. QuitX uses resilient multi-pass removal to clear every removable file even inside partially protected folders. Selected items are permanently deleted and cannot be recovered from Trash. Apple apps, parts of macOS, helpers inside other apps, and QuitX itself can't be uninstalled. Your Documents and Desktop are never touched."
                ),
                QuitXHelpSection(
                    title: "Quit Other Apps",
                    body: "Choose Quit Other Apps in any app row's menu to terminate all running apps except that specific app, honoring your quit-all confirmation preference."
                ),
                QuitXHelpSection(
                    title: "Quit timers",
                    body: "Choose Quit In from the row menu to schedule graceful termination after 15, 30, or 60 minutes. Timers persist across app restarts and can be cancelled anytime from the same menu."
                ),
                QuitXHelpSection(
                    title: "Multiple instances and profiles",
                    body: "An app that runs more than once (for example Chrome with a separate data folder) shows as one row. Quit, restart, and Quit In act on every instance; restart brings each instance back with its own profile. To close only part of an app, open Windows in the row menu, shown when the app has more than one window: close single windows, or close one Chrome profile's windows. With Quit When Last Window Closes on, the app quits only when none of its instances has a window left. It then quits completely, every instance and the background processes it started, exactly like Quit in the list. Windows needs Accessibility access, granted in Settings > Permissions."
                ),
                QuitXHelpSection(
                    title: "Background apps",
                    body: "Show background apps temporarily from the popover gear menu or persistently with View background apps in Settings > Advanced. Group background instances combines related helper processes into one line."
                )
            ]
        ),
        QuitXHelpTopic(
            id: "recently-quit",
            category: .essentials,
            title: "Recently Quit and Reopen",
            symbol: "arrow.clockwise.circle",
            summary: "Quickly relaunch apps you previously closed from the Reopen menu.",
            sections: [
                QuitXHelpSection(
                    title: "Relaunch recent apps",
                    body: "Click the gear menu in the bottom-right corner and hover over Reopen Recently Quit to view recently quit apps (up to 5). Click any app to launch it immediately."
                ),
                QuitXHelpSection(
                    title: "Automatic history",
                    body: "QuitX automatically records apps closed through single quits, batch quits, auto-quit, timers, or sleep actions. The list stays deduplicated with the freshest apps at the top."
                ),
                QuitXHelpSection(
                    title: "Clear history",
                    body: "Choose Clear List at the bottom of the Reopen Recently Quit menu whenever you want to wipe the recent history."
                )
            ]
        ),
        QuitXHelpTopic(
            id: "quit-modes",
            category: .essentials,
            title: "Quit and Force Quit",
            symbol: "power",
            summary: "Choose graceful termination or immediate force termination.",
            sections: [
                QuitXHelpSection(
                    title: "Normal quit",
                    body: "Normal quit asks the app to terminate and waits for it to close gracefully, cleaning up nested helper processes while leaving detached terminal background jobs running safely. QuitX never forces termination on its own."
                ),
                QuitXHelpSection(
                    title: "Force quit",
                    body: "Hold Option while clicking any quit button to force quit immediately. You can also make Force Quit the default in Settings > General."
                ),
                QuitXHelpSection(
                    title: "Safety net confirmations",
                    body: "Enable Confirm batch quit or Confirm single app quit & restart in Settings to display an 'Are you sure?' confirmation dialog before closing apps."
                ),
                QuitXHelpSection(
                    title: "Protect your work",
                    body: "Force quit can discard unsaved changes. Always save your active files and documents before terminating apps."
                )
            ]
        ),
        QuitXHelpTopic(
            id: "ports",
            category: .essentials,
            title: "Ports",
            symbol: "network",
            summary: "Find and free ports held by dev servers, databases and Docker containers.",
            sections: [
                QuitXHelpSection(
                    title: "Turn it on",
                    body: "Enable port killing in Settings > Ports. An Apps and Ports switch then appears above the main button. QuitX remembers which one you used last. Turn it off and the Ports tab and its settings go away."
                ),
                QuitXHelpSection(
                    title: "The list",
                    body: "Every TCP listener (and UDP if you turn it on) with its port, app, Docker container, exposure (Local, LAN or Public), memory and CPU. The list refreshes on its own every few seconds while it's open; pick the interval in Settings > Ports. Search by port, app, command or folder, and group by project folder, Docker container or process tree."
                ),
                QuitXHelpSection(
                    title: "Kill ports",
                    body: "Select ports and click Kill, or use the power button on a row. Kill sends SIGTERM and escalates only if the listener won't let go; hold ⌥ (Option) or choose Force kill in Settings to send SIGKILL. Dev servers are stopped with their whole process tree, Homebrew services through brew services, and Docker ports by stopping the container. macOS services and apps with windows are protected and can't be killed here."
                ),
                QuitXHelpSection(
                    title: "Row menu",
                    body: "The ••• menu shows details, traces the process tree, interrupts with SIGINT, excludes it, copies the port, PID or command, opens Terminal in its folder, and opens it in your browser."
                ),
                QuitXHelpSection(
                    title: "Menu bar count and diagnostics",
                    body: "The Ports chip in Settings > General adds the number of listening ports to the menu bar stats, next to CPU, memory, battery and cleanup, kept current in the background. It appears while port killing is on. Click it to open the Ports tab. Settings > Exclude has a Ports tab while port killing is on: Add Ports… excludes ports picked from the ones listening now or typed by hand, like 3000, 5173 or 8000-8010. The gear menu can export redacted diagnostics or copy recent listener history; tokens and passwords in commands are removed."
                )
            ]
        ),
        QuitXHelpTopic(
            id: "default-apps",
            category: .essentials,
            title: "Default Apps",
            symbol: "app.badge.checkmark",
            summary: "Set which applications open your file extensions, URL schemes, and categories.",
            sections: [
                QuitXHelpSection(
                    title: "Categories and individual types",
                    body: "Open Settings > Applications > Default Apps to update handlers across 11 built-in categories: Browser, Email, PDF, Images, Video, Music, Code Editor, Documents, Archives, Calendar & Contacts, and Terminal & Remote. Switch a whole category together or expand it to assign individual file extensions and link schemes."
                ),
                QuitXHelpSection(
                    title: "Picker menu and App Chooser",
                    body: "Open any handler dropdown to see candidate apps with their icons, a checkmark on the active default, Show in Finder, and Other…. Choosing Other… opens the searchable App Chooser listing suggested apps first and all installed apps, with live filtering, arrow-key + Return selection, and Browse… for custom locations."
                ),
                QuitXHelpSection(
                    title: "Inspect by App",
                    body: "Switch to By App to pick any installed application and view or claim every document type and URL scheme it declares. Click Clear beside the picker to reset the app view without changing any defaults."
                ),
                QuitXHelpSection(
                    title: "Custom types and Undo",
                    body: "Switch to Custom to register extensions (like .ts or .mdx), URL schemes (like vscode:), or UTTypes (like public.json) with live validation, typo suggestions, and safety checks that block overly broad system types. Use Undo after any change to restore previous default apps immediately."
                )
            ]
        ),
        QuitXHelpTopic(
            id: "exclude",
            category: .essentials,
            title: "Exclude Apps",
            symbol: "nosign",
            summary: "Keep important apps out of manual and automatic quit actions.",
            sections: [
                QuitXHelpSection(
                    title: "Add exclusions",
                    body: "Use Exclude in a running app's three-dot menu, or open Settings > Exclude and choose Add Apps. The installed-app picker supports multiple selections."
                ),
                QuitXHelpSection(
                    title: "Manage exclusions",
                    body: "Open Settings > Exclude to select one or more entries for removal. QuitX asks for confirmation before changing protection."
                ),
                QuitXHelpSection(
                    title: "Background apps",
                    body: "Enable Show Background Apps inside the picker when needed. This picker option is temporary and does not change the main Background Apps setting."
                ),
                QuitXHelpSection(
                    title: "System protections",
                    body: "QuitX, Finder, and configured music apps are protected automatically. Excluded apps never appear in batch quit selections or auto-quit operations."
                )
            ]
        ),
        QuitXHelpTopic(
            id: "auto-quit",
            category: .automation,
            title: "Auto Quit",
            symbol: "timer",
            summary: "Quit regular apps after they remain inactive for your chosen interval.",
            sections: [
                QuitXHelpSection(
                    title: "Inactivity detection",
                    body: "QuitX records when each regular app was last active and checks once per minute. The frontmost app is never treated as inactive."
                ),
                QuitXHelpSection(
                    title: "Configure global interval",
                    body: "Open Settings > Automation, enable Quit Inactive Apps After, then choose minutes, hours, or days. Turn it off to disable automatic quitting."
                ),
                QuitXHelpSection(
                    title: "Per-app rules",
                    body: "Open the three-dot menu on any app row, choose Auto-quit, then pick a timeout or Never. A per-app rule overrides the global interval. Use Default returns the app to the global setting."
                ),
                QuitXHelpSection(
                    title: "Sleep quit schedule",
                    body: "Settings > Automation offers unattended quitting: when your Mac wakes up after sleeping through your active hours, QuitX quits the safe apps left open, using the Normal or Force Quit mode you chose. Configure your custom active hours with start and end time pickers (default 12 AM to 6 AM), and toggle between 12-hour AM/PM and 24-hour display formats. If the sleep never touched the range, apps keep running. Nothing is quit while the Mac is going to sleep. With port killing on in Settings > Ports, turn on Also free listening ports to stop dev servers, databases and Docker containers too: on wake QuitX frees every port the Ports tab could kill before quitting apps, using the Ports kill mode. Excluded ports and macOS services stay untouched."
                ),
                QuitXHelpSection(
                    title: "Quit when the last window closes",
                    body: "Allow Accessibility in Settings > Permissions, then enable Quit app when its last window closes in Settings > Automation. QuitX never asks at launch. Once allowed, it directly force-quits regular apps after their last window closes via the red close button (x) or ⌘W. Minimized windows, hidden apps, and windows on other Spaces do not count as closed. Remove Access disables the option and opens macOS Accessibility settings for native permission removal. Finder, background daemons, music apps, and excluded apps remain protected. Quit apps appear in Recently Quit."
                )
            ]
        ),
        QuitXHelpTopic(
            id: "menu-battery",
            category: .automation,
            title: "Menu Bar Stats and Battery",
            symbol: "battery.100.bolt",
            summary: "Monitor live CPU, memory, GPU, temperature, disk, and battery data in the menu bar and detail panel.",
            sections: [
                QuitXHelpSection(
                    title: "Menu bar stats readout",
                    body: "Enable Show stats in menu bar in Settings > General, then click CPU, Memory, GPU, Battery, Cleanup, Sensors, Disk, or Ports (when port killing is enabled) to show or hide each one. Each stat appears as its own menu bar item that you can ⌘-drag to reorder or detach directly. Configure Style format with Icon (SF Symbols) or Text (CPU / MEM / GPU prefixes), Memory format with Gigabytes (GB) or Percentage (%), Temperature in °C or °F, Refresh cadence from 1 to 10 seconds, and Cleanup scan and Background scan intervals. Battery options appear only on Macs with a battery, GPU only when macOS reports GPU statistics, and Sensors only when the Mac reports temperatures to apps."
                ),
                QuitXHelpSection(
                    title: "Stats detail panel",
                    body: "Click a menu bar stat to open its detail panel. CPU and memory show live breakdowns and top processes, GPU shows utilization and memory, Cleanup shows how much space caches use and cleans the categories you tick after you confirm, Sensors shows the processor temperature, the macOS thermal state, a temperature history while the window is open, fan speeds on Macs with fans, and every temperature the Mac reports, grouped and sortable by name or hottest first (hover a row for its raw sensor name), Disk shows free space on every mounted volume with read and write activity, and battery shows power source, charge time, power draw, voltage, temperature (read from the battery sensors when macOS does not report it), capacity, full charge and design capacity, and cycle count when available. Click the stats item again, click anywhere outside, or press Esc to dismiss it."
                ),
                QuitXHelpSection(
                    title: "Low Power Mode",
                    body: "When macOS Low Power Mode is on, QuitX slows down by itself: menu bar stats and the stats window update at most every 5 seconds, and live CPU and memory checks every 10 seconds. Turn Low Power Mode off and the normal pace comes back. There is nothing to set up."
                )
            ]
        ),
        QuitXHelpTopic(
            id: "system-health",
            category: .automation,
            title: "Resource Hogs and Memory Pressure",
            symbol: "flame.fill",
            summary: "Identify runaway processes, receive CPU hog alerts, and manage memory pressure.",
            sections: [
                QuitXHelpSection(
                    title: "CPU hog warnings",
                    body: "Enable Warn & rescue CPU hogs in Settings > Automation and dial in your own CPU percent with the steppers. QuitX arms for 15 seconds after you enable the setting, then watches whole-system CPU load. Smart Rescue fires only when load stays over your limit for 15 seconds: it sends a notification and force quits inactive windowed apps only — never your frontmost app. Apps genuinely burning CPU also display a flame badge in the list. Enabling the setting never triggers an instant quit."
                ),
                QuitXHelpSection(
                    title: "Memory pressure cleaning",
                    body: "Enable Rescue inactive on memory pressure in Settings > Automation and dial in your own gigabyte limit with the stepper, capped at this Mac's total memory. When macOS reports pressure and any app exceeds it, Smart Rescue force quits inactive apps only. Quit apps land in Recently Quit, so you can reopen anything from the gear menu."
                ),
                QuitXHelpSection(
                    title: "Unresponsive app badges",
                    body: "A red warning triangle marks apps that resisted or ignored a previous graceful quit request, signaling that Force Quit is needed."
                ),
                QuitXHelpSection(
                    title: "Safety guards",
                    body: "Excluded apps, music apps, system helpers, and apps marked with 'Never' rule are never closed by automated resource managers."
                )
            ]
        ),
        QuitXHelpTopic(
            id: "keep-awake",
            category: .automation,
            title: "Keep Awake and Minimize All",
            symbol: "cup.and.saucer",
            summary: "Stop your Mac from sleeping for a while, and minimize every open window at once.",
            sections: [
                QuitXHelpSection(
                    title: "Keep Awake",
                    body: "Open Settings > System > Keep Awake, or choose Keep Awake in the menu bar right-click menu, and pick Until Turned Off, 15 minutes, 1, 2, or 5 hours. A cup appears in the menu bar while it's on; click it to change or stop the session. Turn on Keep the display on too to stop the screen from dimming as well. Closing a MacBook's lid still puts it to sleep unless an external display is connected."
                ),
                QuitXHelpSection(
                    title: "Minimize All Windows",
                    body: "Choose Minimize All Windows in the menu bar right-click menu, or set a shortcut in Settings > Shortcuts. Every visible app's windows go to the Dock. Hidden apps and QuitX are left alone, and full-screen windows can't be minimized. This needs Accessibility permission."
                )
            ]
        ),
        QuitXHelpTopic(
            id: "app-updates-health",
            category: .preferences,
            title: "App Updates and System Health",
            symbol: "arrow.down.app",
            summary: "Find newer versions of your apps and get a read-only check of your Mac.",
            sections: [
                QuitXHelpSection(
                    title: "App Updates",
                    body: "Settings > Applications > App Updates checks when you press Check. Apps with their own update feed show Download and Open App, App Store apps open their App Store page, and Homebrew casks (shown only when Homebrew is installed) show Upgrade, which runs brew upgrade --cask for that app. A cask that needs your password can't be upgraded from here; the error is shown instead."
                ),
                QuitXHelpSection(
                    title: "System Health",
                    body: "Settings > System > System Health looks at disk space, the startup disk's health, startup items whose program is gone, damaged settings files, Time Machine local snapshots, and the size of your logs. It only looks: nothing is changed and no administrator rights are needed. Checks that can't run on your Mac are not shown."
                )
            ]
        ),
        QuitXHelpTopic(
            id: "finder-trash",
            category: .automation,
            title: "Finder and Trash",
            symbol: "folder",
            summary: "Optionally include Finder windows and Empty Trash in the app list.",
            sections: [
                QuitXHelpSection(
                    title: "Finder windows",
                    body: "The Finder item closes open Finder windows in one click. It does not terminate Finder itself."
                ),
                QuitXHelpSection(
                    title: "Empty Trash",
                    body: "The Trash item permanently empties Trash without Finder confirmation. Review Trash before selecting this action."
                ),
                QuitXHelpSection(
                    title: "Enable extras",
                    body: "Open Settings > Advanced and toggle Include Finder Windows in list or Include Empty Trash in list."
                )
            ]
        ),
        QuitXHelpTopic(
            id: "shortcuts",
            category: .preferences,
            title: "Keyboard Shortcuts",
            symbol: "command",
            summary: "Configure global shortcuts for opening QuitX, quitting apps, minimizing windows, Keep Awake, and more.",
            sections: [
                QuitXHelpSection(
                    title: "Available global shortcuts",
                    body: "Settings > Shortcuts provides customizable global hotkeys for Open QuitX, Quit selected apps, Force quit selected apps, Open Settings, Refresh app list, Open Help, Open What's New, Open Uninstall Apps, Minimize All Windows, and Toggle Keep Awake. Each is off until you turn it on. Record any unique key combination."
                ),
                QuitXHelpSection(
                    title: "In-app key commands",
                    body: "While QuitX is open: use Cmd-A to toggle select all, Cmd-, for Settings, Cmd-? for Help, Cmd-I for About, Esc to cancel confirmation or close, and Return to confirm."
                ),
                QuitXHelpSection(
                    title: "Shortcut conflicts",
                    body: "Avoid hotkeys already registered by macOS. If a shortcut does not trigger, check System Settings > Privacy & Security > Input Monitoring."
                )
            ]
        ),
        QuitXHelpTopic(
            id: "permissions",
            category: .preferences,
            title: "Permissions",
            symbol: "lock.shield",
            summary: "Understand what macOS permissions QuitX uses and how to grant or repair them.",
            sections: [
                QuitXHelpSection(
                    title: "Required and optional permissions",
                    body: "Open Settings > Permissions to inspect Accessibility (used by Windows actions and Quit when last window closes), Full Disk Access (direct Trash and Mail cleanup without Finder prompts), Finder Automation (Apple Events fallback for protected Trash actions), Login Items approval for launch at login, and Notifications for CPU hog, memory rescue, and update alerts."
                ),
                QuitXHelpSection(
                    title: "Grant, reveal, or repair",
                    body: "Each permission card shows its live macOS status and primary action to grant or open System Settings. If Accessibility shows Needs repair after an app update, use the card action, Show QuitX in Finder, or toggle QuitX off and back on under Privacy & Security."
                )
            ]
        ),
        QuitXHelpTopic(
            id: "settings",
            category: .preferences,
            title: "Settings and Updates",
            symbol: "gearshape",
            summary: "Find your way around Settings, app configuration, and verified in-app updates.",
            sections: [
                QuitXHelpSection(
                    title: "Finding your way around",
                    body: "Settings opens on Overview: a card for every feature with its current state, like On, Off or Normal. Click a card to jump to its page. The sidebar groups pages into App, Quitting, Applications, System, Cleanup, Developer Cleanup, Developer, QuitX, and More Apps (Marquee, Hopilo, and Keyli). Search settings… finds a page by any word, such as sleep, docker or liquid glass. Press Return to open the first match."
                ),
                QuitXHelpSection(
                    title: "General, Shortcuts, Permissions & Automation",
                    body: "Settings > General controls startup, sounds, menu bar stats (CPU, memory, GPU, battery, Cleanup, and Ports), Quick Clean mode (Manual or Auto with custom threshold), macOS 26 Liquid Glass vs Classic appearance theme, sort order, and defaults. Settings > Shortcuts records global hotkeys. Settings > Permissions manages Accessibility, Full Disk Access, Finder Automation, Login Items, and Notifications. Settings > Automation configures sleep scheduling, quit-on-last-window-close, health rescue thresholds, and Auto Quit. Settings > Advanced manages background apps, music protection, default selection, tips, confirmations, and Finder/Trash."
                ),
                QuitXHelpSection(
                    title: "Exclude",
                    body: "Settings > Exclude protects chosen apps (and listening ports when port killing is enabled) from manual batch quits and automated quit rules."
                ),
                QuitXHelpSection(
                    title: "Applications & Cleanup",
                    body: "Settings > Applications contains Uninstall Apps, Leftovers for files from apps no longer installed, Login Items, Default Apps, and App Updates. Settings > System has System Health and Keep Awake. Cleanup lets you review System Junk, User Cache (including caches inside Application Support that aren't in use), Mail Files, Trash Bins, Large & Old Files, Installers, and AI Apps; Developer Cleanup covers Xcode, Homebrew, Node, Docker, Package Caches, and Project Builds (leaving Docker images and volumes untouched). Removals retry recursively on partially protected folders, remeasure any locked leftovers so remaining sizes and file counts stay accurate, and always require confirmation before permanent deletion; Large & Old Files never start selected."
                ),
                QuitXHelpSection(
                    title: "About & Updates",
                    body: "Settings > About shows current app version, links to contact developer support, and includes Check for Updates. Updates download, verify checksums and signatures, and install automatically."
                ),
                QuitXHelpSection(
                    title: "Reset defaults",
                    body: "Click Reset All Settings in Settings > General to restore QuitX configuration defaults to their initial clean state."
                )
            ]
        ),
        QuitXHelpTopic(
            id: "troubleshooting",
            category: .support,
            title: "Troubleshooting",
            symbol: "wrench.and.screwdriver",
            summary: "Resolve missing apps, relaunching helpers, permissions, cleanup locks, and quit failures.",
            sections: [
                QuitXHelpSection(
                    title: "App is missing",
                    body: "Clear the Search box. Verify the app is not in Excluded apps. Enable View background apps in Settings > Advanced if the process has no regular window."
                ),
                QuitXHelpSection(
                    title: "App returns after quitting",
                    body: "Login items, launch agents, or parent apps can automatically restart background helpers. Check System Settings > General > Login Items."
                ),
                QuitXHelpSection(
                    title: "Badges and indicators",
                    body: "A flame badge indicates CPU usage over your chosen limit. A red triangle indicates an app that resisted normal quit — hold Option to force quit it."
                ),
                QuitXHelpSection(
                    title: "Protected files remain after cleanup",
                    body: "macOS System Integrity Protection, active file locks, or missing Full Disk Access can block parts of a folder. QuitX deletes everything inside that it can, updates remaining item sizes accurately, and reports protected items separately."
                ),
                QuitXHelpSection(
                    title: "Quit or shortcut fails",
                    body: "Open Settings > Permissions to see which macOS permissions QuitX has, then allow, repair or reset the missing ones. Restart QuitX after granting permissions."
                )
            ]
        ),
        QuitXHelpTopic(
            id: "privacy-support",
            category: .support,
            title: "Privacy and Support",
            symbol: "hand.raised",
            summary: "Learn what stays local and how to request help.",
            sections: [
                QuitXHelpSection(
                    title: "100% local operation",
                    body: "App discovery, resource monitoring, exclusions, rules, and quit actions run entirely locally on your Mac. No usage tracking or telemetry is collected."
                ),
                QuitXHelpSection(
                    title: "Network access",
                    body: "QuitX connects to the internet to check for its own updates from official GitHub releases and download cryptographically verified packages. App Updates connects only when you press Check: it reads each app's update feed, asks Apple for the latest App Store versions of your App Store apps, and runs Homebrew if it's installed."
                ),
                QuitXHelpSection(
                    title: "Contact support",
                    body: "Click Contact in Settings > About or open Help to get assistance. Emails open in your default mail app with your app version and macOS version prefilled."
                )
            ]
        )
    ]

    static let byCategory: [(category: QuitXHelpCategory, topics: [QuitXHelpTopic])] = {
        QuitXHelpCategory.allCases.compactMap { cat in
            let matching = all.filter { $0.category == cat }
            return matching.isEmpty ? nil : (category: cat, topics: matching)
        }
    }()
}

@MainActor
final class HelpViewState: ObservableObject {
    @Published var selection: String? = QuitXHelpTopic.all.first?.id
    @Published var searchText = ""
    @Published var hoveredTopicId: String?
}

struct HelpView: View {
    @StateObject private var state = HelpViewState()
    @ObservedObject private var configStore: ConfigStore = ConfigStore.shared

    private var filteredTopics: [QuitXHelpTopic] {
        QuitXHelpTopic.all.filter { $0.matches(state.searchText) }
    }

    private var selectedTopic: QuitXHelpTopic? {
        guard let selection = state.selection else { return filteredTopics.first }
        return QuitXHelpTopic.all.first { $0.id == selection }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar

            detail
        }
        .frame(minWidth: 740, maxWidth: .infinity, minHeight: 520, maxHeight: .infinity)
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
        .onChange(of: state.searchText) {
            guard !filteredTopics.contains(where: { $0.id == state.selection }) else { return }
            state.selection = filteredTopics.first?.id
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            stickySearchHeader

            topicList
                .padding(.top, 6)
                .padding(.bottom, 12)
        }
        .frame(width: 220)
        .frame(maxHeight: .infinity)
        .background(QuitXTheme.cardBackground)
    }

    private var stickySearchHeader: some View {
        VStack(spacing: 0) {
            QuitXSearchField(
                placeholder: "Search help…",
                text: $state.searchText,
                animateClearButton: true
            )
            .padding(.horizontal, 10)
            .padding(.top, 38)
            .padding(.bottom, 8)

            Divider()
                .opacity(0.35)
        }
        .background(QuitXTheme.cardBackground)
    }

    private var topicList: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 14) {
                let trimmedQuery = state.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedQuery.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SEARCH RESULTS (\(filteredTopics.count))")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.secondary)
                            .padding(.horizontal, 10)
                            .padding(.bottom, 2)

                        if filteredTopics.isEmpty {
                            VStack(spacing: 6) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 18))
                                    .foregroundStyle(Color.secondary.opacity(0.5))
                                Text("No matching topics")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(Color.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 24)
                        } else {
                            ForEach(filteredTopics) { topic in
                                topicRow(topic)
                            }
                        }
                    }
                } else {
                    ForEach(QuitXHelpTopic.byCategory, id: \.category) { section in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(section.category.rawValue.uppercased())
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Color.secondary)
                                .padding(.horizontal, 10)
                                .padding(.bottom, 2)

                            ForEach(section.topics) { topic in
                                topicRow(topic)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func topicRow(_ topic: QuitXHelpTopic) -> some View {
        let isSelected = state.selection == topic.id
        return Button {
            state.selection = topic.id
        } label: {
            HStack(spacing: 8) {
                Image(systemName: topic.symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isSelected ? QuitXTheme.accent : Color.secondary)
                    .frame(width: 18)

                Text(topic.title)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? QuitXTheme.accent.opacity(0.18) : (state.hoveredTopicId == topic.id ? Color.primary.opacity(0.05) : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered in
            if isHovered {
                state.hoveredTopicId = topic.id
            } else if state.hoveredTopicId == topic.id {
                state.hoveredTopicId = nil
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let topic = selectedTopic {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        contentHeader(for: topic)

                        ForEach(Array(topic.sections.enumerated()), id: \.offset) { _, section in
                            sectionCard(section)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 28)
                    .padding(.top, 40)
                    .padding(.bottom, 20)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                footerLinks(for: topic)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 14)
                    .background(QuitXTheme.paneBackground)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(topic.id)
            .background(QuitXTheme.paneBackground)
        } else {
            VStack(spacing: 9) {
                Image(systemName: "questionmark.circle")
                    .font(.system(size: 32))
                    .foregroundStyle(Color.secondary)
                Text("Select a Help Topic")
                    .font(.system(size: 14, weight: .semibold))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(QuitXTheme.paneBackground)
        }
    }

    private func contentHeader(for topic: QuitXHelpTopic) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(topic.title)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Color.primary)

            Text(topic.summary)
                .font(.system(size: 12.5))
                .foregroundStyle(Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 4)
    }

    private func sectionCard(_ section: QuitXHelpSection) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(section.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.primary)

            VStack(alignment: .leading, spacing: 6) {
                Text(section.body)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.primary.opacity(0.88))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)

                if !section.bullets.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(section.bullets, id: \.self) { bullet in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("•")
                                    .foregroundStyle(Color.secondary)
                                Text(bullet)
                            }
                            .font(.system(size: 12))
                            .foregroundStyle(Color.primary.opacity(0.88))
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(QuitXTheme.cardBackground, in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.primary.opacity(0.09), lineWidth: 0.5)
            )
        }
    }

    @ViewBuilder
    private func footerLinks(for topic: QuitXHelpTopic) -> some View {
        HStack(spacing: 8) {
            switch topic.id {
            case "quick-start":
                Button("Open Settings") {
                    SettingsWindowController.shared.show(tab: .general)
                }

            case "app-list":
                Button("General Settings") {
                    SettingsWindowController.shared.show(tab: .general)
                }
                Button("Manage Exclusions") {
                    SettingsWindowController.shared.show(tab: .exclude)
                }

            case "quit-modes":
                Button("Quit Mode Settings") {
                    SettingsWindowController.shared.show(tab: .general)
                }
                Button("Shortcuts") {
                    SettingsWindowController.shared.show(tab: .shortcuts)
                }

            case "exclude":
                Button("Exclude Settings") {
                    SettingsWindowController.shared.show(tab: .exclude)
                }
                Button("Add Apps") {
                    ExcludeAppPickerWindowController.shared.show()
                }

            case "auto-quit":
                Button("Auto Quit Settings") {
                    SettingsWindowController.shared.show(tab: .automation)
                }

            case "finder-trash":
                Button("Finder & Trash Settings") {
                    SettingsWindowController.shared.show(tab: .advanced)
                }

            case "shortcuts":
                Button("Shortcuts Settings") {
                    SettingsWindowController.shared.show(tab: .shortcuts)
                }

            case "settings":
                Button("Open Settings") {
                    SettingsWindowController.shared.show()
                }
                Button("About & Updates") {
                    SettingsWindowController.shared.show(tab: .about)
                }

            case "troubleshooting":
                Button("Open Settings") {
                    SettingsWindowController.shared.show()
                }
                Button("Contact Support") {
                    guard let url = QuitXConstants.contactURL() else { return }
                    NSWorkspace.shared.open(url)
                }

            case "privacy-support":
                Button("About QuitX") {
                    SettingsWindowController.shared.show(tab: .about)
                }
                Button("Contact Support") {
                    guard let url = QuitXConstants.contactURL() else { return }
                    NSWorkspace.shared.open(url)
                }

            default:
                Button("Open Settings") {
                    SettingsWindowController.shared.show()
                }
            }

            Spacer()

            if topic.id != "troubleshooting" && topic.id != "privacy-support" {
                Button("Contact Support") {
                    guard let url = QuitXConstants.contactURL() else { return }
                    NSWorkspace.shared.open(url)
                }
            }

            Button("Report an Issue") {
                NSWorkspace.shared.open(QuitXConstants.issuesURL)
            }
        }
        .controlSize(.small)
    }
}
