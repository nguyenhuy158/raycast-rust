import AppKit
import CoreAudio
import CoreMediaIO

enum AutoQuitActivity {
    private static let mediaPlayers = ["com.spotify.client", "com.apple.Music"]

    private static func audioValues(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [UInt32]? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr else { return nil }
        if size == 0 { return [] }
        var values = Array(repeating: UInt32.zero, count: Int(size) / MemoryLayout<UInt32>.size)
        let status = values.withUnsafeMutableBytes { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0.baseAddress!) }
        return status == noErr ? values : nil
    }

    private static func cameraValues(_ object: CMIOObjectID, _ selector: CMIOObjectPropertySelector) -> [UInt32]? {
        var address = CMIOObjectPropertyAddress(mSelector: selector, mScope: UInt32(kCMIOObjectPropertyScopeGlobal), mElement: UInt32(kCMIOObjectPropertyElementMain))
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr else { return nil }
        if size == 0 { return [] }
        var values = Array(repeating: UInt32.zero, count: Int(size) / MemoryLayout<UInt32>.size)
        var used: UInt32 = 0
        let status = values.withUnsafeMutableBytes { CMIOObjectGetPropertyData(object, &address, 0, nil, size, &used, $0.baseAddress!) }
        return status == noErr ? values : nil
    }

    private static func deviceInUse(_ scope: AudioObjectPropertyScope) -> Bool {
        guard let devices = audioValues(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices) else { return true }
        return devices.contains { device in
            guard let streams = audioValues(device, kAudioDevicePropertyStreams, scope: scope) else { return true }
            return !streams.isEmpty && audioValues(device, kAudioDevicePropertyDeviceIsRunningSomewhere)?.first != 0
        }
    }

    @available(macOS 14.2, *)
    private static func playerIsPlaying(_ process: AudioObjectID, identifier: String) -> Bool {
        guard let running = audioValues(process, kAudioProcessPropertyIsRunningOutput)?.first else { return true }
        if running == 0 { return false }
        var address = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: value))
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr,
              let owner = value?.takeRetainedValue() as String?, !owner.isEmpty else { return true }
        return owner == identifier || owner.hasPrefix(identifier + ".")
    }

    static func shouldWait(_ identifier: String) -> Bool {
        guard let cameras = cameraValues(CMIOObjectID(kCMIOObjectSystemObject), UInt32(kCMIOHardwarePropertyDevices)),
              cameras.allSatisfy({ cameraValues($0, UInt32(kCMIODevicePropertyDeviceIsRunningSomewhere))?.first == 0 }) else { return true }
        guard #available(macOS 14.2, *) else {
            return deviceInUse(kAudioObjectPropertyScopeInput) || (mediaPlayers.contains(identifier) && deviceInUse(kAudioObjectPropertyScopeOutput))
        }
        guard let processes = audioValues(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList) else { return true }
        for process in processes {
            guard audioValues(process, kAudioProcessPropertyIsRunningInput)?.first == 0 else { return true }
            if mediaPlayers.contains(identifier), playerIsPlaying(process, identifier: identifier) { return true }
        }
        return false
    }
}

final class AutoQuit {
    static let title = "Auto Quit"
    static let enable = "Enable Auto Quit"
    static let disable = "Disable Auto Quit"
    static let inherited = 0
    static let durations = [1, 3, 5, 10, 15]
    static let initialMinutes = 3
    private static let secondsPerMinute: TimeInterval = 60
    private static let ruleKey = "autoQuitApplications"
    private static let durationKey = "autoQuitDefaultMinutes"
    private static let protected = ["com.apple.finder", "com.raycast.macos", "io.github.nguyenhuy158.raycast-rust"]
    private struct Pending {
        let app: NSRunningApplication
        let since: TimeInterval
        let token = UUID()
        var checking = false
    }
    private let defaults: UserDefaults
    private let clock: () -> TimeInterval
    private let frontmost: () -> pid_t?
    typealias ActivityCheck = (String, @escaping (Bool) -> Void) -> Void
    private let checkActivity: ActivityCheck
    private var timers = [pid_t: Pending]()
    private var observers = [NSObjectProtocol]()
    private var wake: Timer?
    private(set) var rules: [String: Int]

