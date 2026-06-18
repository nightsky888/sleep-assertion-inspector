import Cocoa

struct ProcessInfoRecord {
    let pid: Int
    let user: String
    let commandPath: String
    let arguments: String

    var displayName: String {
        if !commandPath.hasPrefix("/") && !arguments.isEmpty && arguments.count <= 80 {
            return arguments
        }
        let last = URL(fileURLWithPath: commandPath).lastPathComponent
        return last.isEmpty ? commandPath : last
    }
}

struct AssertionItem {
    let id = UUID()
    let ownerPID: Int
    let ownerName: String
    let assertionType: String
    let elapsed: String
    let assertionName: String
    var createdForPID: Int?
    var timeout: String?
    var resources: String?
    var ownerInfo: ProcessInfoRecord?
    var createdInfo: ProcessInfoRecord?

    var targetPID: Int {
        createdForPID ?? ownerPID
    }

    var targetInfo: ProcessInfoRecord? {
        createdInfo ?? ownerInfo
    }

    var targetName: String {
        targetInfo?.displayName ?? (createdForPID == nil ? ownerName : "PID \(targetPID)")
    }

    var impact: String {
        switch assertionType {
        case "NoDisplaySleepAssertion", "PreventUserIdleDisplaySleep", "InternalPreventDisplaySleep":
            return "阻止熄屏"
        case "PreventSystemSleep", "PreventUserIdleSystemSleep":
            return "阻止睡眠"
        case "ExternalMedia":
            return "外部媒体"
        case "NetworkClientActive":
            return "网络活动"
        case "UserIsActive":
            return "用户活动"
        default:
            return "其他"
        }
    }

    var detailText: String {
        var parts: [String] = []
        if let createdForPID {
            parts.append("来源 PID \(createdForPID)")
        }
        if let resources, !resources.isEmpty {
            parts.append(resources)
        }
        if let timeout, !timeout.isEmpty {
            parts.append(timeout)
        }
        return parts.joined(separator: " | ")
    }

    var commandText: String {
        if let targetInfo {
            return targetInfo.arguments.isEmpty ? targetInfo.commandPath : targetInfo.arguments
        }
        if let ownerInfo {
            return ownerInfo.arguments.isEmpty ? ownerInfo.commandPath : ownerInfo.arguments
        }
        return ""
    }
}

final class CommandRunner {
    @discardableResult
    static func run(_ launchPath: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        process.waitUntilExit()

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        if process.terminationStatus != 0 {
            throw NSError(
                domain: "CommandRunner",
                code: Int(process.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: output.trimmingCharacters(in: .whitespacesAndNewlines)]
            )
        }
        return output
    }

    static func runWithAdministratorPrivileges(_ shellCommand: String) throws {
        let escaped = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        _ = try run("/usr/bin/osascript", [
            "-e",
            "do shell script \"\(escaped)\" with administrator privileges"
        ])
    }
}

final class AssertionLoader {
    static func load() throws -> [AssertionItem] {
        let output = try CommandRunner.run("/usr/bin/pmset", ["-g", "assertions"])
        var items = parseAssertions(output)
        enrich(&items)
        return items
    }

