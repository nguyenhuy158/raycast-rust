import AppKit

final class FixtureOutput: SystemOutput {
    var level: Float = 0.5
    var isMuted = false
    func volume() -> Float { level }
    func setVolume(_ value: Float) { level = value }
    func muted() -> Bool { isMuted }
    func setMuted(_ value: Bool) { isMuted = value }
}

let device = FixtureOutput()
for (command, level): (SystemCommand, Float) in [(.silent, 0), (.low, 0.25), (.half, 0.5), (.high, 0.75), (.full, 1)] {
    try command.run(output: { device })
    precondition(device.level == level)
}
try SystemCommand.louder.run(output: { device })
precondition(device.level == 1)
try SystemCommand.quieter.run(output: { device })
precondition(device.level == 1 - 1 / SystemCommand.volumeSteps)
try SystemCommand.silent.run(output: { device })
try SystemCommand.quieter.run(output: { device })
precondition(device.level == 0)
try SystemCommand.mute.run(output: { device })
precondition(device.isMuted)
try SystemCommand.mute.run(output: { device })
precondition(!device.isMuted)
var appearanceChanges = 0
try SystemCommand.appearance.run(output: { fatalError("Appearance requested an audio device") }, appearanceAction: { appearanceChanges += 1 })
precondition(appearanceChanges == 1)
let script = NSAppleScript(source: SystemAppearance.script)!
var error: NSDictionary?
precondition(script.compileAndReturnError(&error), String(describing: error))
print("Volume presets, clamped steps, repeated mute, isolated appearance routing and script compilation passed")

for percent in [0, 37, 100] {
    try SystemCommand.setVolume.run(percentage: String(percent), output: { device })
    precondition(device.level == Float(percent) / 100)
}
for invalid in ["", "-1", "101", "not a percentage"] {
    do {
        try SystemCommand.setVolume.run(percentage: invalid, output: { fatalError("Invalid input accessed device") })
        fatalError("Accepted invalid percentage")
    } catch {}
}
