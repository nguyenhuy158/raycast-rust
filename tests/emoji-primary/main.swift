import Foundation

let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
precondition(EmojiPrimaryAction.read(from: defaults) == .paste)
precondition(EmojiPrimaryAction.paste.available(canInsert: false) == .copy)
EmojiPrimaryAction.copy.save(to: defaults)
let reopened = UserDefaults(suiteName: suite)!
precondition(EmojiPrimaryAction.read(from: reopened).available(canInsert: true) == .copy)
EmojiPrimaryAction.paste.save(to: reopened)
precondition(EmojiPrimaryAction.read(from: defaults).available(canInsert: true) == .paste)
print("Emoji primary action, relaunch and fallback passed")
