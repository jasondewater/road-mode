import AppKit
import Foundation

private struct CommandResult {
    let code: Int32
    let output: String
}

private func run(_ executable: String, _ arguments: [String]) -> CommandResult {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.standardOutput = pipe
    process.standardError = pipe
    do {
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return CommandResult(
            code: process.terminationStatus,
            output: String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        )
    } catch {
        return CommandResult(code: 1, output: error.localizedDescription)
    }
}

private func shellQuote(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

private func adminCommand(_ command: String) -> CommandResult {
    let literal = command.replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "\"", with: "\\\"")
        .replacingOccurrences(of: "\n", with: "\\n")
    return run("/usr/bin/osascript", ["-e", "do shell script \"\(literal)\" with administrator privileges"])
}

private enum RoadSleepReceipt {
    static func verifiedDetail(from log: String, stopTime: Date) -> String? {
        let timestamp = DateFormatter()
        timestamp.locale = Locale(identifier: "en_US_POSIX")
        timestamp.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        let timeLabel = DateFormatter()
        timeLabel.dateStyle = .none
        timeLabel.timeStyle = .short
        let pattern = try! NSRegularExpression(
            pattern: #"^([0-9-]+ [0-9:]+ [+-][0-9]{4})\s+Sleep\s+Entering Sleep state due to 'Software Sleep pid=[0-9]+':.*Using Batt \(Charge:([0-9]{1,3})%\)"#
        )

        let matchingSleeps = log.split(separator: "\n").compactMap { entry -> (Date, Int)? in
            guard entry.contains("Software Sleep pid="), entry.contains("Using Batt") else { return nil }
            let line = String(entry)
            guard let match = pattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let timestampRange = Range(match.range(at: 1), in: line),
                  let batteryRange = Range(match.range(at: 2), in: line),
                  let sleepTime = timestamp.date(from: String(line[timestampRange])),
                  (-1...15).contains(sleepTime.timeIntervalSince(stopTime)),
                  let battery = Int(line[batteryRange]) else { return nil }
            return (sleepTime, battery)
        }

        guard matchingSleeps.count == 1, let (sleepTime, battery) = matchingSleeps.first,
              (0...10).contains(battery) else { return nil }
        return "Went to sleep at \(battery)% battery at \(timeLabel.string(from: sleepTime))."
    }
}

private struct RoadState {
    let sleepDisabled: Bool?
    let guardStatus: String
    let detail: String
    let modifiedAt: Date?
    let guardPID: Int?
    let ownerPID: Int?

    var guardRunning: Bool { guardPID != nil }
    var ownedOverride: Bool { ownerPID != nil }
    var guardOwnsOverride: Bool { guardRunning && guardPID == ownerPID }
    var starting: Bool { guardStatus == "STARTING" && guardRunning }

    var batteryStopTime: Date? {
        guard sleepDisabled == false, guardStatus == "OFF",
              detail.hasPrefix("Battery level unavailable.") || detail.hasPrefix("Battery reached ") else {
            return nil
        }
        return modifiedAt
    }

    static func read() -> Self {
        let settings = run("/usr/bin/pmset", ["-g"])
        let override = settings.output.split(separator: "\n")
            .map { $0.split(whereSeparator: \.isWhitespace) }
            .first { $0.first == "SleepDisabled" }
        let disabled = settings.code == 0 ? override?.last == "1" : nil

        let path = URL(fileURLWithPath: "/private/var/run/\(roadServiceIdentifier).status")
        let ownerPath = URL(fileURLWithPath: "/private/var/run/\(roadServiceIdentifier).owner")
        let owner = (try? String(contentsOf: ownerPath, encoding: .utf8))
            .flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .flatMap { $0 > 0 ? $0 : nil }
        let service = run("/bin/launchctl", ["print", "system/\(roadServiceIdentifier)"])
        let jobProperties = service.output.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let running = service.code == 0 && jobProperties.first { $0.hasPrefix("state = ") } == "state = running"
        let pid = running ? jobProperties.first { $0.hasPrefix("pid = ") }.flatMap { Int($0.dropFirst(6)) } : nil
        let saved = (try? String(contentsOf: path, encoding: .utf8)) ?? ""
        let lines = saved.split(separator: "\n", omittingEmptySubsequences: false)
        return Self(
            sleepDisabled: disabled,
            guardStatus: lines.first.map(String.init) ?? "",
            detail: lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines),
            modifiedAt: (try? path.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
            guardPID: pid,
            ownerPID: owner
        )
    }
}

