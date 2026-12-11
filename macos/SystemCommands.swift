import AppKit
import AudioToolbox

enum SystemCommand: String, CaseIterable {
    case louder = "Turn Volume Up", quieter = "Turn Volume Down", mute = "Toggle Mute"
    case silent = "Set Volume to 0%", low = "Set Volume to 25%", half = "Set Volume to 50%"
    case high = "Set Volume to 75%", full = "Set Volume to 100%"
    case setVolume = "Set Volume"
    case appearance = "Toggle System Appearance"

    static let category = "System"
    static let volumeSteps: Float = 16
    private static let maximumPercent = 100
    private static let quarter: Float = 0.25
    private static let midpoint: Float = 0.5

    var symbol: String {
        switch self {
        case .appearance: return "circle.lefthalf.filled"
        case .mute, .silent: return "speaker.slash.fill"
        case .quieter, .low: return "speaker.wave.1.fill"
        default: return "speaker.wave.2.fill"
        }
    }

    static func volumePrompt() -> (NSAlert, NSTextField) {
        let alert = NSAlert()
        alert.messageText = Self.setVolume.rawValue
        alert.informativeText = "Enter an output volume from 0 to 100 percent."
        let input = NSTextField(string: "")
        input.placeholderString = "Volume (%)"
        input.setAccessibilityLabel("Volume percentage")
        input.sizeToFit()
        alert.accessoryView = input
        alert.window.initialFirstResponder = input
        alert.addButton(withTitle: "Set")
        alert.addButton(withTitle: "Cancel")
        return (alert, input)
    }

    func run(percentage: String? = nil, output: () throws -> SystemOutput = { try DeviceOutput() },
             appearanceAction: () throws -> Void = SystemAppearance.toggle) throws {
        if self == .appearance { try appearanceAction(); return }
        if self == .setVolume {
            guard let text = percentage?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let percent = Int(text), (0...Self.maximumPercent).contains(percent) else {
                throw SystemControlError.invalidPercentage
            }
            try output().setVolume(Float(percent) / Float(Self.maximumPercent))
            return
        }
        let device = try output()
        switch self {
        case .louder: try device.setVolume(min(1, try device.volume() + 1 / Self.volumeSteps))
        case .quieter: try device.setVolume(max(0, try device.volume() - 1 / Self.volumeSteps))
        case .mute: try device.setMuted(!device.muted())
        case .silent: try device.setVolume(0)
        case .low: try device.setVolume(Self.quarter)
        case .half: try device.setVolume(Self.midpoint)
        case .high: try device.setVolume(1 - Self.quarter)
        case .full: try device.setVolume(1)
        case .setVolume, .appearance: break
        }
    }
}

protocol SystemOutput {
    func volume() throws -> Float
    func setVolume(_ value: Float) throws
    func muted() throws -> Bool
    func setMuted(_ value: Bool) throws
}

private enum SystemControlError: LocalizedError {
    case noOutput, unsupported, invalidPercentage, appearance(String)

    var errorDescription: String? {
        switch self {
        case .invalidPercentage: return "Enter a whole number from 0 to 100."
        case .noOutput: return "No active sound output device."
        case .unsupported: return "This sound output does not support this control."
        case .appearance(let message): return message
        }
    }
}

struct DeviceOutput: SystemOutput {
    private let id: AudioObjectID
    private static let volumeSelector = kAudioHardwareServiceDeviceProperty_VirtualMainVolume

    init() throws {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: device))
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { throw SystemControlError.noOutput }
        id = device
    }

    private func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        .init(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    private func read<T>(_ selector: AudioObjectPropertySelector, initial: T) throws -> T {
        var property = address(selector)
        var value = initial
        let status = withUnsafeMutableBytes(of: &value) { bytes in
            var size = UInt32(bytes.count)
            return AudioObjectGetPropertyData(id, &property, 0, nil, &size, bytes.baseAddress!)
        }
        guard status == noErr else { throw SystemControlError.unsupported }
        return value
    }

    private func write<T>(_ value: T, selector: AudioObjectPropertySelector) throws {
        var property = address(selector)
        var writable = DarwinBoolean(false)
        guard AudioObjectIsPropertySettable(id, &property, &writable) == noErr, writable.boolValue else {
            throw SystemControlError.unsupported
        }
        let status = withUnsafeBytes(of: value) { bytes in
            AudioObjectSetPropertyData(id, &property, 0, nil, UInt32(bytes.count), bytes.baseAddress!)
        }
        guard status == noErr else { throw SystemControlError.unsupported }
    }

    func volume() throws -> Float { try read(Self.volumeSelector, initial: Float.zero) }
    func setVolume(_ value: Float) throws { try write(value, selector: Self.volumeSelector) }
    func muted() throws -> Bool { try read(kAudioDevicePropertyMute, initial: UInt32.zero) != 0 }
    func setMuted(_ value: Bool) throws { try write(UInt32(value ? 1 : 0), selector: kAudioDevicePropertyMute) }
}

enum SystemAppearance {
    static let script = #"tell application "System Events" to tell appearance preferences to set dark mode to not dark mode"#
    private static let interpreter = URL(fileURLWithPath: "/usr/bin/osascript")
    private static let expressionFlag = "-e"

    static func toggle() throws {
        let process = Process()
        let errors = Pipe()
        process.executableURL = interpreter
        process.arguments = [expressionFlag, script]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        try process.run()
        let data = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let message = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw SystemControlError.appearance(message.isEmpty ? "Could not change the system appearance." : message)
        }
    }
}
