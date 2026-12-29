import Foundation

private let logURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Hold.log")
private let logQueue = DispatchQueue(label: "hold.log")

/// Errors only. File and email names are never written.
func logError(_ what: String, _ error: Error? = nil) {
    var parts: [String] = []
    var cur = error as NSError?
    while let n = cur { parts.append("\(n.domain) \(n.code)"); cur = n.userInfo[NSUnderlyingErrorKey] as? NSError }
    let line = "\(ISO8601DateFormatter().string(from: Date())) \(what) \(parts.joined(separator: " <- "))\n"
    logQueue.async {
        if let h = try? FileHandle(forWritingTo: logURL) {
            _ = try? h.seekToEnd(); try? h.write(contentsOf: Data(line.utf8)); try? h.close()
        } else { try? Data(line.utf8).write(to: logURL) }
    }
}
