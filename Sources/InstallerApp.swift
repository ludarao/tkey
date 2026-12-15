import AppKit
import ServiceManagement

@main
final class InstallerApp: NSObject, NSApplicationDelegate {
    private let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 510, height: 340),
        styleMask: [.titled, .closable, .miniaturizable],
        backing: .buffered, defer: false
    )
    private let status = NSTextField(wrappingLabelWithString:
        "Cài Tkey vào Ứng dụng và bật bộ gõ cho tài khoản Mac này.")
    private let primary = NSButton(title: "Cài Tkey", target: nil, action: nil)
    private let updateButton = NSButton(title: "Kiểm tra cập nhật…", target: nil, action: nil)
    private let settings = NSButton(title: "Cài đặt Bàn phím", target: nil, action: nil)
    private let progress = NSProgressIndicator()
    private let loginCheckbox = NSButton(checkboxWithTitle: "Bật Tkey khi đăng nhập vào Mac",
                                         target: nil, action: nil)
    private let loginSettings = NSButton(title: "Mở Mục đăng nhập…", target: nil, action: nil)
    private let loginMessage = NSTextField(wrappingLabelWithString: "")
    private let updateMessage = NSTextField(wrappingLabelWithString: "")
    private var activationAttempts = 0
    private let managesTkey = Bundle.main.bundleIdentifier == TkeyInstaller.managerID
    private var installedManagerURL: URL?
    private var bundledManagerURL: URL {
        let bundle = Bundle.main.bundleURL
        return managesTkey ? bundle : bundle.appendingPathComponent("Contents/Helpers/\(TkeyInstaller.managerName)")
    }
    private let destination = TkeyInstaller.destination
    private let bundledVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    private var availableUpdate: [String: String]?
    private var previousProcesses: [NSRunningApplication] = []
    private var busy = false
    private var checking = false

    private var installedVersion: String? {
        TkeyInstaller.installedVersion(at: destination)
    }

    private var hasNewerBundledVersion: Bool {
        guard let version = installedVersion else { return true }
        return bundledVersion.compare(version, options: .numeric) == .orderedDescending
    }

    static func main() {
        let app = NSApplication.shared
        let delegate = InstallerApp()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let icon = NSImageView(image: NSApplication.shared.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 58).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 58).isActive = true

        let title = NSTextField(labelWithString: managesTkey ? "Tkey" : "Cài Tkey")
        title.font = .systemFont(ofSize: 24, weight: .semibold)
        let subtitle = NSTextField(labelWithString: "Trình cài \(bundledVersion)  ·  Telex và VNI Windows")
        subtitle.textColor = .secondaryLabelColor

        let header = NSStackView(views: [icon, vertical([title, subtitle], spacing: 4)])
        header.spacing = 14
        header.alignment = .centerY

        primary.target = self
        primary.action = #selector(advance)
        primary.keyEquivalent = "\r"
        updateButton.target = self
        updateButton.action = #selector(checkOrInstallUpdate)
        settings.target = self
        settings.action = #selector(openKeyboardSettings)
        settings.isHidden = true
        loginCheckbox.target = self
        loginCheckbox.action = #selector(changeLoginItem)
        loginSettings.target = self
        loginSettings.action = #selector(openLoginItems)
        loginMessage.textColor = .secondaryLabelColor
        updateMessage.textColor = .secondaryLabelColor
        updateMessage.isHidden = true
        progress.style = .spinning
        progress.controlSize = .small
        progress.isDisplayedWhenStopped = false

        let actions = NSStackView(views: [progress, settings, updateButton, primary])
        actions.spacing = 10
        actions.alignment = .centerY

        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let content = NSView()
        window.contentView = content
        let loginControls = vertical([loginCheckbox, loginMessage, loginSettings], spacing: 6)
        loginControls.isHidden = !managesTkey
        let layout = vertical([header, status, actions, updateMessage, loginControls], spacing: 16)
        layout.alignment = .leading
        layout.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(layout)
        NSLayoutConstraint.activate([
            layout.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            layout.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            layout.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            status.widthAnchor.constraint(equalTo: layout.widthAnchor),
            updateMessage.widthAnchor.constraint(equalTo: layout.widthAnchor),
            loginMessage.widthAnchor.constraint(lessThanOrEqualTo: layout.widthAnchor),
            layout.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -20)
        ])

        let menu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Đóng cửa sổ Tkey", action: #selector(NSApplication.terminate(_:)),
                        keyEquivalent: "q")
        appItem.submenu = appMenu
        menu.addItem(appItem)
        NSApp.mainMenu = menu
        window.title = managesTkey ? "Tkey" : "Tkey Installer"
        refreshInstalledActions()
        window.center()
        window.makeKeyAndOrderFront(nil)
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        if managesTkey {
            refreshLoginItem()
            advance()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if managesTkey { refreshLoginItem() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        window.makeKeyAndOrderFront(nil)
        if managesTkey && !busy { advance() }
        return true
    }

    private func vertical(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        return stack
    }

    private func setBusy(_ value: Bool) {
        busy = value
        primary.isEnabled = !value
        settings.isEnabled = !value
        if managesTkey { refreshLoginItem() }
        updateButton.isEnabled = !value && !checking
        window.standardWindowButton(.closeButton)?.isEnabled = !value
        if value { progress.startAnimation(nil) } else { progress.stopAnimation(nil) }
    }

    private func refreshInstalledActions() {
        primary.action = #selector(advance)
        updateButton.title = "Kiểm tra cập nhật…"
        updateMessage.isHidden = true
        availableUpdate = nil
        guard managesTkey, let version = installedVersion else {
            primary.title = "Cài Tkey"
            updateButton.isHidden = true
            settings.isHidden = true
            return
        }
        updateButton.isHidden = false
        settings.isHidden = false
        let bundledUpdate = hasNewerBundledVersion
        primary.title = bundledUpdate ? "Cài bản \(bundledVersion)" : "Bật Tkey"
        status.stringValue = bundledUpdate
            ? "Đang dùng Tkey \(version). Có thể cài bản \(bundledVersion) đi kèm trình cài."
            : "Tkey \(version) đã được cài cho tài khoản này."
    }

    @objc private func advance() {
        guard !busy else { return }
        if !managesTkey && installedManagerURL == nil {
            installManager()
        } else if hasNewerBundledVersion {
            install()
        } else {
            enable(destination)
        }
    }

    @objc private func checkOrInstallUpdate() {
        if let update = availableUpdate {
            installUpdate(update)
        } else {
            checkForUpdate()
        }
    }

    private func checkForUpdate() {
        guard managesTkey, !checking, !busy, let currentVersion = installedVersion else { return }
        let version = hasNewerBundledVersion ? bundledVersion : currentVersion
        checking = true
        updateButton.isEnabled = false
        updateButton.title = "Đang kiểm tra…"
        DispatchQueue.global(qos: .utility).async {
            var failure: NSString?
            let update = TkeyFindUpdate(version, &failure)
            let message = failure as String?
            DispatchQueue.main.async {
                self.checking = false
                self.updateButton.isEnabled = !self.busy
                self.updateButton.title = "Kiểm tra cập nhật…"
                guard !self.busy, self.installedVersion == currentVersion else { return }
                self.updateMessage.isHidden = false
                if let update, let version = update["version"] {
                    self.availableUpdate = update
                    self.updateButton.title = "Cập nhật lên \(version)"
                    self.updateMessage.stringValue = "Có bản Tkey \(version)."
                } else if let message {
                    self.updateMessage.stringValue = message
                } else if !self.hasNewerBundledVersion {
                    self.updateMessage.stringValue = "Tkey \(currentVersion) đã là phiên bản mới nhất."
                } else {
                    self.updateMessage.isHidden = true
                }
            }
        }
    }

    private func installManager() {
        guard !bundledVersion.isEmpty else {
            status.stringValue = "Không đọc được phiên bản trong trình cài."
            return
        }
        setBusy(true)
        status.stringValue = "Đang cài Tkey vào Ứng dụng…"
        let source = bundledManagerURL
        let version = bundledVersion
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try TkeyInstaller.installManager(from: source, version: version) }
            DispatchQueue.main.async {
                switch result {
                case .success(let installed):
                    self.installedManagerURL = installed
                    self.settings.isHidden = false
                    self.setBusy(false)
                    self.advance()
                case .failure(let error):
                    self.setBusy(false)
                    self.status.stringValue = "Chưa cài được Tkey. \(error.localizedDescription)"
                }
            }
        }
    }

    @objc private func revealInstalledManager() {
        if let installedManagerURL {
            NSWorkspace.shared.activateFileViewerSelecting([installedManagerURL])
        }
    }

    private func refreshLoginItem() {
        let state = SMAppService.mainApp.status
        let pending = state == .requiresApproval
        loginCheckbox.state = state == .enabled || pending ? .on : .off
        loginCheckbox.isEnabled = !busy
        loginSettings.isHidden = !pending
        loginMessage.isHidden = !pending
        loginMessage.stringValue = "Cho phép Tkey trong Mục đăng nhập của macOS để hoàn tất."
    }

    @objc private func changeLoginItem() {
        guard managesTkey else { return }
        let enable = loginCheckbox.state == .on
        let service = SMAppService.mainApp
        defer { refreshLoginItem() }
        do {
            if enable {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            if enable && service.status == .requiresApproval { return }
            let alert = NSAlert()
            alert.messageText = "Chưa đổi được tuỳ chọn bật khi đăng nhập"
            alert.informativeText = error.localizedDescription
            alert.beginSheetModal(for: window)
        }
    }

    @objc private func openLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private func rememberRunningTkey() {
        let installedPath = destination.resolvingSymlinksInPath().path
        previousProcesses = NSRunningApplication.runningApplications(withBundleIdentifier: TkeyInstaller.bundleID)
            .filter { $0.bundleURL?.resolvingSymlinksInPath().path == installedPath }
    }

    private func install() {
        let payload = bundledManagerURL.appendingPathComponent("Contents/Helpers/\(TkeyInstaller.appName)")
        guard !bundledVersion.isEmpty else {
            status.stringValue = "Không đọc được phiên bản trong trình cài."
            return
        }
        rememberRunningTkey()
        setBusy(true)
        status.stringValue = "Đang kiểm tra và cài Tkey…"
        let directory = TkeyInstaller.installDirectory
        let version = bundledVersion
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try TkeyInstaller.install(payload: payload, version: version, in: directory) }
            DispatchQueue.main.async {
                self.setBusy(false)
                switch result {
                case .success:
                    self.finishedInstall()
                case .failure(let error):
                    self.status.stringValue = "Chưa cài được Tkey. \(error.localizedDescription)"
                }
            }
        }
    }

    private func installUpdate(_ update: [String: String]) {
        guard !busy, installedVersion != nil else { return }
        rememberRunningTkey()
        setBusy(true)
        status.stringValue = "Đang tải và xác thực bản cập nhật Tkey…"
        let destination = self.destination
        DispatchQueue.global(qos: .userInitiated).async {
            let failure = TkeyInstallUpdate(update, destination, TkeyInstaller.bundleID)
            DispatchQueue.main.async {
                self.setBusy(false)
                if let failure {
                    self.availableUpdate = nil
                    self.updateButton.title = "Kiểm tra cập nhật…"
                    self.status.stringValue = failure
                } else {
                    self.finishedInstall()
                }
            }
        }
    }

    private func finishedInstall() {
        if managesTkey { refreshInstalledActions() }
        enable(destination)
    }

    private func enable(_ destination: URL) {
        setBusy(true)
        activationAttempts = 0
        status.stringValue = "Đang bật nguồn nhập Tkey…"
        for process in previousProcesses where !process.isTerminated {
            process.terminate()
        }
        waitForPreviousProcesses(destination, until: Date().addingTimeInterval(2))
    }

    private func waitForPreviousProcesses(_ destination: URL, until deadline: Date) {
        if previousProcesses.contains(where: { !$0.isTerminated }) {
            if Date() < deadline {
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100)) {
                    self.waitForPreviousProcesses(destination, until: deadline)
                }
            } else {
                enableFailed("Đã cài Tkey. Chọn ABC rồi chọn lại Tkey IMK trong menu nguồn nhập để nạp bản vừa cài.")
            }
            return
        }
        previousProcesses = []
        selectWhenReady(destination)
    }

    private func selectWhenReady(_ destination: URL) {
        activationAttempts += 1
        _ = TkeyInstaller.select(destination)
        // Selecting an already selected source may leave its server stopped after an update.
        if TkeyInstaller.isSelected && !inputMethodIsRunning(at: destination) {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            NSWorkspace.shared.openApplication(at: destination, configuration: configuration) { _, _ in
                DispatchQueue.main.async { self.confirmActivation(destination) }
            }
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(350)) {
                self.confirmActivation(destination)
            }
        }
    }

    private func inputMethodIsRunning(at destination: URL) -> Bool {
        let path = destination.resolvingSymlinksInPath().path
        return NSRunningApplication.runningApplications(withBundleIdentifier: TkeyInstaller.bundleID)
            .contains { !$0.isTerminated && $0.bundleURL?.resolvingSymlinksInPath().path == path }
    }

    private func confirmActivation(_ destination: URL) {
        if TkeyInstaller.isSelected && inputMethodIsRunning(at: destination) {
            setBusy(false)
            status.stringValue = "Tkey \(installedVersion ?? bundledVersion) đang bật."
            if installedManagerURL != nil {
                status.stringValue += " Mở Tkey.app trong Ứng dụng để chỉnh tuỳ chọn và cập nhật."
                primary.title = "Hiện Tkey trong Ứng dụng"
                primary.action = #selector(revealInstalledManager)
            } else {
                primary.title = "Xong"
                primary.action = #selector(close)
                checkForUpdate()
            }
        } else if activationAttempts < 5 {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(350)) {
                self.selectWhenReady(destination)
            }
        } else {
            enableFailed("Đã cài Tkey. Mở Cài đặt Bàn phím rồi thêm và chọn Tkey IMK trong Nguồn nhập.")
            checkForUpdate()
        }
    }

    private func enableFailed(_ message: String) {
        status.stringValue = message
        primary.title = "Bật Tkey"
        primary.action = #selector(advance)
        setBusy(false)
    }

    @objc private func openKeyboardSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!
        NSWorkspace.shared.open(url)
    }

    @objc private func close() {
        window.close()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !busy
    }
}
