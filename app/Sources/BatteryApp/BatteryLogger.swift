import Foundation

enum BatteryLogger {
    private static let queue = DispatchQueue(label: "co.palokaj.battery.gui.log")

    private static var logFileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".battery", isDirectory: true)
            .appendingPathComponent("gui.log")
    }

    static func log(_ values: Any...) {
        let message = values.map { String(describing: $0) }.joined(separator: " ")
        print(message)

        queue.async {
            let logDirectory = logFileURL.deletingLastPathComponent()
            do {
                try FileManager.default.createDirectory(
                    at: logDirectory,
                    withIntermediateDirectories: true
                )

                if !FileManager.default.fileExists(atPath: logFileURL.path) {
                    FileManager.default.createFile(atPath: logFileURL.path, contents: nil)
                }

                let line = "\(message)\n"
                guard let data = line.data(using: .utf8) else {
                    return
                }

                let handle = try FileHandle(forWritingTo: logFileURL)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
            } catch {
                print("Unable to write logs to file:", error.localizedDescription)
            }
        }
    }
}
