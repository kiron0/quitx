# Changelog

All notable changes to QuitX macOS App will be documented in this file.

## 1.6.0

### Added

- **Free Ports After Sleep**: Settings ▸ Automation ▸ Sleep has a new Also free listening ports option. When your Mac wakes after sleeping through your scheduled hours, QuitX first frees every port the Ports tab could kill (dev servers, databases, Docker containers), then quits apps. It uses your Ports kill mode, skips excluded ports and macOS services, and needs port killing turned on in Settings ▸ Ports. Freeing ports first also stops Terminal from asking about running processes when it quits.

### Fixed

- **Ports Scan Hang**: Two port scans with different settings at the same time (for example opening the Ports tab while a background scan ran) could spin forever and freeze port listing. Waiting scans now hand over cleanly.
- **Safer Administrator Removal**: Removing files with an administrator password now deletes each item relative to its folder as checked, so a folder swapped for a link while the password prompt is open can't redirect the deletion elsewhere.
- **Safer Administrator Updates**: When an update needs an administrator password, the copied app is now owned by root and its code signature is checked again before it replaces QuitX, so the staged copy can't be changed between the check and the install.
- **Docker Stop Input Check**: Only real container IDs are passed to `docker stop` and `docker kill`.
- **Log Formatting**: Two log messages no longer treat error text as a format string.

### Changed

- **Installer Requires a Checksum**: The `install` script now refuses a release without a valid SHA-256 checksum, matching the in-app updater.
- **CI Token Scope**: The CI workflow runs with read-only repository access.

## 1.5.0

### Added

- **Fan Speeds**: The Sensors window lists each fan's current speed, read from the Mac's system management controller without administrator rights. Macs without fans show "This Mac has no fans."
- **Heat Alerts**: Settings ▸ Automation can notify you when the processor stays at or above a limit from 70 to 105 °C (default 95 °C) for 2 minutes. It checks every 15 seconds and alerts again only after the processor cools by 5 °C. Nothing quits on its own. Shown only on Macs that report temperatures to apps.
- **Thermal State**: The Sensors window shows the macOS thermal state (Normal, Warm, Throttling, Critical) and what it means.
- **Temperature History**: The Sensors window charts the processor temperature and its peak while it is open.
- **Temperature Unit**: Settings ▸ General ▸ Temperature switches between °C and °F for the menu bar, the Sensors window and heat alerts.
- **Sensor Sorting**: Sort the sensor list by name or hottest first. The choice is saved.

### Changed

- **Readable Sensor Names**: Sensors are grouped into Processor, Graphics, Storage, Battery and Other, with names such as Die 3, Performance Core 1 and SSD. The second sensor bank keeps counting instead of repeating numbers. Hover a row to see the raw sensor name.
- **Quick Clean Remembers Your Choices**: The categories you tick or untick in Quick Clean are saved and kept after QuitX restarts.

### Fixed

- **Auto Quick Clean Scope**: Auto Quick Clean cleaned every safe category even when you had unticked it. It now cleans only the safe categories ticked in Quick Clean, and never Trash.
- **Cleanup Size in the Menu Bar**: The menu bar Cleanup stat used the default categories instead of your ticked ones, so it could differ from Quick Clean.
- **One Quick Clean Size**: Quick Clean and the menu bar counted app caches inside Application Support that Auto Quick Clean never counted, so the size you saw could cross your limit while Auto Quick Clean saw less and never ran. Now caches whose app is open (matched by name, app file or bundle ID) are left out of Quick Clean, the menu bar, manual cleans and Auto Quick Clean, and come back as soon as the app quits. Caches of closed apps are counted and cleaned automatically.
- **Bogus Sensor Readings**: Unconnected sensors reporting around -1.6 °C and the `tcal` calibration value no longer appear in the sensor list.
- **Processor Temperature**: Averages only processor sensors. When there are none, the Sensors window shows the warmest sensor instead of labelling it as the processor.
- **Macs Without Sensors**: The Sensors window said "Reading sensors…" forever on Macs that don't report temperatures. It now says so.
- **Fan Note**: Removed the incorrect note that fan speeds need administrator rights.
- **Private Update Checks**: Update checks and update downloads used the shared URL cache and cookie store. They now use ephemeral sessions that keep no cookies and write nothing to the disk cache.
- **Port History Secrets**: Redaction now also covers prefixed keys such as `AWS_SECRET_ACCESS_KEY=`, flags such as `--client-secret` and `--access-key`, and bare `ghp_`, `github_pat_`, `xox?-`, `sk-` and `AKIA` tokens in saved port history and diagnostics.
- **Port Killing Guard**: Stopping a port refuses PID 1 (launchd), invalid PIDs and QuitX's own process before sending any signal.
- **Homebrew Cask Names**: A cask name that starts with `-` or contains other characters is refused instead of being passed to `brew upgrade --cask`.
- **Stale App Locations**: Relaunching apps after a memory-pressure or rescue quit looked up each app's location once per session, so a moved app or one installed later wasn't found. Missing locations are now looked up again.
- **Uninstall Apps Observers**: Uninstall Apps kept checking running apps on every app launch and quit after the Settings window closed. It now stops when the window closes.

## 1.4.0

### Added

- **Sensors and Disk in the Menu Bar**: Two new menu bar stats. **Sensors** shows the processor temperature and opens a scrollable list of every temperature the Mac reports. **Disk** shows free space on the startup disk and opens every mounted volume's usage with read and write activity. Sensors appears only on Macs that report temperatures to apps.
- **App Updates**: Settings ▸ Applications ▸ App Updates checks, when you press **Check**, each app's update feed, the App Store versions of your App Store apps, and Homebrew casks when Homebrew is installed. Download, open, or upgrade from the list.
- **System Health**: Settings ▸ System ▸ System Health is a read-only check of disk space, startup disk health, startup items whose program is gone, damaged settings files, Time Machine local snapshots, and log size. Checks that can't run on your Mac are hidden.
- **Keep Awake**: Settings ▸ System ▸ Keep Awake, the menu bar right-click menu, or a new shortcut keeps the Mac awake until turned off or for 15 minutes to 5 hours, optionally with the display on. A cup in the menu bar shows it's on.
- **Minimize All Windows**: Minimize every visible app's windows from the menu bar right-click menu or a new shortcut.
- **Installers**: Cleanup ▸ Installers finds `.dmg` and `.pkg` installers at the top of Downloads and Desktop by their content, not only their name. Only files at least 7 days old start selected, and an iCloud-synced Desktop is left alone.
- **Project Builds**: Developer Cleanup ▸ Project Builds finds `node_modules`, `target`, `.venv`, `vendor`, `.next`, `.turbo`, `Pods`, `.pytest_cache`, and `.ruff_cache` in the folders you choose, each proven by a file its tool leaves. Only projects idle for 30 days start selected. Synced cloud folders are never searched.
- **Package Caches**: Developer Cleanup ▸ Package Caches covers pip, uv, Bun, pnpm, npx, Go, Cargo, Gradle, Maven, CocoaPods, JetBrains, Playwright, Cypress, and Hugging Face. Large re-downloads start unselected.
- **Battery Capacity**: The Battery window shows full charge and design capacity when the battery reports them.

### Changed

- **Uninstall Refuses Running Apps**: A running app can't be selected or removed in Uninstall Apps. Quit it first and the page unlocks by itself. QuitX no longer force quits apps to uninstall them.
- **User Cache**: Now includes app caches inside Application Support, such as `Cache` and `GPUCache`, and skips any that changed in the last 15 minutes because the app is probably running. App logs there are only included after 7 days. Auto Quick Clean leaves these for you to clean by hand.

### Fixed

- **Update Integrity**: Updates without a published checksum are refused instead of installed unchecked, and builds without a signing certificate only accept an update signed as QuitX.
- **Auto Quick Clean Repeat Notifications**: Files that couldn't be removed no longer count toward the threshold again, so Auto Quick Clean stops running every cycle and posting small "Freed" notifications that didn't match your limit.
- **Quick Clean Refresh During Cleaning**: Refreshing the Cleanup window while a clean was finishing no longer cuts the clean short or reports the wrong amount freed.

## 1.3.0

### Added

- **Individual Menu Bar Stat Items**: CPU, GPU, Memory, Battery, Ports, and Cleanup now run as separate menu bar items (`NSStatusItem`) with saved positions, avoiding truncation and letting you place each icon around menu bar manager toggles or the notch.
- **Detach Directly From Menu Bar**: Detach any stat icon one by one via `⌘`-drag out of the menu bar or right-click **Hide from Menu Bar**, keeping Settings in sync.
- **Low Power Mode Toggle & One-Time Permission**: Added an optional **Low Power Mode** permission in Settings ▸ Permissions (configured once via validated `/private/etc/sudoers.d/quitx-lowpowermode`, with one-click **Remove**). Once granted, the Battery window shows a live **Low Power Mode** switch that toggles Low Power Mode for the active power source without prompting again.
- **Memory Leak Alerts**: Turn on **Warn when an app's memory keeps growing** in Settings ▸ Automation. QuitX checks every 5 minutes and notifies you when an app's memory climbs steadily for an hour or more by more than your limit (512 MB to 16 GB, default 2 GB) without coming back down. The notification has **Restart** and **Quit** buttons; nothing quits on its own. Excluded apps and parts of macOS are skipped.
- **Login Items**: A new Settings ▸ Login Items page lists third-party launch agents and daemons with the app each belongs to and whether it's running. Turn any of them off or back on, show them in Finder, or remove them. Items whose app is gone are flagged and can be shown on their own. Your own agents change without a password and are moved to the Trash when removed; daemons and agents for all users ask for an administrator.
- **Battery Energy Use**: The Battery window now lists the apps using the most energy over the last hour, with average power for each and a button to quit it. Helper processes count toward their app, and parts of macOS are left out.
- **Move to Trash Instead of Deleting**: Turn on **Move removed files to Trash** in Settings ▸ Advanced to have the cleanup pages, Leftovers, and Uninstall Apps send files to the Trash so you can put them back. Trash Bins and Quick Clean still delete for good.

