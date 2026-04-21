import Foundation

struct ShellOutput {
    let stdout: String
    let stderr: String
    let exitStatus: Int32
}

enum ShellCommandError: LocalizedError {
    case commandFailed(
        executable: String,
        arguments: [String],
        exitStatus: Int32,
        stdout: String,
        stderr: String
    )

    var errorDescription: String? {
        switch self {
        case let .commandFailed(executable, arguments, exitStatus, _, stderr):
            let renderedArguments = arguments.joined(separator: " ")
            let renderedStderr = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if renderedStderr.isEmpty {
                return "\(executable) \(renderedArguments) failed with exit code \(exitStatus)"
            }
            return "\(executable) \(renderedArguments) failed with exit code \(exitStatus): \(renderedStderr)"
        }
    }
}

struct ShellCommandRunner {
    func run(
        _ executable: String,
        arguments: [String] = [],
        environment: [String: String] = [:]
    ) async throws -> ShellOutput {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()

            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            var safeEnvironment = ProcessInfo.processInfo.environment
            safeEnvironment["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
            environment.forEach { key, value in
                safeEnvironment[key] = value
            }
            process.environment = safeEnvironment

            process.terminationHandler = { terminatedProcess in
                let stdout = String(
                    data: stdoutPipe.fileHandleForReading.readDataToEndOfFile(),
                    encoding: .utf8
                ) ?? ""
                let stderr = String(
                    data: stderrPipe.fileHandleForReading.readDataToEndOfFile(),
                    encoding: .utf8
                ) ?? ""

                if terminatedProcess.terminationStatus == 0 {
                    continuation.resume(
                        returning: ShellOutput(
                            stdout: stdout,
                            stderr: stderr,
                            exitStatus: terminatedProcess.terminationStatus
                        )
                    )
                    return
                }

                continuation.resume(
                    throwing: ShellCommandError.commandFailed(
                        executable: executable,
                        arguments: arguments,
                        exitStatus: terminatedProcess.terminationStatus,
                        stdout: stdout,
                        stderr: stderr
                    )
                )
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    func runAppleScript(_ script: String) async throws -> ShellOutput {
        try await run("/usr/bin/osascript", arguments: ["-e", script])
    }
}

enum ShellQuoter {
    static func sh(_ text: String) -> String {
        let escaped = text.replacingOccurrences(of: "'", with: "'\"'\"'")
        return "'\(escaped)'"
    }

    static func appleScriptLiteral(_ text: String) -> String {
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}
