import Testing
@testable import MonitorCore

@Suite("LaunchctlBuilder")
struct LaunchctlBuilderTests {
    @Test("Builds exact direct argument arrays without shell invocation")
    func argumentArrays() {
        #expect(
            LaunchctlBuilder.kickstartArgs(uid: 501, label: "com.frankenforecast.fcastd")
                == ["kickstart", "-k", "gui/501/com.frankenforecast.fcastd"]
        )
        #expect(
            LaunchctlBuilder.bootoutArgs(uid: 501, label: "com.frankenforecast.fcastd")
                == ["bootout", "gui/501/com.frankenforecast.fcastd"]
        )
        #expect(
            LaunchctlBuilder.bootstrapArgs(uid: 501, plistPath: "/Users/test/Library/LaunchAgents/com.frankenforecast.fcastd.plist")
                == ["bootstrap", "gui/501", "/Users/test/Library/LaunchAgents/com.frankenforecast.fcastd.plist"]
        )
        #expect(
            LaunchctlBuilder.printArgs(uid: 501, label: "com.frankenforecast.fcastd")
                == ["print", "gui/501/com.frankenforecast.fcastd"]
        )
    }

    @Test("Parses state, pid, and last exit code from launchctl print output")
    func parsesPrintOutput() {
        let sample = """
        gui/501/com.frankenforecast.fcastd = {
            active count = 0
            state = waiting
            pid = 9182
            last exit code = 78
        }
        """
        let parsed = LaunchctlBuilder.parsePrintOutput(sample)
        #expect(parsed.state == "waiting")
        #expect(parsed.pid == 9182)
        #expect(parsed.lastExitCode == 78)
    }

    @Test("Validates POSIX sun_path ceiling strictly under 104 bytes")
    func validatesSunPathLength() {
        #expect(UnixSocketTransport.validateSocketPath("") != nil)
        #expect(UnixSocketTransport.validateSocketPath("/tmp/daemon.sock") == nil)
        let tooLong = String(repeating: "a", count: 104)
        #expect(UnixSocketTransport.validateSocketPath(tooLong) != nil)
    }
}