### Changed

- **Native Menu Bar Reordering**: Removed custom drag-to-reorder handles from Settings ▸ General stat chips in favor of native `⌘`-drag directly in the macOS menu bar.

### Fixed

- **Cleanup of read-only folders**: Quick Clean and other cleanup tools can now delete nested read-only folders you own without an administrator prompt.

### Security

- **Safer administrator actions**: Granting Low Power Mode permission, updating QuitX into a protected folder, and removing protected leftovers no longer run root commands on files in your temporary folder that other apps running as you could change first. Root now builds and checks everything itself.
- **AppleScript runs one at a time**: Administrator prompts, Finder Trash actions, and other scripts now share one queue, fixing a possible crash when two ran together.
- **Stricter update downloads**: Updates fail with a clear message when GitHub returns an error page, and only follow HTTPS redirects.
- **Port history redaction**: Passwords inside URLs (such as `postgres://user:pass@host`), `pwd`, and `credentials` values are now hidden in port history and diagnostics, including history saved by earlier versions.

## 1.2.9

### Added

- **Auto Quick Clean**: Quick Clean can now run in **Auto** mode alongside the existing **Manual** mode. When User Caches, User Logs, and Developer Caches together grow past your limit, QuitX cleans them in the background and posts a notification with the space freed. Trash is never emptied automatically.
- **Custom Clean Threshold with MB / GB**: Set the auto-clean limit anywhere from 100 MB to 500 GB in a search-style input with an MB / GB switch and stepper. Typed units (`800mb`, `2.5 GB`, `2g`) switch the unit automatically, and live validation explains empty, non-numeric, negative, zero, over-precise, and out-of-range values before anything is saved.
- **More Apps ▸ Keyli**: Discover Keyli in Settings, a free, open-source, and offline on-screen keyboard for your menu bar that types into any app without stealing its focus, featuring latching modifiers, mechanical sound packs, and 52 themes.

### Changed

- **Background Scan for Auto Clean**: The Background scan interval now also drives Auto Quick Clean and stays configurable whenever Auto mode is on, even with the menu bar Cleanup stat hidden. Low Power Mode stretches automatic scans to at most once an hour.
- **Quick Clean in Settings Overview**: A new Quick Clean card in Settings Overview shows whether Quick Clean is in Manual or Auto mode and opens its settings in one click.

### Fixed

- **Ship Script Test Run**: `ship.sh` now passes the Testing framework path to `swift test` and aborts when no passing test run is reported, so builds can no longer ship after silently running zero tests.

## 1.2.8

### Added

- **Default Apps Manager in Settings**: Added a dedicated Default Apps section in Settings to view and update macOS default handlers via Launch Services across 11 built-in categories (Browser, Email, PDF, Images, Video, Music, Code Editor, Documents, Archives, Calendar & Contacts, and Terminal & Remote).
- **Searchable App Chooser**: Picking `Other…` opens a dedicated App Chooser window that prioritizes suggested handlers, scans installed applications, supports instant search and keyboard navigation, and lets you browse for any app bundle.
- **Inspect by App & Custom Targets**: Browse any installed application via **By App** to inspect, claim, or clear its supported file types and URL schemes, or register custom extensions (`.ts`, `.mdx`), link schemes (`vscode:`), and UTTypes (`public.json`) with live validation, typo suggestions, and safety guards against overly broad system types.
- **One-Click Undo**: Default handler changes keep history so accidental reassignments can be rolled back immediately.

### Changed

- **Resilient Best-Effort Cleanup & Remeasurement**: Permanent removal now retries directory cleanup across multiple passes to delete every removable nested file inside partially protected folders, then remeasures remaining items so Cleanup byte and file counts update accurately.
- **Native Handler Picker Menu**: Replaced the SwiftUI dropdown with a custom AppKit menu displaying crisp application icons, active checkmarks, quick Finder reveal, and direct access to the App Chooser.
- **Pinned Mode Switcher in Default Apps**: Kept the `Categories` / `By App` / `Custom` segmented bar pinned above scrolled content and added a quick `Clear` action when inspecting an app.
- **Unified Search & Loading Views**: Extracted shared `QuitXSearchField` and `QuitXLoadingView` components for consistent search inputs, Liquid Glass focus states, clear buttons, and loading indicators across Default Apps, Settings, Popover, Ports, Uninstall, Cleanup, Leftovers, Exclusions, Help, and What's New.

### Fixed

- **App Chooser Window Sizing**: Fixed an AppKit/SwiftUI safe-area sizing issue where the Default Apps App Chooser expanded past its content height and left a transparent strip along the bottom edge.

## 1.2.7

### Added

- **More Apps ▸ Hopilo**: Discover Hopilo in Settings, a free and open-source local AI session manager that keeps your coding chats and touched files ready to continue across AI agents.
- **Hopilo Window Protection**: Hopilo (`io.coreify.hopilo`) is now protected from accidental termination when its last window closes, keeping its background daemon running.

### Changed

- **Helper Process Resource Aggregation**: The app list and popover now roll up CPU and memory usage from descendant helper daemons, workers, and renderers into their parent app, displaying a true picture of total system footprint without double-counting top-level apps.
- **Deep Child Process Termination**: App quit logic now captures full BSD process tree snapshots to track and terminate all nested child and grandchild processes, preventing orphaned background helpers.
- **Terminal Session Protection**: Normal quit commands on terminal emulators (such as Apple Terminal and iTerm2) leave detached shell background jobs running safely.
- **In-Place Site Downloads**: Download buttons on the website now start file downloads directly in the same tab instead of opening empty browser tabs, while repository and documentation links open in new tabs.
- **Precomputed Download Metrics**: Website download metrics are now precomputed twice daily via a scheduled GitHub Actions workflow, eliminating visitor GitHub API rate limits.
- **Optimized CI Workflows**: GitHub Actions CI now ignores website assets, documentation, and markdown changes to prevent redundant macOS Xcode builds.

## 1.2.6

### Added

- **Permissions Center in Settings**: A dedicated Permissions page in the Settings sidebar and an Overview status card unify monitoring for Accessibility, Full Disk Access, Finder Automation, Login Items, and Notifications with direct grant, reveal, and repair actions.

### Fixed

- **Accurate File Removal Verification**: Deletion verification now uses POSIX `lstat()` so permission-denied errors are no longer misidentified as successful removals.
- **Finder Trash Emptying**: When direct deletion of items in Trash is blocked without Full Disk Access, QuitX delegates removal to Finder via AppleScript, correctly targeting the `warns before emptying of trash` property to avoid dialog popups and AppleScript errors.
- **Port Grouping Headers**: Project grouping in the Ports tab no longer leaves missing header titles when a process has an empty, whitespace, or root working directory, cleanly falling back to "Other".
- **Port Group Ordering**: Groups in the Ports tab sort alphabetically in natural case-insensitive order, keeping catch-all groups ("Other" and "Local processes") neatly at the bottom.

### Changed

- **Targeted Full Disk Access Probes**: Access checks now probe only user directories guarded by macOS privacy controls (`~/.Trash`, `~/Library/Mail`, `~/Library/Safari`, `~/Library/Messages`, TCC database), eliminating unnecessary filesystem scans.
- **Clearer Cleanup Reporting**: Quick Clean summaries explicitly report when locked or permission-restricted files couldn't be removed instead of ambiguously reporting them as in use.

## 1.2.5

### Changed

- **Cleaner Popover Navigation**: The popover tab bar is automatically hidden when the Ports menu bar count is enabled, keeping navigation clean while Ports has its own dedicated menu bar item.
- **Robust Trash Scanning**: When direct directory access to `~/.Trash` is restricted, QuitX falls back to querying Finder so Trash item counts and sizes remain accurate.
- **Thorough Helper Process Termination**: Quitting an app now cleans up orphaned helper daemons reparented to `launchd`. Force Quit mode also gathers and terminates spawned external worker processes without affecting sibling app instances.

## 1.2.4

### Changed

- **Popover Opens Where You Clicked**: The QuitX menu bar icon always opens the Apps tab, and the Ports menu bar stat opens Ports on its own, without the tab bar, right below the Ports stat. Clicking the Ports stat again closes it. The last selected tab is no longer remembered.
- **Single-Box Changelog**: Release notes in What's New now live in a single unified container box with fixed header and footer navigation, and scrolling scoped strictly to the boxed content.
- **Playful Settings Tooltips**: Converted plain, technical descriptions across Shortcuts, Ports, and Exclusions into engaging, humorous tooltips with emoji icons.
- **Quick Clean Icon**: Quick Clean uses `bubbles.and.sparkles` instead of `sparkles`, keeping sparkles reserved for What's New.

### Fixed

- **Complete Trash List**: Trash Bins and Quick Clean missed items that Finder's Trash shows: empty files and folders (anything under 1 byte was skipped), hidden files, items deleted from iCloud Drive (`~/Library/Mobile Documents/com~apple~CloudDocs/.Trash`), and items deleted from external drives (`/Volumes/<drive>/.Trashes/<uid>`). Removal from a drive's Trash is allowed only inside your own `.Trashes/<uid>` folder. The Trash page also rescans every time you open it instead of showing an old scan, and other cleanup pages rescan when their last scan is over a minute old.

### Removed

- **Legacy Settings**: Dropped the unused `quitOnScreenLock` option and the old fallback that turned on CPU, Memory and GPU menu bar stats from `showMenuBarStats` when a saved config had no per-stat flags. Missing flags now use their defaults.