@main
private struct RoadMode {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let controller = RoadModeController()
        app.delegate = controller
        app.setActivationPolicy(.regular)
        app.run()
    }
}

@MainActor
private final class RoadModeController: NSObject, NSApplicationDelegate {
    private let indicator = NSTextField(labelWithString: "Checking sleep settings…")
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let note = NSTextField(wrappingLabelWithString: "Use your Mac on a hard, ventilated surface. Road Mode stops at 10% battery or on serious thermal pressure.")
    private let startButton = NSButton(title: "Start", target: nil, action: nil)
    private let stopButton = NSButton(title: "Stop", target: nil, action: nil)
    private let menuTitle = NSMenuItem(title: "Checking sleep settings…", action: nil, keyEquivalent: "")
    private let menuStart = NSMenuItem(title: "Start", action: nil, keyEquivalent: "")
    private let menuStop = NSMenuItem(title: "Stop", action: nil, keyEquivalent: "")
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var window: NSWindow?
    private var timer: Timer?
    private var state = RoadState(sleepDisabled: nil, guardStatus: "", detail: "", modifiedAt: nil, guardPID: nil, ownerPID: nil)
    private var checkedBatteryStopTime: Date?
    private var sleepReceiptDetail: String?
    private var checkingSleepReceipt = false
    private var pending: String?
    private var operationError: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureMenus()
        configureWindow()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        showWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return true
    }

    @objc private func quitMode() {
        if (state.sleepDisabled == true && state.ownedOverride) || pending != nil {
            window?.orderOut(nil)
            return
        }
        NSApp.terminate(nil)
    }

    private func configureMenus() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let quit = NSMenuItem(title: "Quit Road Mode", action: #selector(quitMode), keyEquivalent: "q")
        quit.target = self
        appMenu.addItem(quit)
        appItem.submenu = appMenu
        main.addItem(appItem)
        NSApp.mainMenu = main

        let menu = NSMenu()
        menu.autoenablesItems = false
        menuTitle.isEnabled = false
        menu.addItem(menuTitle)
        menu.addItem(.separator())
        let open = NSMenuItem(title: "Show Road Mode", action: #selector(showWindow), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        menuStart.target = self
        menuStart.action = #selector(startMode)
        menu.addItem(menuStart)
        menuStop.target = self
        menuStop.action = #selector(stopMode)
        menu.addItem(menuStop)
        statusItem.menu = menu
    }

    private func configureWindow() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 220),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Road Mode"
        window.isReleasedWhenClosed = false
        window.center()

        indicator.font = .systemFont(ofSize: 25, weight: .semibold)
        detail.font = .systemFont(ofSize: 14)
        detail.maximumNumberOfLines = 4
        note.font = .systemFont(ofSize: 12)
        note.textColor = .secondaryLabelColor
        note.maximumNumberOfLines = 3

        startButton.target = self
        startButton.action = #selector(startMode)
        startButton.bezelStyle = .rounded
        startButton.keyEquivalent = "\r"
        stopButton.target = self
        stopButton.action = #selector(stopMode)
        stopButton.bezelStyle = .rounded

        let buttons = NSStackView(views: [startButton, stopButton])
        buttons.orientation = .horizontal
        buttons.spacing = 10

        let content = NSStackView(views: [indicator, detail, note, buttons])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 12
        content.translatesAutoresizingMaskIntoConstraints = false
        guard let container = window.contentView else { return }
        container.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: container.topAnchor, constant: 25),
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
            detail.widthAnchor.constraint(equalTo: content.widthAnchor),
            note.widthAnchor.constraint(equalTo: content.widthAnchor)
        ])
        self.window = window
    }

    @objc private func showWindow() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func refresh() {
        state = RoadState.read()
        checkSleepReceipt()
        let text: String
        let explanation: String
        let accent: NSColor
        if let pending {
            text = pending
            explanation = "Approve the macOS administrator prompt if one appears."
            accent = .labelColor
        } else if state.sleepDisabled == true {
            if state.guardOwnsOverride {
                text = "Road Mode On"
                explanation = state.guardStatus == "ON" && !state.detail.isEmpty ?
                    state.detail : "The Mac can stay awake with the lid closed."
            } else if state.ownedOverride {
                text = "Sleep override needs attention"
                explanation = "The Road Mode guard is unavailable. Choose Restore Sleep to re-enable normal lid sleep."
            } else {
                text = "Sleep disabled outside Road Mode"
                explanation = "Restore normal sleep using the app or setting that disabled it before starting Road Mode."
            }
            accent = .systemOrange
        } else if state.sleepDisabled == false {
            if state.starting {
                text = "Starting…"
                explanation = state.detail
            } else {
                text = "Road Mode Off"
                if let stopTime = state.batteryStopTime, stopTime == checkedBatteryStopTime,
                   let sleepReceiptDetail {
                    explanation = sleepReceiptDetail
                } else if state.batteryStopTime != nil,
                          checkingSleepReceipt || checkedBatteryStopTime != state.batteryStopTime {
                    explanation = "Checking the last sleep event…"
                } else {
                    explanation = (state.guardStatus == "OFF" || state.guardStatus == "ERROR") && !state.detail.isEmpty ?
                        state.detail : "Normal lid sleep is enabled."
                }
            }
            accent = .labelColor
        } else {
            text = "Sleep status unavailable"
            explanation = "macOS did not return its current sleep setting."
            accent = .systemOrange
        }

        indicator.stringValue = text
        indicator.textColor = accent
        detail.stringValue = operationError ?? explanation

        let starting = pending == nil && state.sleepDisabled == false && !state.starting
        let stopping = pending == nil && ((state.sleepDisabled == true && state.ownedOverride) || state.starting)
        let stopTitle = state.sleepDisabled == true && state.ownedOverride && !state.guardOwnsOverride ? "Restore Sleep" : "Stop"
        stopButton.title = stopTitle
        menuStop.title = stopTitle
        startButton.isEnabled = starting
        stopButton.isEnabled = stopping
        menuStart.isEnabled = starting
        menuStop.isEnabled = stopping
        menuTitle.title = text
        statusItem.button?.title = pending != nil ? "Road …" : state.sleepDisabled == true ?
            (state.guardOwnsOverride ? "Road ON" : "Road !") : state.sleepDisabled == false ? "Road Off" : "Road ?"
        statusItem.button?.toolTip = text
    }

    private func checkSleepReceipt() {
        guard let stopTime = state.batteryStopTime,
              stopTime != checkedBatteryStopTime,
              Date().timeIntervalSince(stopTime) > 15 else { return }

        checkedBatteryStopTime = stopTime
        sleepReceiptDetail = nil
        checkingSleepReceipt = true
        DispatchQueue.global(qos: .utility).async {
            let log = run("/usr/bin/pmset", ["-g", "log"])
            let detail = log.code == 0 ? RoadSleepReceipt.verifiedDetail(from: log.output, stopTime: stopTime) : nil
            DispatchQueue.main.async { [weak self] in
                guard let self, self.checkedBatteryStopTime == stopTime else { return }
                self.sleepReceiptDetail = detail
                self.checkingSleepReceipt = false
                self.refresh()
            }
        }
    }

    @objc private func startMode() {
        let lockSetting = run("/usr/sbin/sysadminctl", ["-screenLock", "status"])
        guard lockSetting.code == 0, lockSetting.output.contains("screenLock delay is immediate") else {
            operationError = "Set Lock Screen to require authentication immediately after the display turns off, then try Start again."
            refresh()
            return
        }
        runAdmin("/bin/bash -c " + shellQuote(roadStartScript), progress: "Starting…")
    }

    @objc private func stopMode() {
        runAdmin("/bin/bash -c " + shellQuote(roadStopScript), progress: "Stopping…")
    }

    private func runAdmin(_ command: String, progress: String) {
        guard pending == nil else { return }
        pending = progress
        operationError = nil
        refresh()
        DispatchQueue.global(qos: .userInitiated).async {
            let result = adminCommand(command)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.pending = nil
                if result.code != 0 {
                    self.operationError = result.output.contains("(-128)") ?
                        "Administrator approval was canceled." : "macOS returned: " + result.output
                }
                self.refresh()
            }
        }
    }
}