    private static func parseAssertions(_ output: String) -> [AssertionItem] {
        let assertionPattern = #"^\s*pid\s+(\d+)\(([^)]+)\):\s+\[[^\]]+\]\s+(\S+)\s+(\S+)\s+named:\s+"(.*)"\s*$"#
        let assertionRegex = try? NSRegularExpression(pattern: assertionPattern)
        let createdRegex = try? NSRegularExpression(pattern: #"Created for PID:\s*(\d+)"#)

        var items: [AssertionItem] = []
        var currentIndex: Int?
        var inOwnerList = false

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .newlines)

            if line.contains("Listed by owning process:") {
                inOwnerList = true
                continue
            }
            if line.contains("Kernel Assertions:") {
                inOwnerList = false
                currentIndex = nil
                continue
            }
            guard inOwnerList else { continue }

            if let match = assertionRegex?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               match.numberOfRanges >= 6,
               let pidRange = Range(match.range(at: 1), in: line),
               let nameRange = Range(match.range(at: 2), in: line),
               let elapsedRange = Range(match.range(at: 3), in: line),
               let typeRange = Range(match.range(at: 4), in: line),
               let assertionNameRange = Range(match.range(at: 5), in: line),
               let pid = Int(line[pidRange]) {
                let item = AssertionItem(
                    ownerPID: pid,
                    ownerName: String(line[nameRange]),
                    assertionType: String(line[typeRange]),
                    elapsed: String(line[elapsedRange]),
                    assertionName: String(line[assertionNameRange])
                )
                items.append(item)
                currentIndex = items.count - 1
                continue
            }

            guard let index = currentIndex else { continue }
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if let match = createdRegex?.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
               let range = Range(match.range(at: 1), in: trimmed),
               let pid = Int(trimmed[range]) {
                items[index].createdForPID = pid
            } else if trimmed.hasPrefix("Timeout") {
                items[index].timeout = trimmed
            } else if trimmed.hasPrefix("Resources:") {
                items[index].resources = trimmed
            }
        }