## 1.2.3

### Added

- **Applications in Settings**: Uninstall Apps now lives in the Settings sidebar instead of a detached window, with a separate Leftovers scanner for files belonging to apps no longer installed.
- **Cleanup Scanners**: Added review-first pages for System Junk, User Cache, Mail Files, Trash Bins, Large & Old Files, AI Apps, Xcode Junk, Homebrew, Node, and Docker caches.
- **Quick Clean**: New Cleanup menu bar stat (`menuBarShowCleanup`, off by default) shows reclaimable cache space and opens a Quick Clean window. User Caches, User Logs and Developer Caches are marked Safe and preselected; Trash is marked Caution and left unticked. Cleaning always asks for confirmation, deletes permanently without an administrator prompt, then rescans. Settings ▸ General sets how often it rescans when the window opens (Always, 1, 5 or 15 min; default 1 min) and in the background for the menu bar size (5, 10 or 30 min, or 1 hr; default 10 min).
- **Styled DMG**: `Scripts/make-dmg.sh` builds the installer with `dmgbuild`: a Retina background from `Support/DMG` (title, "Drag QuitX onto Applications to install", arrow), 128 pt icons for QuitX.app and Applications, hidden toolbar and sidebar, and the app icon as the volume icon. It falls back to a plain DMG if `dmgbuild` can't be installed. The release workflow uses it.
- **Support Link**: Added Buy Me a Coffee to the About page.
- **Reorder Menu Bar Stats**: Drag CPU, GPU, Memory, Battery, and Ports chips in Settings ▸ General to set their menu bar order (`menuBarStatOrder`). Click hit-testing follows the custom order. The Ports chip replaces the "Show listening port count" switch in Settings ▸ Ports.

### Fixed

- **Quit Mode Everywhere**: Auto Quit and app quit timers always quit politely and the high-CPU / memory rescue always force quit, whatever Settings said. Every automatic quit now follows the Normal / Force Quit setting (`QuitXConfig.prefersForceQuit`).
- **Auto Quit After Wake**: Time the Mac spent asleep counted as inactivity, so after a long sleep every app past its timeout was quit within a minute of waking. Sleep time is now excluded.
- **Quit After Sleep**: Apps often stayed open or "running in background" after sleep. The quit path called a plain `terminate()` on each app, ignored the Force Quit setting (the wake quit was hard-coded to `force: false`), skipped helper processes and the background-app retry that manual quits use, and also fired while macOS was already going to sleep. Sleeping now only records the time; when the Mac wakes and the sleep overlapped the scheduled hours, QuitX runs the same `QuitService` quit as Quit All with the configured Normal or Force Quit mode.
- **Battery Temperature**: macOS 27 no longer publishes `Temperature` on `AppleSmartBattery`, so the Battery window showed "—". QuitX now falls back to the SMC battery sensors (`TB0T`, then `TB1T`/`TB2T`) and reads IORegistry temperatures as centi-Celsius.
- **Quick Clean Window**: As wide as the main menu; the confirmation dimming stays inside the rounded window. Rescans keep the categories you ticked instead of resetting them.
- **Scans Stop When Cancelled**: Cleanup, Quick Clean, Leftovers and uninstall scans now stop when you leave the page, close Settings, or rescan. Cancellation used to stop at a detached task, so long scans like Large & Old Files kept running.
- **Lower Memory During Scans**: Measuring big folders drains temporary objects per file instead of holding them until the scan ends.
- **Quieter Last Window Watching**: Window observers re-read an app's window list at most every 5 seconds (new windows still arrive instantly by notification), and apps with windows visibly on screen skip the accessibility window count. The poll loop's sampled time dropped about 5x.

### Changed

- **Permanent Removal**: Confirmed uninstall, leftover, and cleanup selections are deleted permanently instead of being moved to Trash.

## 1.2.2

### Added

- **Settings Redesign**: Fixed 860×600 window with a Help-style sidebar and search (`SettingsRootView`, `SettingsNavigationModel`). It opens on **Overview**, featuring a status card per feature (`SettingsFeature`) showing current state (On, Off, Normal, item counts) that navigates to the page when clicked. Pages are grouped into App (General, Shortcuts), Quitting (Automation, Advanced, Exclude), Developer (Ports), and QuitX (About).
- **More Apps ▸ Marquee**: Integrated Marquee promo banner in Settings Overview and a dedicated page (`MarqueePromoView`) detailing Marquee's features, links, and releases.
- **Marquee Protection**: `io.github.treposting.marquee` is now protected from "Quit when last window closes", keeping the Marquee menu bar helper running when its window is dismissed.

### Changed

