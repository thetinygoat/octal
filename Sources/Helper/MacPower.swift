import CoreGraphics
import Foundation
import IOKit
import SystemConfiguration

final class MacPower: PowerHardware {
    var consoleUser: uid_t? {
        var uid: uid_t = 0
        guard SCDynamicStoreCopyConsoleUser(nil, &uid, nil) != nil, uid != 0 else { return nil }
        return uid
    }

    private let system = SystemReadings()
    var disabled: Bool? { system.disabled }
    var lidClosed: Bool? { system.lidClosed }
    var reading: Reading { system.reading }

    func setDisabled(_ value: Bool) -> Bool {
        let success = run(["-a", "disablesleep", value ? "1" : "0"])
        for _ in 0..<10 {
            if disabled == value { return success }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }

    func sleepIfClosed(displayOnly: Bool) -> Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 2)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(2, &ids, &count) == .success,
              count == 1, CGDisplayIsBuiltin(ids[0]) != 0,
              disabled == displayOnly, lidClosed == true else { return false }
        if displayOnly && CGDisplayIsAsleep(ids[0]) != 0 { return true }
        return run([displayOnly ? "displaysleepnow" : "sleepnow"])
    }

    private func run(_ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = arguments
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        process.standardInput = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        do { try process.run() } catch { return false }
        if done.wait(timeout: .now() + 3) == .timedOut {
            process.terminate()
            if done.wait(timeout: .now() + 1) == .timedOut, process.isRunning {
                kill(process.processIdentifier, SIGKILL)
                _ = done.wait(timeout: .now() + 1)
            }
            return false
        }
        return process.terminationStatus == 0
    }
}

// Only a known false baseline is ever overridden. An empty, root-only file is the
// entire recovery record, so a crash cannot leave a partially encoded value.
struct SystemRecord: RecoveryRecord {
    private let path = "/private/var/db/" + Octal.service + ".restore"
    private enum Failure: Error { case unsafeRecord, io }

    var pending: Bool {
        get throws {
            var info = stat()
            guard lstat(path, &info) == 0 else {
                if errno == ENOENT { return false }
                throw Failure.io
            }
            guard info.st_uid == 0, info.st_nlink == 1, info.st_size == 0,
                  info.st_mode == S_IFREG | 0o600 else { throw Failure.unsafeRecord }
            return true
        }
    }

    func arm() throws {
        let fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Failure.io }
        defer { close(fd) }
        guard fsync(fd) == 0 else {
            try clear()
            throw Failure.io
        }
    }

    func clear() throws {
        guard try pending, unlink(path) == 0 else { throw Failure.io }
    }
}