        return items
    }

    private static func enrich(_ items: inout [AssertionItem]) {
        var cache: [Int: ProcessInfoRecord?] = [:]
        for index in items.indices {
            items[index].ownerInfo = processInfo(pid: items[index].ownerPID, cache: &cache)
            if let createdPID = items[index].createdForPID {
                items[index].createdInfo = processInfo(pid: createdPID, cache: &cache)
            }
        }
    }

    private static func processInfo(pid: Int, cache: inout [Int: ProcessInfoRecord?]) -> ProcessInfoRecord? {
        if let cached = cache[pid] {
            return cached
        }

        let user = singlePSValue(pid: pid, field: "user=")
        let command = singlePSValue(pid: pid, field: "comm=")
        let args = singlePSValue(pid: pid, field: "args=")

        guard !command.isEmpty || !args.isEmpty else {
            cache[pid] = nil
            return nil
        }

        let record = ProcessInfoRecord(pid: pid, user: user, commandPath: command, arguments: args)
        cache[pid] = record
        return record
    }

    private static func singlePSValue(pid: Int, field: String) -> String {
        guard let output = try? CommandRunner.run("/bin/ps", ["-p", "\(pid)", "-o", field]) else {
            return ""
        }
        return output.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private var window: NSWindow!
    private let tableView = NSTableView()
    private let scrollView = NSScrollView()
    private let statusLabel = NSTextField(labelWithString: "准备就绪")
    private let refreshButton = NSButton(title: "刷新检查", target: nil, action: nil)
    private let selectKillableButton = NSButton(title: "选择可结束项", target: nil, action: nil)
    private let terminateButton = NSButton(title: "结束所选进程", target: nil, action: nil)
    private let forceButton = NSButton(title: "强制结束所选", target: nil, action: nil)
    private var items: [AssertionItem] = []

    private let protectedProcessNames: Set<String> = [
        "WindowServer", "powerd", "kernel_task", "launchd", "loginwindow",
        "useractivityd", "sharingd", "coreaudiod", "bluetoothd", "configd"
    ]

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        buildUI()
        refresh(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.terminate(nil)
    }

    private func buildUI() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "熄屏与睡眠阻止检查器"
        window.delegate = self
        window.center()

        let contentView = NSView()
        contentView.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = contentView

        let titleLabel = NSTextField(labelWithString: "熄屏与睡眠阻止检查器")
        titleLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        titleLabel.setContentHuggingPriority(.required, for: .vertical)

        let subtitleLabel = NSTextField(labelWithString: "选择列表中的用户进程，然后结束它们。系统核心进程会被保护。")
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.font = .systemFont(ofSize: 13)

        refreshButton.target = self
        refreshButton.action = #selector(refresh(_:))
        refreshButton.keyEquivalent = "r"
        refreshButton.keyEquivalentModifierMask = [.command]
        selectKillableButton.target = self
        selectKillableButton.action = #selector(selectKillable(_:))
        terminateButton.target = self
        terminateButton.action = #selector(terminateSelected(_:))
        forceButton.target = self
        forceButton.action = #selector(forceTerminateSelected(_:))

        let buttonStack = NSStackView(views: [refreshButton, selectKillableButton, terminateButton, forceButton])
        buttonStack.orientation = .horizontal
        buttonStack.spacing = 8
        buttonStack.alignment = .centerY

        let headerStack = NSStackView(views: [titleLabel, subtitleLabel])
        headerStack.orientation = .vertical
        headerStack.spacing = 4
        headerStack.alignment = .leading

        let topStack = NSStackView(views: [headerStack, NSView(), buttonStack])
        topStack.orientation = .horizontal
        topStack.spacing = 16
        topStack.alignment = .centerY
        topStack.translatesAutoresizingMaskIntoConstraints = false

        tableView.delegate = self
        tableView.dataSource = self
        tableView.allowsMultipleSelection = true
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.rowHeight = 32
        tableView.headerView = NSTableHeaderView()

        addColumn(id: "impact", title: "影响", width: 95)
        addColumn(id: "process", title: "进程", width: 170)
        addColumn(id: "pid", title: "PID", width: 72)
        addColumn(id: "user", title: "用户", width: 92)
        addColumn(id: "type", title: "断言类型", width: 180)
        addColumn(id: "name", title: "断言名称", width: 270)
        addColumn(id: "elapsed", title: "持续时间", width: 86)
        addColumn(id: "command", title: "命令/路径", width: 520)

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.textColor = .secondaryLabelColor
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(topStack)
        contentView.addSubview(scrollView)
        contentView.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            topStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 18),
            topStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            topStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),

            scrollView.topAnchor.constraint(equalTo: topStack.bottomAnchor, constant: 14),
            scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            scrollView.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -10),

            statusLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            statusLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            statusLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -14)
        ])

        window.makeKeyAndOrderFront(nil)
    }

    private func addColumn(id: String, title: String, width: CGFloat) {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
        column.title = title
        column.width = width
        column.minWidth = min(width, 70)
        tableView.addTableColumn(column)
    }

    @objc private func refresh(_ sender: Any?) {
        statusLabel.stringValue = "正在重新检查..."
        tableView.deselectAll(nil)
        do {
            items = try AssertionLoader.load()
            tableView.reloadData()
            statusLabel.stringValue = items.isEmpty
                ? "没有发现正在阻止熄屏或睡眠的进程。"
                : "发现 \(items.count) 条电源断言。选中进程后可结束；第三方系统服务会按需请求管理员授权。"
        } catch {
            statusLabel.stringValue = "读取失败：\(error.localizedDescription)"
            items = []
            tableView.reloadData()
        }
    }

    @objc private func terminateSelected(_ sender: Any?) {
        terminateSelected(signal: "TERM")
    }

    @objc private func forceTerminateSelected(_ sender: Any?) {
        terminateSelected(signal: "KILL")
    }

    @objc private func selectKillable(_ sender: Any?) {
        let indexes = IndexSet(items.indices.filter { protectionReason(for: items[$0]) == nil })
        tableView.selectRowIndexes(indexes, byExtendingSelection: false)
        statusLabel.stringValue = indexes.isEmpty ? "没有可结束的第三方进程。" : "已选择 \(indexes.count) 个可结束项。"
    }

    private func terminateSelected(signal: String) {
        let selectedRows = tableView.selectedRowIndexes
        guard !selectedRows.isEmpty else {
            showAlert(title: "还没有选择进程", message: "请先在列表里选中一行或多行。")
            return
        }

        let selectedItems = selectedRows.compactMap { row in
            items.indices.contains(row) ? items[row] : nil
        }

        let decisions = selectedItems.map { item -> (item: AssertionItem, blocked: String?) in
            (item, protectionReason(for: item))
        }
        let killable = decisions.filter { $0.blocked == nil }.map(\.item)
        let blocked = decisions.compactMap { pair -> String? in
            guard let reason = pair.blocked else { return nil }
            return "\(pair.item.targetName) (\(pair.item.targetPID)): \(reason)"
        }

        guard !killable.isEmpty else {
            showAlert(title: "没有可结束的用户进程", message: blocked.joined(separator: "\n"))
            return
        }

        let names = killable.map { "\($0.targetName) (\($0.targetPID))" }.joined(separator: "\n")
        let warning = blocked.isEmpty ? "" : "\n\n将跳过：\n" + blocked.joined(separator: "\n")
        let confirmed = confirm(
            title: signal == "KILL" ? "强制结束所选进程？" : "结束所选进程？",
            message: "将发送 SIG\(signal) 给：\n\(names)\(warning)"
        )
        guard confirmed else { return }

        var success: [String] = []
        var failed: [String] = []
        for item in killable {
            do {
                try terminate(item: item, signal: signal)
                success.append("\(item.targetName) (\(item.targetPID))")
            } catch {
                failed.append("\(item.targetName) (\(item.targetPID)): \(error.localizedDescription)")
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            self.refresh(nil)
            var message = success.isEmpty ? "没有成功结束进程。" : "已处理：\n" + success.joined(separator: "\n")
            if !failed.isEmpty {
                message += "\n\n失败：\n" + failed.joined(separator: "\n")
            }
            if !blocked.isEmpty {
                message += "\n\n已跳过：\n" + blocked.joined(separator: "\n")
            }
            self.showAlert(title: "操作完成", message: message)
        }
    }

    private func protectionReason(for item: AssertionItem) -> String? {
        let targetName = item.targetName

        if protectedProcessNames.contains(targetName) {
            return "系统核心进程，已保护"
        }
        if item.targetPID <= 1 {
            return "系统进程，已保护"
        }
        return nil
    }

    private func terminate(item: AssertionItem, signal: String) throws {
        let targetUser = item.targetInfo?.user ?? ""
        let currentUser = NSUserName()
        if targetUser.isEmpty || targetUser == currentUser {
            try CommandRunner.run("/bin/kill", ["-\(signal)", "\(item.targetPID)"])
            return
        }

        try CommandRunner.runWithAdministratorPrivileges("/bin/kill -\(signal) \(item.targetPID)")
    }

    private func confirm(title: String, message: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "继续")
        alert.addButton(withTitle: "取消")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        items.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard items.indices.contains(row), let identifier = tableColumn?.identifier else {
            return nil
        }

        let item = items[row]
        let text: String
        switch identifier.rawValue {
        case "impact":
            text = item.impact
        case "process":
            text = item.targetName
        case "pid":
            text = "\(item.targetPID)"
        case "user":
            text = item.targetInfo?.user ?? ""
        case "type":
            text = item.assertionType
        case "name":
            text = item.assertionName
        case "elapsed":
            text = item.elapsed
        case "command":
            text = item.commandText.isEmpty ? item.detailText : item.commandText
        default:
            text = ""
        }

        let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView ?? NSTableCellView()
        cell.identifier = identifier

        let textField: NSTextField
        if let existing = cell.textField {
            textField = existing
        } else {
            textField = NSTextField(labelWithString: "")
            textField.lineBreakMode = .byTruncatingMiddle
            textField.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(textField)
            cell.textField = textField
            NSLayoutConstraint.activate([
                textField.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
                textField.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
                textField.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
        }

        textField.stringValue = text
        textField.toolTip = identifier.rawValue == "command" ? text : item.detailText
        textField.textColor = color(for: item)
        return cell
    }

    private func color(for item: AssertionItem) -> NSColor {
        if protectionReason(for: item) != nil {
            return .secondaryLabelColor
        }
        switch item.impact {
        case "阻止熄屏":
            return .systemRed
        case "阻止睡眠":
            return .systemOrange
        default:
            return .labelColor
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