- **Settings Redesign Polish**: Redesigned About tab with resource links (Help Center, What's New, Report an Issue), custom outline Docker/system icons, and app bundle icons in settings.
- **Search Fields**: Search fields in Classic appearance use the same text background as the menu's search field.
- **Live Port Count & Menu Bar Stats**: The listening port count in the menu bar now follows your Ports refresh setting (even at 1s) instead of updating every 15 seconds. Repeat scans reuse previous metadata when listeners are unchanged, saving CPU wakeups.
- **Confirmation Overlay**: Updated styling for quit and kill action confirmation dialogs to match the macOS dark surface aesthetic.
- **Performance Optimizations**: Streamlined background refresh loops for menu bar stats and port scanning to reduce CPU wakeups when idle.
- **Updated Demo & Marketing Assets**: Refreshed demo video and marketing screenshots showcasing the Ports tab, Menu Bar Stats detail panel, and new Settings dashboard.

## 1.2.1

### Added

- Ports tab: **Settings ▸ Ports ▸ Enable port killing** adds an Apps / Ports switch above the main button in the menu. Every option in the tab stays disabled until it's enabled, and the switch disappears when it's off. The last tab used is remembered (`PopoverTab`, `QuitXPopoverTab` in `UserDefaults`).
- The Ports list (`PortListViewModel`, `PortService`, `DockerService`) shows TCP listeners (UDP optional) with app, command, folder, Docker container, exposure, memory and CPU, refreshes on its own every 2, 3, 5 or 10 seconds while open, and updates CPU and memory every 2 seconds.
- The main button follows the tab: Quit / Force Quit for apps, Kill / Force Kill for ports, with the same confirmation card. Hold ⌥ or set **Default: Force kill** for SIGKILL.
- Kill escalates SIGTERM to SIGKILL only when needed, verifies the port was released, kills dev-server process trees, stops Homebrew services with `brew services` and Docker ports by stopping the container (10 s grace). Process identity is rechecked before every signal; macOS services and apps with windows are protected.
- Row menu: Details, Trace Process Tree, Interrupt (SIGINT), exclude, copy port / PID / command, Open Terminal Here, Open in Browser.
- Settings ▸ Ports: refresh interval, UDP, listening port count in the menu bar stats item (next to CPU, memory, GPU and battery; click it to open the Ports tab), grouping (project, Docker, process), sort, default signal, confirmation, select-all default, and a shortcut to the excluded ports. **Add Ports…** in Settings ▸ Exclude ▸ Ports opens a window (`ExcludePortPickerView`) to pick listening ports or type ports and ranges with validation (`PortEntryParser`).
- Gear menu on the Ports tab: Refresh Ports, Export Port Diagnostics (secrets redacted), Copy Recent Listener History, Port Settings.
- Faster port discovery: `SocketScanner` reads listening sockets and working directories from the kernel (libproc) in a few milliseconds instead of spawning `lsof` (about 320 ms); `ps` only covers listeners and their parents, and `docker ps` runs only when a container runtime owns a port. Background scans for the menu bar count run every 15 s.
- Excluded ports are managed in Settings ▸ Exclude, which shows Apps / Ports tabs when port killing is on (remembered between visits). Each excluded port shows the app listening on it, with select, remove and Add Ports….
- Less CPU when idle: Quit When Last Window Closes no longer rebuilds its app list every second. It used to query LaunchServices once per running app per second (`NSRunningApplication.isTerminated` and friends) and compare every app with every other app; it now keeps an index that is rebuilt only when apps launch or quit (or at most once a minute), and checks liveness with `kill(pid, 0)`. The app list and Auto Quit skip the same LaunchServices round trips.
- Fixed: switching between the Apps and Ports tabs could freeze and crash QuitX (an endless layout pass caused by a per-frame loading animation and resizing the menu during layout).
- Fixed: the Ports view model no longer reads a main-actor singleton in a default argument (Swift 6 warning).
- Settings ▸ General ▸ Menu Bar: **Refresh** picks how often menu bar stats update (every 1, 2, 3, 5 or 10 seconds, `menuBarRefreshSeconds`).
- Removed **Save power on battery**. It slowed menu bar stats (now the Refresh setting), slowed live checks, and silently halved Auto Quit timeouts on battery, which made timers unpredictable. QuitX now follows macOS Low Power Mode instead: menu bar stats wait at least 5 s and CPU hog checks 10 s while it's on. Auto Quit always uses the timeout you set.
- Removed the Docker stop timeout setting; Docker containers get a fixed 10 s to stop before Docker kills them.
- Website: live total download count from GitHub Releases in the hero, refreshed every 5 minutes.

### Changed

- The menu is 330 pt wide (was 270) and Settings 560 pt (was 480).
- Faster update preparation: the updater mounts the downloaded disk image with `-noverify -noautofsck -noautoopen`, skipping hdiutil's full checksum pass (the SHA-256 digest and code signature are still checked), and releases are built as `ULFO` (LZFSE) disk images, which decompress faster than `UDZO`. The terminal installer mounts the same way.

- Menu item labels: **About** and **Quit** in the menu bar right-click menu, popover gear menu, and Help view are now explicitly labeled **About QuitX** and **Quit QuitX** for clarity.

## 1.2.0

### Added

- App uninstaller: **Uninstall** in the app row's ••• menu opens a window (`UninstallWindowController`, `UninstallView`) that scans for the app bundle and its leftovers with `AppUninstaller`. Results are grouped (Application, Application Support, Caches, Preferences, Containers, Saved State, Logs, Launch Items, Other Files) with sizes and file counts, every item preselected, Select All / Deselect All, and a **Remove N files (size)** button in the QuitX button style.
- Bulk uninstall: **Uninstall Apps** in the popover gear menu and the menu bar icon's right-click menu lists installed apps (search, sizes, Running and Menu Bar tags, multi-select). **Review N Apps** scans them together, grouped by app, with one **Uninstall N Apps** button.
- Uninstaller scan animation & details: pulsating radar wave and glowing orb animation during scan; leftover rows display full file paths.
- Hovering a leftover shows **Show in Finder** and **Remove** buttons for that item alone.
- Every removal asks first with the QuitX confirmation card.
- `Scripts/qa-bridge.sh` is tracked again and gains `check [filter]` (build, then test).
- Leftovers are matched by bundle identifier in `~/Library` (Application Support, Application Scripts, Containers, Group Containers, Caches, HTTPStorages, WebKit, Cookies, Preferences, ByHost, Saved Application State, Logs, DiagnosticReports, LaunchAgents), `/Library` (Application Support, Caches, Preferences, Logs, LaunchAgents, LaunchDaemons, PrivilegedHelperTools) and temporary folders. Folder-name matching is limited to Application Support, Caches and Logs, and skips names shorter than 4 characters or generic ones. Documents, Desktop and the home folder are never searched.
- Removal force quits the app on purpose (every instance, and processes whose executable is inside its bundle) and waits up to 5 seconds; if it can't, that app's files are left alone. Then items move to the Trash. Items the user can't move are retried with an administrator prompt. Apple apps, `/System` apps, helpers inside other bundles, translocated copies and QuitX itself are not eligible.
- `HardwareCapabilities` detects an internal battery (IOKit power sources) and GPU statistics.
- Settings ▸ General: inline **Allow in Login Items** button appears when macOS requires approval for Open QuitX at login.

### Changed

- Removed the legacy update path for QuitX 1.1.8 and earlier: releases no longer publish `updates.json` and `Scripts/sign-update.sh` is gone. Those versions can update from the website or the Releases page.
- The battery stats panel no longer resizes while loading: it shows its final layout with an animated battery icon and placeholder rows, and always reserves all seven detail rows.
- Settings ▸ General hides the Battery menu bar stat and Settings ▸ Automation hides **Save power on battery** on Macs without a battery; the GPU stat is hidden when macOS reports no GPU statistics. The menu bar uses `QuitXConfig.hardwareAdjusted`, so settings synced from a MacBook don't produce an empty stats item.

## 1.1.9

### Added

- In-app updates come straight from GitHub Releases: `UpdateChecker` reads `GET /repos/kiron0/quitx/releases/latest` with an `ETag` cache (304 responses are free of the rate limit), ignores drafts and pre-releases, and picks the `QuitX-vX.dmg` asset. Checks run 20 s after launch, every 6 hours and on wake.
- An available update shows a red dot on the menu bar icon and an **Update to vX…** / **Restart to Update to vX** item at the top of the status menu and the popover menu, plus one notification per version.
- Settings ▸ General: **Check for updates automatically** (existing `autoUpdate`) and **Download and prepare updates automatically** (`autoInstallUpdates`, default off).
- Repository `docs/` (`HOW-IT-WORKS.md`, `SIGNING.md`), `site/` landing page deployed by `.github/workflows/pages.yml`, and `video/` (time-driven `demo.html` rendered to `site/assets/demo.mp4` by `render.mjs`).
- Terminal installer: `curl -fsSL https://quitx.kiron.dev/install | bash` (`site/install`) downloads the latest release from GitHub, verifies the SHA-256 digest, bundle identifier, version and code signature, swaps the app into `/Applications` with rollback, and opens it. The website moves to quitx.kiron.dev (`site/CNAME`).
- Website, README screenshots and demo video cover every feature: quit, confirm, force quit, background apps, exclusions, menu bar stats, CPU and memory warnings, quit on sleep, Classic and Liquid Glass, sounds, last-window quit and updates. Screenshots render from `video/shots.html` with `node video/render-shots.mjs`; the video renders from `video/demo.html` with its sound design from `video/sfx.py`.
- Optional stable self-signed release certificate (`Scripts/create-signing-cert.sh`, `MACOS_SIGNING_*` secrets) with a signature check step in the release workflow.
- Playful tooltips and icons added to Shortcuts, Exclude, General, and About tabs in Settings.
- What's New window redesign: welcome-style compact latest release view with expandable version history sidebar, glass styling, and unified section card icons.

### Changed

- Removed the Cloudflare Worker, the pinned Ed25519 public key and `Scripts/generate-update-key.sh`. Updates are verified with the GitHub asset SHA-256 digest, bundle identifier, exact version, strict nested code signature, and the running app's designated requirement when it is not ad-hoc signed.
- The installer helper installs to `/Applications` when QuitX runs from a disk image or translocated folder, asks for an administrator password only when the app folder isn't writable, and reopens the old copy if the swap fails.
- `updates.json` is now optional and only published (when `UPDATE_ED25519_PRIVATE_KEY` is set) so QuitX 1.1.8 and earlier can still update through the old Worker.
- Centralized GitHub repository and release URLs in `QuitXConstants`.
- Website hero pill updated to permanent Open Source badge.

### Fixed

- What's New window: fixed bottom transparent gap by removing titlebar height inflation in `ChangelogWindowController`.
- What's New window: fixed version selection desync when collapsing from detailed view to compact view.
- Terminal installer: fixed `mount_dir: unbound variable` error and added check to avoid re-downloading if the installed version is already equal to or newer than release.

## 1.1.8

### Fixed

- Quit When Last Window Closes for apps that only hide their window on close (Discord, Slack and other Electron apps): QuitX now records the user's close intent natively, a click on a window's close button (Accessibility hit test limited to the title-bar corner) or ⌘W / ⌘⌥W, and treats the window it targeted as closed even if the app keeps it alive off screen. Windows that reappear count as open again; windows never shown on screen are ignored. Space switches, full screen, minimize and hide still never trigger a quit.

- Accessibility after updates: releases up to 1.1.5 were signed with a CDHash-based designated requirement, so macOS dropped the Accessibility grant on every update. Builds now fail if the designated requirement is not identifier-based, losing trust only pauses Quit When Last Window Closes instead of switching it off, and Automation settings offer Repair Accessibility (resets the stale entry with `tccutil` and asks again) when access was lost after an update.
- Permission management: new `AccessibilityPermission` service is the single owner of Accessibility state. It never prompts on its own, reacts to the system `com.apple.accessibility.api` change notification with short re-checks, records the version that last held the grant, and drives Allow, Repair (`tccutil reset`) and Open Settings.
- "Data Access Blocked" notifications: QuitX no longer reads any other app's files. Chromium profile discovery (open-file scanning and `Local State` parsing) is removed; instance labels come from launch arguments only and the Windows menu lists windows directly.

## 1.1.7

### Added

- Version changelog window: added `ChangelogWindowController`, `ChangelogView`, and `ChangelogData` presenting a What's New window with a version history sidebar, real-time search, quick review summaries, and categorized markdown release notes. Automatically displays upon first launch after an update and remains manually accessible from About, Settings, and Menu Bar.
- Multi-space window close observer: added `AXWindowCloseObserver` in `LastWindowQuitService` using native `AXObserver` notifications (`kAXWindowCreatedNotification` and `kAXUIElementDestroyedNotification`) to differentiate between user-initiated window closes and multi-Space/full-screen transitions.
- All-spaces window counter: added cached `allSpacesWindowCount` querying WindowServer `[.optionAll, .excludeDesktopElements]` across all virtual desktops.
- Settings stats tooltip: added playful dream team description and emoji to the menu bar stats configuration popover.

### Changed

- Menu bar item label: shortened "What's New in QuitX..." to "What's New" across application menus and status items.
- In-app changelog architecture: separated developer git release notes from in-app human-language Swift definitions in `ChangelogData.swift`.

### Fixed

- Multi-space false quits: switching Spaces or moving an app to full-screen mode no longer triggers premature last-window termination when windows remain open on other Spaces.
- Update launch presentation: What's New displays once upon restarting into a new version and remains dismissed on subsequent launches until the next release.
- What's New on upgrade from 1.1.6 or earlier: builds without a recorded last-seen version now show the window once instead of silently skipping it; downgrades never show it.
- Release note rendering: items render as inline Markdown via `AttributedString` instead of `LocalizedStringKey`, avoiding localization lookups on note text.
- Activation policy updates no longer crash when `NSApp` is unavailable and skip redundant policy changes.

## 1.1.6

### Added

- Multi-instance application management: `AppInstanceService` detects and groups multiple running instances of the same app (`open -n`). Popover displays instance badges, collapsible instance rows with individual PID and memory stats, and individual or batch termination controls.
- Multi-instance restart: `RestartService` captures per-instance launch arguments (e.g. `--user-data-dir`) and relaunches each instance with its original arguments when restarting a multi-instance app.
- GUI integration test suite: grouped real WindowServer fixture tests and multi-instance lifecycle tests under a serialized `GUIIntegrationTests` suite (`LastWindowQuitIntegrationTests`, `MultiInstanceIntegrationTests`, `AppInstanceTests`, `RobustnessTests`).
- Space change detection: registered `NSWorkspace.activeSpaceDidChangeNotification` in `LastWindowQuitService` to track window state across Spaces and prevent false quits during Space switching.
- Quit when the last window closes: added an opt-in Automation setting ("Quit app when its last window closes") that force-quits regular apps after their last window closes via the red close button (x) or ⌘W, so they do not keep running in the background. Minimized windows, hidden apps, and windows on other Spaces are preserved. Excludes Finder, background daemons, music apps, and user exclusions.

### Changed

- Helper process management: `QuitService` discovers nested helper processes via `AppListService.runningProcessPaths()` and `ProcessTree.isDescendant`; graceful quits wait for main processes to exit before cleaning up helpers, while force quits terminate all targets concurrently.
- App-group window tracking: `LastWindowQuitService` tracks apps by bundle path groups (`appKey(for:)`) instead of single PIDs, aggregating window counts across all member processes so multi-process apps (Electron, Telegram, Discord, Docker) only quit once all windows across all helpers close.
- Performance & battery efficiency: offloaded menu bar stats sampling to background tasks to keep the main runloop responsive, and dynamically throttled `CpuUsageSampler` to 10-second idle intervals when stats popovers are closed.
- Last-window quit optimization: cached WindowServer visible window queries (`OSAllocatedUnfairLock`, 0.5s max age) and web runtime detection paths (Electron, Chromium, Slack, Discord, Telegram, Docker), eliminating duplicate window list scans.
- Quit timer precision: replaced fixed 60-second polling timer with dynamic one-shot timer targeting the earliest due deadline, eliminating execution delay drift.
- Accessibility messaging timeout: enforced a 0.5-second timeout on accessibility queries in `LastWindowQuitService` to prevent UI thread hangs on unresponsive apps.
- Settings tab views now live in purpose-named files with shared controls separated, replacing clone-style type names.
- Removed unused duplicate and legacy PNG resources from the app bundle.

### Removed

- Top processes section: removed the CPU and memory "Top Processes" list and background `TopProcessSampler` task from the stats detail popover, cutting unnecessary subprocess and kernel task walks.

### Fixed

- Quit when the last window closes: force-quits instead of sending a graceful request that background apps could ignore. It now detects AppKit-retained closed windows while preserving minimized, hidden, and off-Space windows.
- Settings: quit-on-last-window option is strictly gated behind Accessibility permissions; revoking permission automatically disables the feature and resets configuration.
- Quit timer execution: pending quit timers are retried if an existing quit operation is in-flight instead of silently dropping scheduled quits.
- Web runtime app termination: properly handles helper process and window tracking for Electron and multi-process web apps during last-window quit.
- Settings reset now asks for confirmation before restoring preferences, shortcuts, and launch-at-login defaults.
- Reopening Settings, Welcome, Help, Exclude, or Update windows from the Dock restores a minimized window instead of leaving it hidden.
- Help: Finder & Trash opens the Advanced tab, shortcut copy says "Quit all apps", menu-bar stats help includes GPU, and "Report an Issue" opens the GitHub issue tracker.
- Stats detail panel: closing clears pending toast state.
- Settings: quit-on-last-window requests Accessibility only from Automation settings, never during app launch. Granted access shows a checkmark; Remove Access disables the option and opens the native revocation pane.
- Settings: Accessibility status now refreshes live while Automation settings remain open. The last-window toggle stays clickable and opens the grant flow when access is missing.
- Build: local app bundles now use a stable designated requirement instead of a changing CDHash identity, preserving macOS privacy grants across rebuilds.
- Automation: last-window close directly force-quits eligible apps. Minimized, hidden, and off-Space windows remain open and never trigger a quit.
- Testing: added a real WindowServer integration test that opens a fixture window, performs its close-button action, and verifies automatic force termination.
- Config: debounced saves can no longer overwrite a reset or a newer immediate save, and the memory-pressure threshold shown in Settings now matches the enforced value.
- Updates: "Later" keeps the verified staged update, and failed installs no longer leak staged files.

## 1.1.5

### Added

- GPU statistics: added a GPU menu bar stat and a dedicated GPU panel reporting device, renderer and tiler utilization, GPU memory in use, allocated memory, core count and device name, sourced from IOKit `IOAccelerator` telemetry.
- Granular menu bar stats: added independent CPU, memory, GPU and battery toggles under a single master "Show stats in menu bar" switch, so any combination of stats can be shown and the master reflects whether anything is enabled.

### Changed

- Menu bar stat ordering: CPU and GPU now sit together, followed by memory and battery.
- CPU sampling: replaced the per-refresh `/bin/ps` subprocess with native `proc_taskinfo` deltas sampled once per second, cutting per-sample cost from roughly 90 ms to under 2 ms; Mach CPU counters are converted using a verified 24 ticks-per-microsecond factor with a runtime self-calibration fallback.
- Process list sampling: top CPU and memory processes now read resident size and names natively, and fall back to `ps` only for processes the kernel refuses to expose to the current user.
- App list performance: moved the window server query and PID recovery path off the main actor, and bounded the resident size cache to a fixed entry count.
- Settings window placement: the window is only repositioned when it would otherwise be off-screen, preserving the user's manual placement between openings.
- Stats panel sizing: panel height is now clamped to the display that actually hosts the menu bar item instead of the screen containing the key window.

### Fixed

- Corrupt settings recovery: an unreadable configuration is moved to a backup key instead of being left in place to fail on every launch, and malformed per-app quit rules or quit timers now drop only the offending entries instead of discarding the whole set.
- Memory pressure rescue: the apps offered for quitting are now the ones actually exceeding the memory threshold, instead of an unrelated list of windowed apps.
- Quit on sleep: terminations are dispatched synchronously before the system suspends and are verified before the machine sleeps, with a retry on wake if any app survived.
- Quit on sleep target list: the running app list is now re-scanned synchronously before the sleep quit, so apps are no longer missed when the popover was never opened and the cached snapshot was empty or stale.
- Quit on sleep and Finder: when "Include Finder Windows in list" is enabled, Finder is now part of the sleep quit targets and its windows are closed, matching the manual quit action.
- Trash on sleep: when "Include Empty Trash in list" is enabled, the Trash is now emptied as part of the sleep quit, which is the user's explicit consent for permanent deletion.
- Trash emptying: Finder's "warn before emptying" preference is restored even when the empty operation fails, and AppleScript execution is serialised so concurrent quit batches cannot race.
- Selection handling: live refresh no longer collapses the selection to the current search filter, and the "Quit All" action and its confirmation now match the full selection rather than only the visible rows.
- Icon loading: `NSWorkspace` lookups moved back onto the main actor, removing the risk of AppKit crashes and the exclude-app picker stalling on its loading placeholder.
- Rescue consent panel: the panel now dismisses when the app loses focus without being cancelled by the activation change that presented it.
- Shortcut handling: removed the duplicate local key monitor so a configured shortcut fires once instead of twice.
- Updater destination: updates replace the bundle that is actually running instead of silently installing a second copy in the user's Applications folder.
- Memory pressure threshold: the stored threshold is no longer rewritten to a fixed fraction of system memory on every launch, which previously made the feature effectively unreachable.
- Window counts and quit timers: window enumeration and per-app rule decoding no longer run on the main actor or discard unrelated configuration.

## 1.1.4

### Added

- Battery loading state: added an inline progress indicator and status message in the battery detail popover while async hardware metrics are being gathered.

### Changed

- Background battery sampling: offloaded battery detail snapshots in stats popovers to a detached utility task scoped exclusively to battery mode, with generation and cancellation tracking to prevent UI stalls.
- Popover display preparation: standardized layout flushing, display synchronization, and shadow invalidation via `prepareForDisplay()` across menu bar popovers, stats panels, rescue dialogs, and settings tooltips to eliminate visual compositing flicker.
- Menu bar stats polling lifecycle: backs off polling interval to 5 seconds and tears down the status item when menu bar stats are disabled, and removed redundant status updates from the live stats loop.

### Fixed

- Process identity verification: enforced exact bundle ID matching to prevent prefix overlap collisions with child or helper processes, falling back to sanitized name matching only when bundle ID is absent.
- Helper process containment validation: verified executable paths reside strictly within the parent app bundle's `Contents` directory using resolved, standardized file URLs.
- Auto-quit PID recovery: resolved running process IDs from executable paths when LaunchServices reports invalid or non-positive PIDs, ensuring unparented or recovered apps are tracked and idled out reliably.

## 1.1.3

### Changed

- App list service performance: indexed PID-to-path resolution to replace O(apps × processes) scans with O(1) lookups, and reused 4 KiB buffers during `proc_pidpath` queries to eliminate memory allocation churn.
- Battery sampler efficiency: added an 8-second watchdog timer to `system_profiler` child processes to prevent thread hangs, cached system health queries with background refreshes, and precompiled capacity regex matching.
- Status bar polling optimization: unified power-source sampling so battery throttle checks and menu bar status updates share a single query per tick.

## 1.1.2

### Added

- Independent menu bar stat popovers: modularized menu bar stats so clicking CPU, Memory, or Battery directly opens a dedicated popover window anchored precisely beneath that individual stat segment, removing the previous tabbed container.

### Changed

- Consistent terminology: replaced all remaining "RAM" labels and headers with "Memory" across stats views.
- Dynamic charging limit status: adjusted battery charging limit description to show "Charging to X%" while battery percentage is below limit, and "Charged to X%" once limit is reached or exceeded.
- Popover layout styling: standardized uniform 10pt content padding across stats panels to eliminate top offset and card overflow issues.

### Fixed

- Menu bar popover switching stability: resolved premature dismissal when switching between stats segments by safely tearing down observers before window reuse and avoiding focus-loss race conditions.
- General settings radio button hit testing: added full rectangular content shape to appearance option radio buttons for reliable click detection.

## 1.1.1

### Added

- Battery monitoring: optional menu bar charge status plus detailed power, capacity, health, and charging metrics.

### Changed

- Automatic update checks now run when due after launch and repeat every 24 hours while QuitX remains open, with the last attempt persisted to avoid redundant checks after relaunch.
- Smart Rescue consent now supports selecting individual targets and scrolling through long target lists.
- Refined system app protection rules: permit quitting safe, user-facing Apple utilities and document tools (Preview, System Settings, Activity Monitor, Console, Disk Utility, Archive Utility) while keeping core system UI (Dock, WindowManager, SystemUIServer, loginwindow) strictly guarded.
- Stats detail metric indicators: updated detail row status color indicators from circular dots to 10x10 rounded squares (`cornerRadius: 2.5`) to match the optical weight of process app icons.
- Centralized constants and bundle identities: consolidated primary bundle ID, supported bundle identifiers, system bundle IDs, and UserDefaults keys into `QuitXConstants`.

### Fixed

- Smart Rescue no longer refreshes its candidate list while the consent panel is visible, preserving the user's selections and keeping every target accessible.
- Stats detail actions resolve Activity Monitor by bundle identifier and open Battery Settings without force-unwrapping its URL.
- PID recovery for workspace apps: resolved process IDs via executable path matching against `proc_pidpath` when macOS LaunchServices returns an invalid PID (`-1`), ensuring apps like Preview are discovered and listed reliably.
- Termination tracking for recovered PIDs: updated `QuitService` to monitor process exit via raw PID verification when `NSRunningApplication.processIdentifier` is non-positive.
- Settings tooltip arrow and border synchronization: replaced native `NSPopover` with custom `ArrowPopoverWindow` and `arrowPopoverChrome` in `SettingsView`, unifying tooltip styling with menu bar popovers and removing the extra inner border below the arrow.

## 1.1.0

### Added

- macOS 26 Liquid Glass appearance: full native Liquid Glass UI styling and themes for macOS 26 Tahoe across the main popover, Settings window, Stats detail panel, Welcome window, and Help window, with live animated switching between Classic solid mode and Liquid Glass.
- Dedicated Automation settings tab: cleanly separated automation controls into their own dedicated tab featuring power saving, sleep and screen lock scheduling, CPU hog / memory pressure tripwires, and inactivity timeouts.
- Scheduled sleep and screen lock quit automation: restricted unattended quitting to configurable scheduled hours (default 12 AM to 6 AM) with start and end time pickers and toggle between 12-hour AM/PM and 24-hour time formats.
- Stats detail panel in menu bar: clicking the menu bar usage item opens a native-blur liquid glass panel displaying real-time CPU % and memory usage (used out of total unified memory) with custom status item arrow and auto-dismissal on click-outside, toggle, or Esc.
- Menu Bar Style & Memory format pickers: configure menu bar CPU & memory readouts with Icon (SF Symbols) vs Text (`CPU` / `MEM`) prefixes, alongside Gigabytes (GB) vs Percentage (%) memory units in Settings > General.
- Smart Rescue (USP): when a CPU or memory limit trips, QuitX safely rescues system resources by terminating inactive windowed apps only — never your frontmost app, Finder, Trash, excluded, music, or Never-ruled apps. Rescued apps land in Recently Quit for one-click reopening.
- Rescue consent panel & critical system protection: added interactive rescue consent gating and strict protections for vital macOS system processes and helper agents during resource cleanup.
- Multi-consumer CPU monitor isolation: isolated CPU tick counters in `SystemUsage.cpuPercent(consumer:)` for menu bar, popover, and detail panel to prevent sample stealing and 0% readout artifacts.
- Sticky search bar in Help: modern pinned search header in the Help sidebar with instant query matching, clear button, and empty state.
- Welcome guide appearance setup: choose between Classic and Liquid Glass appearance directly from the first-launch Welcome guide with increased, spacious layout.
- Humorous settings tooltips: comprehensive witty descriptions, tooltips, and easter eggs across all settings rows and schedule pickers.

### Changed

- Capped Recently Quit history: "Reopen Recently Quit" now tracks and presents the 5 most recently quit apps (reduced from 20) for a tighter, focused menu.
- Direct inline stepper controls: replaced static value boxes with interactive inline steppers for CPU %, memory GB thresholds, and sleep/lock time range.
- Settings sub-options visual alignment: synchronized Menu Bar style/memory formats and Sleep & Lock schedule rows into uniform, aligned sub-option layouts matching Health and Automation sections.
- Synchronized status bar refresh: menu bar stats monitoring aligned with live app timing (1s normal, 5s battery saver, 10s power saver).
- Default app selection label simplified: renamed "Deselect apps by default" to "Select apps by default" across Welcome guide and Settings > Advanced with direct positive boolean binding.
- Expanded Help documentation: updated guides for recently quit limits (up to 5), menu bar stats formatting (Icon vs Text, GB vs %), interactive detail panel, sleep & screen lock scheduling, and theme settings.

### Fixed

- Hardened process lifecycle & PID liveness: eliminated stale `NSRunningApplication` state across single-instance cleanup, auto-quit tracking, and restart verification to prevent invalid signals or false restart failures.
- Auto-quit Recently Quit tracking: routed unattended automatic quits through `QuitService` to guarantee reliable termination and populate the Recently Quit history as documented.
- Isolated update download sessions: bound async download delegates and staging tasks strictly to the active session identity, dropping stale callbacks on cancellation.
- Top process sampling concurrency throttle: enforced single in-flight `TopProcessSampler` task in Stats detail panel to prevent overlapping `ps` runs during rapid ticks.
- Installed application scan serialization: serialized cache-miss scans in `InstalledAppCatalog` so concurrent callers reuse the populated result without redundant disk sweeps.
- Relaxed VM stat memory drift tolerance: increased page cache drift allowance in stats test assertions to ensure stability on high-load CI runners.
- Removed private CPU-frequency APIs and their stats UI for future Mac App Store compatibility.
- Hardened update delivery: removed the ineffective embedded gatekeeper key and require signed update verification as the trust boundary.
- Window presentation flicker on launch: suppressed welcome window animation during automated test execution and background launch (`open -g`).
- Settings window frame positioning: stabilized window chrome updates to avoid frame shifting and layout jumps during appearance theme switches.
- Headless test execution in CI: added native build system fallback (`--build-system native`) to workflow test steps to prevent XCBuild property list initialization failures in CI runner environments.

## 1.0.9

### Added

- Per-app auto-quit rules: open the three-dot menu on any app row, choose Auto-quit, then pick 15/30 minutes, 1/2/4 hours, or Never. A per-app rule overrides the global inactivity interval; Use Default returns the app to the global setting. Works even when the global timer is off. Documented in Help > Auto Quit.
- Quit Other Apps row action: quits everything except that app, honoring the quit-all confirmation preference.
- Settings split into short General and Advanced tabs; Support tab merged into About with matching Contact button.
- Quit timers: row menu Quit In quits an app gracefully after 15, 30, or 60 minutes. Timers persist across restarts; expired ones are dropped on launch. Cancel from the same menu with remaining time shown.
- Unresponsive badge: a red triangle marks apps that ignored a previous graceful quit request, pointing at Force Quit.
- CPU hog warnings: a flame badge marks apps holding 80%+ CPU for 5+ minutes, plus one notification per offender that opens QuitX on click. Toggle in Settings > General.
- Memory pressure cleaning: optional graceful quit of regular apps over 1 GB when macOS reports memory pressure. Excluded, music, and Never-ruled apps stay safe. Toggle in Settings > General.
- Battery saver: on battery, auto-quit timeouts halve and live stats slow to every 10 seconds. Toggle in Settings > General.
- Recently quit menu: gear menu Reopen submenu relaunches recently quit apps (up to 20, deduplicated). Clearable.
- Unattended quitting on Mac sleep and screen lock: optional graceful quit of safe apps only, never forced, never confirmed. Toggles in Settings > General.
- Optional menu-bar CPU readout: total CPU percent beside the QuitX icon, refreshed every second even with the popover closed (5 seconds under battery saver). Toggle in Settings > General.

### Fixed

- Live stats no longer skip ticks when a refresh overlaps: generation counter replaces the boolean guard so the latest update always wins.
- CPU sample cache matches the 1-second menu-bar refresh, so the readout never shows stale percent; single-flight flag still prevents duplicate `ps` spawns.
- Batch quit records recently-quit apps with one `UserDefaults` write instead of one per app.
- Settings saves with `refreshAppList` debounce 0.3s, coalescing rapid toggles into one app-list refresh.
- App rows no longer observe `ConfigStore`: sort and quit mode passed as plain values, so config changes no longer re-render every row.
- Menu button image cache bounded to 64 entries via `NSCache` instead of an unbounded dictionary.
- Quit timers route through `quitSilently`: sound, recently-quit record, and resistance tracking now apply.
- Sleep, screen-lock, and memory-pressure quits reuse the app list when refreshed within 2s instead of forcing a full scan.
- Battery-saver throttle counter resets when power state changes, preventing drift in the 5-tick skip pattern.
- Update gatekeeper caches `updates.json` for 60s, removing a GitHub API fetch on every `/latest` call.
- Unresponsive badge tracks the exact process id: relaunching an app clears a stale flag instead of inheriting it, and entries for dead processes are pruned on every refresh.

### Changed

- Menu bar CPU readout interval cut from 5 seconds to 1 second; battery saver restores 5 seconds while on battery power.

## 1.0.8

### Security

- Signed update pipeline with Ed25519: every release DMG is signed in CI (`Scripts/sign-update.sh`) and the app verifies the signature against a pinned public key before install. Missing or invalid signatures refuse the update.
- SHA-256 digest of the downloaded DMG is verified before mounting. Digest mismatch refuses the update.
- Extracted update bundle must pass anchored code-signature validation (`SecStaticCodeCheckValidity` with Team ID requirement), plus bundle ID and version checks.
- Update checker refuses releases with missing digest or signature metadata at check time, before any download starts.
- Rotated the gatekeeper access key. The app ships the new key; the worker accepts the old key during a grace period (`APP_SECRET_KEY_PREVIOUS`), then it can be revoked.
- Gatekeeper worker now rate-limits per IP (`/latest` 10/min, `/download` 5/min) and prefers signed `updates.json` metadata over raw GitHub digest fields.
- Tests now prove unsigned fake QuitX bundles are rejected (`.invalidSignature`); the old accept-unsigned expectation is removed.

### Fixed

- Normal Quit never escalates to `SIGKILL`. Only explicit Force Quit force-terminates after timeout.
- Cancelling a quit returns before any forced-termination logic; cancellation can no longer make quitting more destructive.
- Auto Quit only terminates gracefully and never force-kills; refused apps are rescheduled instead of killed.
- "Quit All" global shortcut quits all listed apps, not just the current selection, and honors the `confirmQuitAll` preference by opening confirmation in the popover.
- 2- and 3-app batches now honor `confirmQuitAll`; single-app quit uses `confirmIndividualAction`.
- Restart and Reveal in Finder resolve the running PID first, falling back to LaunchServices only if needed, so the correct copy of an app relaunches.
- Single-instance detection is bundle-identifier authoritative; an unrelated executable named `QuitX` can no longer be treated as another instance.
- Helper-process detection is scoped to helpers inside the selected app bundle (`Contents/`), not just bundle ID prefix matches.
- Update install is atomic: copy-first to `.QuitX.new`, swap with `.QuitX.old` backup, automatic rollback on failure. The running app is never deleted before the replacement succeeds.
- Relaunch script is static (paths passed as arguments); no Swift path interpolation, no shell-injection risk.
- Update temp directories (`QuitXUpdate-*`, `QuitXStaged-*`) and relaunch scripts are cleaned up on failure, cancellation, and window close; URLSession is invalidated when a download finishes.
- Cancel-during-verification can no longer leave orphan staged copies or flip state back to ready.
- Update verification (digest, signature, bundle validation) runs off the main thread; the UI no longer freezes while a downloaded DMG is checked.
- `NSAppleScript` (Finder/Trash actions) now runs on the main thread, where it is supported.
- User-initiated update checks open the update window even when a background check is already in flight.
- Option-key detection no longer republishes on every unrelated flags event (Caps Lock, Fn, etc.).
- Bundled app icon loading is async: cache-hit lookup only in view bodies, `LaunchServices` resolution on a background queue.
- Exclude list rows resolve app URL, name, and icon once per row instead of on every render.
- Exclude app picker reuses the cached normalized exclusion set instead of rebuilding it per body evaluation.
- `addExcludedApps` applies a whole batch in one assignment: single `@Published` fire, single set rebuild.
- Help copy no longer claims QuitX retries failed quits with force quit; it documents the real graceful behavior.
- `CONTRIBUTING.md` clone path fixed (`cd quitx`).

### Changed

- `SettingsView` (1000+ lines) split into `Settings/SettingsTabs/` per-tab views.
- Release workflow now ships both `.dmg` and `.zip` (via `ditto --sequesterRsrc`) plus signed `updates.json`; release upload fails if any asset is missing.
- Manual releases no longer pre-push a tag: the release action creates the tag from the built commit, so a failed build leaves no orphan tag.
- `Reset all` now resets everything via `SettingsResetService`: config, shortcuts, and launch-at-login.
- Version truth is `Info.plist` (`CFBundleShortVersionString`); `bump-version.sh` no longer rewrites Swift source.
- Build scripts use `set -euo pipefail` (`--build-system native` kept for this environment).
- `Package.swift` applies CLT-only test search paths conditionally by detection.
- Shortcut conflicts are rejected in Settings with an error, and failed hotkey registrations surface the real `OSStatus`.
- Installed-app picker cache uses a 60s TTL so newly installed apps appear without restarting QuitX.
- App list uses `LazyVStack`; app refreshes and the outside-click monitor only run while the popover is visible; popover resize is skipped when the frame is unchanged; CPU sampling is single-flight.
- Docs: new `worker/README.md` (routes, auth, rate limits, metadata, rotation, deploy), new "Secure Updates" section in `app/README.md`, refreshed local `.dev.vars`, audit O1 note corrected to match the rotated key design.

## 1.0.7

### Added

- Added event barrier overlay in `QuitConfirmationOverlay` to disable all underlying item clicks, hover effects, and row interactions while confirmation prompts are presented.
- Responsive popover height expansion for confirmation modals: automatically scales popover to at least 220pt when confirmation prompts are active to prevent dialog cutoff.
- Added `cardBackground` theme token to `QuitXTheme`, synchronizing light mode settings toolbar, tab headers, excluded app picker, and help navigation backgrounds with dark mode contrast standards.
- Helper and background process discovery in `QuitService`: automatically resolves all related background tasks sharing an application's bundle identifier prefix to ensure clean termination without orphaned processes.

### Changed

- Enforced fixed 220pt minimum height in `MainPopoverView` and pinned header and footer positions, allocating all intermediate vertical space to the scrollable app list without layout compression.
- Standardized confirmation prompt logic across all batch actions (`Quit All`, `Quit Selected`) to consistently adhere to the user's `confirmQuitAll` preference.
- Replaced lock contention in `AppListService` memory metric lookups with `OSAllocatedUnfairLock` and added a 1.5s per-PID cache to minimize kernel task queries.
- Throttled `/bin/ps` subprocess execution via `cpuCache` with `OSAllocatedUnfairLock` to at most once per second.
- Cached selection flags (`isAllSelected`, `isPartiallySelected`, `selectedVisibleCount`) in `AppListViewModel` `@Published` properties, removing O(n) calculations from the hot SwiftUI render path.
- Cached `appIdSet` in `AppListViewModel` to eliminate repeated `Set(apps.map(\.id))` allocations during live process stats updates.
- Maintained a normalized exclusion set in `ConfigStore` for O(1) membership validation and lookups.
- Precomputed `searchableContent` in `QuitXHelpTopic` at initialization to eliminate repetitive string joins on search keystrokes.
- Flattened help topic category sections into a unified "SEARCH RESULTS" list when an active search query is entered in `HelpView`.
- Statically cached `ByteCountFormatter` instances in `UpdateDownloadService` to eliminate high-frequency formatter allocations during downloads.
- Consolidated DMG temporary file handling in `UpdateDownloadService` into a single atomic move directly to the target staging directory.
- Cached the options `NSMenu` in `PopoverUIState` to avoid rebuilding menus on repeated gear button interactions.
- Preloaded `SoundService` audio instances (`singleSound`, `allSound`) with explicit stop/play sequencing to prevent audio cut-off on rapid actions.

### Fixed

- Fixed batch-quit failures on multi-process applications (e.g., MongoDB Compass) by terminating all related helper processes and adding automatic `forceTerminate` fallback when graceful quit exceeds the timeout deadline.
- Added a 1.5-second watchdog termination timer to `/bin/ps` executions in `AppListService` to prevent indefinite thread blockage.
- Fixed potential data loss in `ConfigStore.save()` during rapid application exit by capturing configuration snapshots by value and flushing work items in `deinit`.
- Fixed cancellation handling in `QuitService.quitOne` wait loop to immediately abort when parent task is cancelled.
- Fixed `NSWorkspace` observer memory leak in `AutoQuitService` by deregistering the observer inside `deinit`.
- Hardened `SingleInstanceService` lifecycle with `@MainActor` isolation and explicit `stopMonitoring()`, eliminating off-main deallocation issues.
- Optimized `AppInfo.id` generation for grouped background apps from O(n log n) sorting down to O(1).
- Debounced Carbon hotkey re-registration in `ShortcutManager` by 50ms to prevent registration thrashing during rapid settings toggles.
- Fixed hardcoded vertical `+4` pixel offset in `StatusItemController` context menu positioning.
- Fixed temporary directory and mount point leaks during failed DMG extractions in `UpdateDownloadService` by reordering `defer` cleanup.
- Fixed `VersionComparator` prefix and suffix handling to accurately parse version strings during version preference checks.
- Fixed race condition in `RestartService.restart` by polling process termination state with a 2-second deadline instead of a static 500ms sleep.
- Removed embedded API secret key from source code; moved key to `Support/Info.plist` with environment variable fallback support.

## 1.0.6

### Added

- In-popover `QuitConfirmationOverlay` modal replacing macOS native `NSAlert` dialogs, fixing unresponsive sheets on borderless menu bar panels.
- User configuration setting "Confirm single app quit & restart" in Settings > General, allowing toggleable confirmation prompts for individual app actions.
- Permanent static "Force Quit" action in each app row's three-dot options menu alongside standard "Quit", regardless of Option modifier key state.

### Changed

- Replaced global `NSEvent` key monitoring with Carbon `RegisterEventHotKey` APIs for background shortcuts, enabling reliable global shortcut activation without requiring Accessibility permissions.
- Improved hotkey event decoder to correctly handle ASCII control character offsets and prevent modifier-key dropping during shortcut recording.
- Replaced legacy `Makefile` with unified native shell scripts (`Scripts/build.sh`, `Scripts/ship.sh`) and direct Swift Package Manager commands in `package.json` and CI workflows.
- Optimized app row layout spacing in main popover: widened visible application title container to 108pt within the fixed 270pt popover window, preventing truncation of common application names like "Google Chrome" and "Activity Monitor".
- Adjusted resource usage display frame width to 46pt to prevent high memory readings (e.g. `15.4 GB`) from clipping.
- Synchronized `Force Quit Selected` button text color with `Quit All Selected` and wired it to the confirmation modal dialog.
- Unified dual 50-case keycode translation maps in `ShortcutManager` into a single bidirectional dictionary.
- Moved AppleScript execution in `QuitService` to a detached background task to prevent blocking the main thread during Finder or Trash operations.
- Debounced `ConfigStore.save()` disk writes by 150ms using `DispatchWorkItem` to prevent write bursts during rapid settings toggles.
- Decoupled `AppListViewModel.updateLiveStats` into lightweight `fetchLiveStats`, refreshing CPU and memory metrics in-place every 2 seconds without full process re-enumeration or window list queries.
- Bounded `AppIconCache` image memory with `countLimit = 150`.
- Added TTL-based caching for per-PID memory and CPU metrics in `AppListService` to avoid redundant system calls and subprocess executions.
- Cached rendered menu bar status item icons in `StatusItemController` to eliminate repeated filesystem reads.
- Hoisted popover styling constants and reused `PopoverContainerShape` instances in `MainPopoverView` to minimize per-render overhead.
- Cached excluded application set against modification in `AutoQuitService`.
- Hardened update API key handling in `QuitXConstants` to support dynamic bundle and environment injection with obfuscated fallback components.

### Fixed

- Fixed unclickable confirmation alerts when quitting 4 or more applications from the popover.
- Fixed keyboard navigation shortcuts (`Esc` to dismiss confirmation, `Return` to confirm action) inside the popover window.
- Fixed `SettingsTab.general.contentHeight` unit test expectation mismatch following the addition of the individual confirmation toggle.
- Fixed potential pipe read deadlock in `AppListService.fetchCpuUsages()` by waiting for process exit before reading stdout.
- Fixed unhandled regex crash risk in `SystemAppProtection` by using graceful optional regex compilation.
- Enforced `@MainActor` thread-safety on `AppIconCache` AppKit operations.
- Fixed timer lifecycle leak in `AutoQuitService` by adding explicit `stopTracking()` and deinit invalidation.
- Fixed `QuitXConfig.SortBy` decoder fallback to align with default `.name` alphabetical sort instead of resetting to CPU sort.
- Fixed unreleased `DistributedNotificationCenter` observer tokens on application termination in `AppDelegate`.
- Fixed SwiftUI list identity collision risk for grouped background apps and apps without bundle IDs in `AppInfo`.
- Clarified `restartApp` failure toast messaging with actionable force-quit guidance.
- Fixed CoreGraphics off-main-thread warnings on macOS 14+ by capturing window list snapshots on `@MainActor`.

## 1.0.5

### Added

- Reusable `SystemAppProtection` architecture utility consolidating system daemon protection rules, invisible Unicode scalar cleaning, and parenthetical helper grouping logic across all core services and settings views.
- Dedicated update check window (`AppUpdateWindowController`) with an immediate indeterminate loading indicator and real-time status presentation for update discovery.
- Added "Check for Updates..." to both the popover options menu and status bar right-click context menu.
- Support for detecting APFS Cryptex applications (`/System/Cryptexes/App/System/Applications`) and translocated applications (e.g., Maccy running from `/private/var/folders/...`) in the exclude app picker.

### Changed

- Replaced fragile hardcoded protected bundle identifier arrays with architecture-driven system protection (protects `/System/Library/CoreServices/`, `/System/Library/PrivateFrameworks/`, `/usr/`, `/Library/Apple/`, and system accessory agents while leaving user-facing Apple apps like Safari, Music, Notes, and Pages selectable and quit-able).
- "Deselect apps by default" configuration setting now defaults to `false` (`defaultSelectAll = true`).
- Optimized `ExcludeAppPickerView` scanning and selection state computation (`selectionState(for:)`) to O(N) single-pass without redundant intermediate array allocations.
- Optimized `AppListService.fetchCpuUsages()` to use direct string slice scanning, eliminating per-process substring array allocations.
- Replaced regex compilation in `cleanAppName` with allocation-free Unicode scalar filtering for invisible bidi and zero-width formatting characters (`\u{200B}-\u{200D}`, `\u{200E}`, `\u{200F}`, `\u{FEFF}`).
- Replaced multi-pass directory walking in `InstalledApplicationScanner` with deduplicated root scanning and unified `processAppBundle` + `insertOrUpdate` pipeline, cutting ~75 lines of duplicated logic.
- Exclude app picker search query now strictly respects the `showBackgroundApps` toggle.
- Unified `AppIconCache` key resolution between synchronous and asynchronous loading paths with Sendable `String` keys to prevent cache misses and eliminate concurrency warnings.
- Pre-resolved application bundle URLs before termination in `RestartService` for reliable relaunching of background and helper applications.
- "Reveal in Finder" in popover app rows now falls back to PID-based bundle URLs when LaunchServices URLs are unavailable.

### Fixed

- Fixed critical bug where Safari was missing from the Exclude App Picker when not running, caused by the `UF_HIDDEN` flag on the `/Applications/Safari.app` APFS Cryptex firmlink interacting with `.skipsHiddenFiles` in `DirectoryEnumerator`.
- Fixed window centering across all auxiliary windows (`HelpWindowController`, `SettingsWindowController`, `AppUpdateWindowController`, `ExcludeAppPickerWindowController`) to ensure consistent horizontal centering and top-biased vertical positioning.
- Fixed non-Sendable `NSString` capture warnings across AppKit icon loaders.
- Removed outdated "View/Hide background apps" option from the status bar menu.

## 1.0.4


### Fixed

- `WelcomeWindowController.close()` and `HelpWindowController.close()` did not call `WindowActivationCoordinator.update()`, leaving the app stuck in `.regular` activation policy after programmatic window dismissal.
- `AppListViewModel.updateLiveStats()` incremented `scanGeneration`, silently discarding results from any concurrent `refresh()` call due to a false-positive generation mismatch.
- `SoundService` created `NSSound` instances with no strong reference, allowing ARC to deallocate them before playback completed, causing intermittent silent audio.
- `AppUpdateWindowController` had a dead `closeWindow()` method that was an unreachable duplicate of `close()`.

### Changed

- `ShortcutManager.restartMonitoring()` now skips installing global and local key-event monitors when all three shortcuts are disabled, avoiding unnecessary system-wide keystroke interception.
- `AppDelegate.showSettingsWindow(_:)` and `showPreferencesWindow(_:)` no longer wrap synchronous `@MainActor` calls in redundant `Task { @MainActor in }` closures.


## 1.0.3

### Added

- Native in-app update downloader and installer pipeline (`UpdateDownloadService`) supporting direct background downloading, DMG mounting, bundle verification, and atomic swap.
- Dedicated update window (`AppUpdateWindowController` and `AppUpdateView`) displaying download progress, transfer speed, staged verification, and one-click restart.
- Reusable `QuitXMenuButton` supporting unified accent glow on hover and click matching the quit action style.
- Version bump automation script (`Scripts/bump-version.sh`) and `make bump` / `npm run bump` commands for interactive semver and build updates across all project manifests.
- Comprehensive test suite for update download flows, checksum checks, DMG verification, and selection state retention (`AppUpdateTests`, `ViewModelTests`).

### Changed

- App row context menu trigger (3-dot icon) and popover footer menu trigger now share unified hover and active accent highlight effects.
- General tab help icon (`?`) updated with hover active state and native system blur background for its tooltip toast.
- Update checker now references `QuitXConstants.appVersion` as the central source of truth for current client version.
- Replaced custom DMG extraction script paths with atomic relaunch script handling process exit polling, bundle replacement, quarantine removal, and application relaunch.

### Fixed

- Preserved user manual checkbox selections across popover dismiss and reopen events, resolving unexpected deselection behavior.
- Resolved conflict between the "Deselect apps after quit" setting and active UI selection lock states during background application scans.
- Prevented keyboard focus trapping when cycling popover window visibility.

## 1.0.2

### Added

- Single-instance enforcement (`SingleInstanceService`) via local IPC socket to prevent duplicate QuitX processes.
- Custom anchored popover window (`MenuPopupWindow`) featuring a native macOS replica 32×12pt arrow with cubic Bézier shoulder curves.
- Native `VisualEffectBlur` material styling for system menus and popover views.

### Changed

- Prevented default autofocus on popover search bar on open to avoid trapping keystrokes.
- Restored "Quit All" button 6pt corner radius and border overlay design matching v1.0.1 aesthetic.
- Menubar right-click "About" action now directs straight to the About tab in Settings.
- Repositioned General Settings help tooltip below button with native system blur styling.

### Removed

- Stash and Restore session feature end-to-end to keep application lean and focused solely on process termination.

## 1.0.1

### Added

- In-progress loading spinner for individual app quit and restart actions.
- Batch quitting progress indicator on "Quit All" / "Quit Selected" button.
- Dynamic status toasts with status icons for successful quits, failed terminations, and restart errors.
- Legacy configuration migration with automatic fallback defaults for new settings.

### Changed

- Selection counter now accurately reflects visible items when background apps are hidden.
- Search queries now trim leading and trailing whitespace automatically.
- Stash service only purges saved session when all restorable applications launch successfully.
- Process termination verifies application identity matches target before signaling.
- Minimum supported macOS version updated to 14.0+.

### Fixed

- Prevented concurrent quit and restart requests while an operation is already pending.
- Excluded music applications properly from background auto-quit routines.

## 1.0.0

### Added

- Initial release of QuitX for macOS (native Swift, AppKit & SwiftUI).
- Menubar status item with fast popover UI.
- 1-Click Quit All and Option-key dynamic Force Quit All.
- Real-time CPU and resident memory usage monitoring per running app.
- Protected & excluded apps list management.
- Automatic inactive app quit timer (15m, 30m, 1h, 2h).
- Instant search filter and A-Z / Memory / CPU sorting options.
- Session stash and restore for quick reboot / context switching.
- Native system sound effects and toast notifications.
- Launch at login support and automatic update checks.
