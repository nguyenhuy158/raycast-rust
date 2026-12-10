use std::{ffi::c_void, ptr};

type Handle = *mut c_void;
type Callback = extern "C" fn(Handle, Handle, Handle) -> i32;
#[repr(C)]
struct EventType {
    class: u32,
    kind: u32,
}
#[repr(C)]
struct HotKeyId {
    signature: u32,
    id: u32,
}

#[link(name = "Carbon", kind = "framework")]
extern "C" {
    fn GetApplicationEventTarget() -> Handle;
    fn InstallEventHandler(
        target: Handle,
        callback: Callback,
        count: u32,
        events: *const EventType,
        data: Handle,
        handler: *mut Handle,
    ) -> i32;
    fn RegisterEventHotKey(
        key: u32,
        modifiers: u32,
        id: HotKeyId,
        target: Handle,
        options: u32,
        hotkey: *mut Handle,
    ) -> i32;
}
const KEYBOARD: u32 = u32::from_be_bytes(*b"keyb");
const HOT_KEY_PRESSED: u32 = 5;
const SPACE_KEY: u32 = 49;
const CONTROL: u32 = 1 << 12;
const OPTION: u32 = 1 << 11;
const SIGNATURE: u32 = u32::from_be_bytes(*b"RsLn");
extern "C" fn pressed(_: Handle, _: Handle, _: Handle) -> i32 {
    super::toggle();
    0
}
pub fn register() -> Result<(), i32> {
    unsafe {
        let target = GetApplicationEventTarget();
        let event = EventType {
            class: KEYBOARD,
            kind: HOT_KEY_PRESSED,
        };
        let status =
            InstallEventHandler(target, pressed, 1, &event, ptr::null_mut(), ptr::null_mut());
        if status != 0 {
            return Err(status);
        }
        let mut handle = ptr::null_mut();
        let status = RegisterEventHotKey(
            SPACE_KEY,
            CONTROL | OPTION,
            HotKeyId {
                signature: SIGNATURE,
                id: 1,
            },
            target,
            0,
            &mut handle,
        );
        if status != 0 {
            Err(status)
        } else {
            Ok(())
        }
    }
}
