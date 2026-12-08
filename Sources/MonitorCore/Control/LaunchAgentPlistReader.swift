import Foundation

/// Parsed settings discovered from a macOS LaunchAgent `.plist` (`ProgramArguments`).
public struct LaunchAgentSpec: Sendable, Equatable {
    public let label: String?
    public let binaryPath: String?
    public let dataRoot: String?
    public let configPath: String?
    public let derivedSocketPath: String?
    public let programArguments: [String]

    public init(
        label: String? = nil,
        binaryPath: String? = nil,
        dataRoot: String? = nil,
        configPath: String? = nil,
        derivedSocketPath: String? = nil,
        programArguments: [String] = []
    ) {
        self.label = label
        self.binaryPath = binaryPath
        self.dataRoot = dataRoot
        self.configPath = configPath
        self.derivedSocketPath = derivedSocketPath
        self.programArguments = programArguments
    }
}

/// Reads `--data-root` and `--config` directly from the installed `fcastd` LaunchAgent plist.
public enum LaunchAgentPlistReader {
    public static func read(atPath path: String) -> LaunchAgentSpec? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
            return nil
        }
        return parse(plistData: data)
    }

    public static func parse(plistData: Data) -> LaunchAgentSpec? {
        guard let raw = try? PropertyListSerialization.propertyList(from: plistData, format: nil),
              let dict = raw as? [String: Any]
        else {
            return nil
        }
        let label = dict["Label"] as? String
        let args = (dict["ProgramArguments"] as? [String]) ?? []
        let binaryPath = args.first
        let dataRoot = extractFlagValue("--data-root", from: args)
        let configPath = extractFlagValue("--config", from: args)
        let derivedSocket = dataRoot.map { ($0 as NSString).appendingPathComponent("daemon.sock") }
        return LaunchAgentSpec(
            label: label,
            binaryPath: binaryPath,
            dataRoot: dataRoot,
            configPath: configPath,
            derivedSocketPath: derivedSocket,
            programArguments: args
        )
    }

    private static func extractFlagValue(_ flag: String, from args: [String]) -> String? {
        for (idx, token) in args.enumerated() {
            if token == flag, idx + 1 < args.count {
                let next = args[idx + 1].trimmingCharacters(in: .whitespacesAndNewlines)
                return next.isEmpty ? nil : next
            }
            if let value = token.stripPrefix("\(flag)=") {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : trimmed
            }
        }
        return nil
    }
}

private extension String {
    func stripPrefix(_ prefix: String) -> String? {
        guard hasPrefix(prefix) else { return nil }
        return String(dropFirst(prefix.count))
    }
}