    init(defaults: UserDefaults = .standard, clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         frontmost: @escaping () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier },
         checkActivity: @escaping ActivityCheck = { id, receive in
             DispatchQueue.global(qos: .utility).async {
                 let wait = AutoQuitActivity.shouldWait(id)
                 DispatchQueue.main.async { receive(wait) }
             }
         }) {
        self.defaults = defaults
        self.clock = clock
        self.frontmost = frontmost
        self.checkActivity = checkActivity
        rules = (defaults.dictionary(forKey: Self.ruleKey) as? [String: Int] ?? [:]).filter {
            Self.permits($0.key) && ($0.value == Self.inherited || Self.durations.contains($0.value))
        }
    }

    static func permits(_ id: String) -> Bool {
        !id.isEmpty && !protected.contains(id) && id != Bundle.main.bundleIdentifier
    }

    var defaultMinutes: Int {
        get {
            let value = defaults.integer(forKey: Self.durationKey)
            return Self.durations.contains(value) ? value : Self.initialMinutes
        }
        set {
            guard Self.durations.contains(newValue) else { return }
            defaults.set(newValue, forKey: Self.durationKey)
            schedule()
        }
    }

    func set(_ id: String, minutes: Int?) {
        guard Self.permits(id) else { return }
        if let minutes, minutes != Self.inherited && !Self.durations.contains(minutes) { return }
        let newRule = rules[id] == nil
        rules[id] = minutes
        defaults.set(rules, forKey: Self.ruleKey)
        if minutes == nil { timers = timers.filter { $0.value.app.bundleIdentifier != id } }
        else if newRule {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) where app.processIdentifier != frontmost() { background(app) }
        }
        schedule()
    }

    func start() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didDeactivateApplicationNotification, NSWorkspace.didHideApplicationNotification, NSWorkspace.didActivateApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      let id = app.bundleIdentifier, self.rules[id] != nil else { return }
                if name == NSWorkspace.didActivateApplicationNotification || name == NSWorkspace.didTerminateApplicationNotification {
                    self.timers.removeValue(forKey: app.processIdentifier)
                } else { self.background(app) }
                self.schedule()
            })
        }
        for id in rules.keys {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) where app.processIdentifier != frontmost() { background(app) }
        }
        schedule()
    }

    private func background(_ app: NSRunningApplication) {
        guard app.activationPolicy == .regular, !app.isTerminated, let id = app.bundleIdentifier, rules[id] != nil,
              timers[app.processIdentifier] == nil else { return }
        timers[app.processIdentifier] = Pending(app: app, since: clock())
    }

    private func deadline(_ pending: Pending) -> TimeInterval {
        guard let id = pending.app.bundleIdentifier, let minutes = rules[id] else { return .infinity }
        return pending.since + Double(minutes == Self.inherited ? defaultMinutes : minutes) * Self.secondsPerMinute
    }

    private func schedule() {
        wake?.invalidate()
        wake = nil
        let next = timers.values.lazy.filter { !$0.checking }.map(deadline).min()
        guard let next, next.isFinite else { return }
        wake = Timer.scheduledTimer(withTimeInterval: max(0, next - clock()), repeats: false) { [weak self] _ in self?.runDue() }
    }

    func runDue() {
        let now = clock()
        for (pid, pending) in timers where !pending.checking && deadline(pending) <= now {
            let app = pending.app
            guard !app.isTerminated, app.activationPolicy == .regular, let id = app.bundleIdentifier,
                  Self.permits(id), rules[id] != nil, frontmost() != pid else {
                timers.removeValue(forKey: pid)
                continue
            }
            timers[pid]?.checking = true
            checkActivity(id) { [weak self] wait in
                guard let self, self.timers[pid]?.token == pending.token else { return }
                if self.deadline(pending) > self.clock() {
                    self.timers[pid]?.checking = false
                } else {
                    self.timers.removeValue(forKey: pid)
                    let front = self.frontmost()
                    if !app.isTerminated && front != pid {
                        if front == nil || wait { self.timers[pid] = Pending(app: app, since: self.clock()) }
                        else { _ = app.terminate() }
                    }
                }
                self.schedule()
            }
        }
        schedule()
    }

    deinit {
        wake?.invalidate()
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
    }
}
