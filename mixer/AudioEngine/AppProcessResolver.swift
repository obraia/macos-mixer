import AppKit
import CoreAudio
import Darwin

/// Maps Core Audio process objects to the app the user recognizes.
///
/// Browsers and Electron apps play audio from helper processes, so the process that
/// owns the sound is usually not the app itself.
nonisolated enum AppProcessResolver {
    struct AppProcesses {
        let bundleIdentifier: String
        let application: NSRunningApplication
        var processObjectIDs: [AudioObjectID] = []
        var runningOutputObjectIDs: [AudioObjectID] = []
    }

    static func resolve() throws -> [String: AppProcesses] {
        let ownPID = getpid()
        let regularApps = Dictionary(
            NSWorkspace.shared.runningApplications
                .filter { $0.activationPolicy == .regular }
                .compactMap { app in app.bundleIdentifier.map { ($0, app) } },
            uniquingKeysWith: { first, _ in first }
        )
        var result: [String: AppProcesses] = [:]

        for objectID in try AudioObjectID.system.readObjectIDs(kAudioHardwarePropertyProcessObjectList).sorted() {
            // Processes can exit while we iterate; skip the ones that are already gone.
            guard let pid = try? objectID.read(kAudioProcessPropertyPID, initial: pid_t(-1)),
                  pid > 0, pid != ownPID,
                  let app = owningApplication(pid: pid, objectID: objectID, regularApps: regularApps),
                  let bundleIdentifier = app.bundleIdentifier else {
                continue
            }

            var entry = result[bundleIdentifier] ?? AppProcesses(bundleIdentifier: bundleIdentifier, application: app)
            entry.processObjectIDs.append(objectID)
            if (try? objectID.read(kAudioProcessPropertyIsRunningOutput, initial: UInt32(0))) == 1 {
                entry.runningOutputObjectIDs.append(objectID)
            }
            result[bundleIdentifier] = entry
        }

        return result
    }

    private static func owningApplication(pid: pid_t, objectID: AudioObjectID, regularApps: [String: NSRunningApplication]) -> NSRunningApplication? {
        if let owner = responsiblePID(for: pid), owner != pid,
           let app = NSRunningApplication(processIdentifier: owner), app.bundleIdentifier != nil {
            return app
        }

        let app = NSRunningApplication(processIdentifier: pid)
        if let app, app.activationPolicy == .regular {
            return app
        }

        // "com.vendor.app.helper.renderer" -> "com.vendor.app"
        if let helperID = app?.bundleIdentifier ?? (try? objectID.readString(kAudioProcessPropertyBundleID)),
           let range = helperID.range(of: ".helper", options: .caseInsensitive),
           let parent = regularApps[String(helperID[..<range.lowerBound])] {
            return parent
        }

        return app
    }

    /// libsystem's lookup for "which app is this helper working for". It is not in the public
    /// headers, so it is resolved at runtime and everything still works by bundle ID without it.
    /// It is the only way to attribute Safari's audio, which comes from com.apple.WebKit.GPU.
    private static func responsiblePID(for pid: pid_t) -> pid_t? {
        guard let lookup = responsibilityLookup else { return nil }
        let owner = lookup(pid)
        return owner > 0 ? owner : nil
    }

    private typealias ResponsibilityLookup = @convention(c) (pid_t) -> pid_t

    private static let responsibilityLookup: ResponsibilityLookup? = {
        let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let symbol = dlsym(defaultHandle, "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: ResponsibilityLookup.self)
    }()
}
