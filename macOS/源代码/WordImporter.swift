import AppKit

enum WordImportProblem: LocalizedError {
    case unavailable, permission, folder, failed, timeout

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return tr("打开 DOCX 和 DOC 需要本机安装 Microsoft Word。也可以先将文档导出为 PDF 再打开。","Install Microsoft Word to open DOCX and DOC files, or export the document to PDF first.")
        case .permission:
            return tr("请在「系统设置 → 隐私与安全性 → 自动化」中允许 Reborn Printer 控制 Microsoft Word，然后重新打开文档。","Allow Reborn Printer to control Word in System Settings → Privacy & Security → Automation.")
        case .folder:
            return tr("无法创建 Word 临时副本。请先启动 Microsoft Word 完成初始设置，并在系统提示时允许访问 Word 的数据。","Open Word to finish setup and allow access to its temporary folder.")
        case .failed:
            return tr("Word 未能转换文档。请确认 Word 能正常打开和导出该文件，检查密码或权限提示后再试。","Word could not convert this document. Check permissions and password prompts.")
        case .timeout:
            return tr("Word 转换超时。请检查 Word 中是否有待处理的提示，再重新打开文档。","Word timed out. Check for open prompts, then try again.")
        }
    }
}

enum WordImporter {
    static func convert(_ source: URL) async throws -> Data {
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.Word") != nil else {
            throw WordImportProblem.unavailable
        }
        guard let script = Bundle.main.url(forResource: "WordToPDF", withExtension: "applescript") else {
            throw WordImportProblem.failed
        }
        return try await Task.detached(priority: .userInitiated) {
            try render(source, script: script)
        }.value
    }

    // Use a separate process so Word's launch and Apple event replies never block the UI.
    static func render(_ source: URL, script: URL) throws -> Data {
        let files = FileManager.default
        let id = "Duplex-" + UUID().uuidString
        // Word's sandbox may prevent Save As from writing into the caller's temporary directory.
        let wordTemp = files.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/com.microsoft.Word/Data/tmp", isDirectory: true)
        let folder = wordTemp.appendingPathComponent(id, isDirectory: true)
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: false,
                                      attributes: [.posixPermissions: 0o700])
        } catch { throw WordImportProblem.folder }
        defer { try? files.removeItem(at: folder) }
        let copy = folder.appendingPathComponent(id).appendingPathExtension(source.pathExtension.lowercased())
        let output = folder.appendingPathComponent(id + ".pdf")
        let file = source.resolvingSymlinksInPath()
        guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw WordImportProblem.failed
        }
        try files.copyItem(at: file, to: copy)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: copy.path)

        let command = Process()
        command.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        command.arguments = [script.path, copy.path, copy.lastPathComponent, output.path]
        let errors = Pipe()
        command.standardError = errors
        command.standardOutput = FileHandle.nullDevice
        try command.run()
        let details = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        command.waitUntilExit()
        guard command.terminationStatus == 0, let data = try? Data(contentsOf: output), !data.isEmpty else {
            if details.contains("(-1743)") { throw WordImportProblem.permission }
            if details.contains("(-1712)") { throw WordImportProblem.timeout }
            throw WordImportProblem.failed
        }
        return data
    }
}
