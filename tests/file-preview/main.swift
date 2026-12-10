import Carbon
import AppKit

precondition(!FilePreview.opens(key: kVK_Space, modifiers: [], listFocused: false))
precondition(FilePreview.opens(key: kVK_Space, modifiers: [], listFocused: true))
precondition(!FilePreview.opens(key: kVK_Space, modifiers: .option, listFocused: true))
for key in [kVK_ANSI_Y, kVK_ANSI_L] {
    precondition(FilePreview.opens(key: key, modifiers: .command, listFocused: false))
    precondition(!FilePreview.opens(key: key, modifiers: [], listFocused: false))
    precondition(!FilePreview.opens(key: key, modifiers: [.shift, .command], listFocused: false))
}
print("File preview shortcut and filename-space routing passed")
