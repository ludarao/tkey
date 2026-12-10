import AppKit

@main
final class InstallerApp: NSObject, NSApplicationDelegate {
    private let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 460, height: 265),
        styleMask: [.titled, .closable, .miniaturizable],
        backing: .buffered, defer: false
    )
    private let status = NSTextField(wrappingLabelWithString:
        "Cài bộ gõ cho tài khoản Mac này. Bạn có thể bật Tkey ngay sau khi cài.")
    private let primary = NSButton(title: "Cài Tkey", target: nil, action: nil)
    private let updateButton = NSButton(title: "Kiểm tra cập nhật…", target: nil, action: nil)
    private let settings = NSButton(title: "Cài đặt Bàn phím", target: nil, action: nil)
    private let progress = NSProgressIndicator()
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

        let title = NSTextField(labelWithString: "Cài đặt Tkey IMK")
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
        progress.style = .spinning
        progress.controlSize = .small
        progress.isDisplayedWhenStopped = false

        let actions = NSStackView(views: [progress, settings, updateButton, primary])
        actions.spacing = 10
        actions.alignment = .centerY

        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let content = NSView()
        window.contentView = content
        let layout = vertical([header, status, actions], spacing: 18)
        layout.alignment = .leading
        layout.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(layout)
        NSLayoutConstraint.activate([
            layout.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            layout.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            layout.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            status.widthAnchor.constraint(equalTo: layout.widthAnchor),
            layout.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -20)
        ])

        let menu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Thoát Tkey Installer", action: #selector(NSApplication.terminate(_:)),
                        keyEquivalent: "q")
        appItem.submenu = appMenu
        menu.addItem(appItem)
        NSApp.mainMenu = menu
        window.title = "Tkey Installer"
        refreshInstalledActions()
        window.center()
        window.makeKeyAndOrderFront(nil)
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        if installedVersion != nil {
            checkForUpdate()
        }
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
        updateButton.isEnabled = !value && !checking
        window.standardWindowButton(.closeButton)?.isEnabled = !value
        if value { progress.startAnimation(nil) } else { progress.stopAnimation(nil) }
    }

    private func refreshInstalledActions() {
        primary.action = #selector(advance)
        updateButton.title = "Kiểm tra cập nhật…"
        availableUpdate = nil
        guard let version = installedVersion else {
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
        if hasNewerBundledVersion {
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
        guard !checking, !busy, let currentVersion = installedVersion else { return }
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
                if let update, let version = update["version"] {
                    self.availableUpdate = update
                    self.updateButton.title = "Cập nhật lên \(version)"
                    self.status.stringValue = "Có bản Tkey \(version). Bấm Cập nhật để tải, xác thực và cài ngay."
                } else if let message {
                    self.status.stringValue = message
                } else if !self.hasNewerBundledVersion {
                    self.status.stringValue = "Tkey \(currentVersion) đã là phiên bản mới nhất."
                }
            }
        }
    }

    private func rememberRunningTkey() {
        let installedPath = destination.resolvingSymlinksInPath().path
        previousProcesses = NSRunningApplication.runningApplications(withBundleIdentifier: TkeyInstaller.bundleID)
            .filter { $0.bundleURL?.resolvingSymlinksInPath().path == installedPath }
    }

    private func install() {
        let payload = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/\(TkeyInstaller.appName)")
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
        _ = TkeyInstaller.register(destination)
        refreshInstalledActions()
        if TkeyInstaller.isSelected {
            enable(destination)
        } else {
            let version = installedVersion ?? bundledVersion
            status.stringValue = "Đã cài Tkey \(version). Bấm Bật Tkey để chọn làm nguồn nhập."
        }
    }

    private func enable(_ destination: URL) {
        setBusy(true)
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
        guard TkeyInstaller.select(destination) else {
            enableFailed("Đã cài Tkey. Mở Cài đặt Bàn phím rồi thêm và chọn Tkey IMK trong Nguồn nhập.")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(350)) {
            if TkeyInstaller.isSelected {
                self.setBusy(false)
                self.status.stringValue = "Tkey IMK đang được chọn. Bạn có thể bắt đầu gõ tiếng Việt."
                self.primary.title = "Xong"
                self.primary.action = #selector(self.close)
            } else {
                self.enableFailed("Đã cài Tkey. Chọn Tkey IMK từ menu nguồn nhập hoặc trong Cài đặt Bàn phím.")
            }
        }
    }

    private func enableFailed(_ message: String) {
        status.stringValue = message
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
