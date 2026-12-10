#![allow(deprecated, unexpected_cfgs)]
#[macro_use]
extern crate objc;
mod catalog;
mod shortcut;

use catalog::App;
use cocoa::{
    base::{id, nil, BOOL, NO, YES},
    foundation::{NSAutoreleasePool, NSPoint, NSRect, NSSize, NSString},
};
use objc::{
    declare::ClassDecl,
    runtime::{Object, Sel},
};
use std::{cell::RefCell, ffi::CStr};

const TITLE: &str = "Raycast Rust";
const HINT: &str = "⌃⌥Space  Toggle     ↑ ↓  Select     ↵  Open     esc  Dismiss";
const NO_RESULTS: &str = "No matching applications";
const WIDTH: f64 = 520.;
const HEIGHT: f64 = 356.;
const PAD: f64 = 18.;
const SEARCH_HEIGHT: f64 = 30.;
const ROW_HEIGHT: f64 = 30.;
const FOOTER_HEIGHT: f64 = 20.;
const WINDOW_STYLE: usize = 3;
const BUFFERED: usize = 2;
const FLOATING: isize = 3;
const ALL_SPACES: usize = 1;
const ACCESSORY: isize = 1;

struct State {
    apps: Vec<App>,
    hits: Vec<usize>,
    window: id,
    field: id,
    table: id,
    footer: id,
    hint: String,
}
thread_local! {static UI: RefCell<Option<State>>=const {RefCell::new(None)};}
fn ns(s: &str) -> id {
    unsafe {
        let string = NSString::alloc(nil).init_str(s);
        msg_send![string, autorelease]
    }
}
fn rect(x: f64, y: f64, w: f64, h: f64) -> NSRect {
    NSRect::new(NSPoint::new(x, y), NSSize::new(w, h))
}
fn ui<T>(f: impl FnOnce(&State) -> T) -> T {
    UI.with_borrow(|s| f(s.as_ref().unwrap()))
}
fn select(table: id, row: isize) {
    unsafe {
        let indices: id = msg_send![class!(NSIndexSet),indexSetWithIndex:row as usize];
        let _: () = msg_send![table,selectRowIndexes:indices byExtendingSelection:NO];
        let _: () = msg_send![table,scrollRowToVisible:row];
    }
}
fn refresh() {
    unsafe {
        let (table, footer, message, count) = UI.with_borrow_mut(|state| {
            let s = state.as_mut().unwrap();
            let value: id = msg_send![s.field, stringValue];
            let bytes: *const std::ffi::c_char = msg_send![value, UTF8String];
            let query = CStr::from_ptr(bytes).to_string_lossy();
            s.hits = catalog::search(&s.apps, &query);
            (
                s.table,
                s.footer,
                if s.hits.is_empty() {
                    NO_RESULTS.into()
                } else {
                    s.hint.clone()
                },
                s.hits.len(),
            )
        });
        let _: () = msg_send![table, reloadData];
        if count > 0 {
            select(table, 0)
        }
        let _: () = msg_send![footer,setStringValue:ns(&message)];
    }
}
fn show() {
    unsafe {
        let (window, field) = ui(|s| (s.window, s.field));
        let _: () = msg_send![field,setStringValue:ns("")];
        refresh();
        let app: id = msg_send![class!(NSApplication), sharedApplication];
        let _: () = msg_send![app,activateIgnoringOtherApps:YES];
        let _: () = msg_send![window,makeKeyAndOrderFront:nil];
        let _: BOOL = msg_send![window,makeFirstResponder:field];
    }
}
fn hide() {
    unsafe {
        let window = ui(|s| s.window);
        let _: () = msg_send![window,orderOut:nil];
        let app: id = msg_send![class!(NSApplication), sharedApplication];
        let _: () = msg_send![app,hide:nil];
    }
}
fn toggle() {
    unsafe {
        let window = ui(|s| s.window);
        let key: BOOL = msg_send![window, isKeyWindow];
        if key == YES {
            hide()
        } else {
            show()
        }
    }
}
fn launch() {
    unsafe {
        let target = ui(|s| {
            let row: isize = msg_send![s.table, selectedRow];
            s.hits
                .get(usize::try_from(row).ok()?)
                .map(|&i| s.apps[i].path.clone())
        });
        if let Some(path) = target {
            let ws: id = msg_send![class!(NSWorkspace), sharedWorkspace];
            let url: id = msg_send![class!(NSURL),fileURLWithPath:ns(&path.to_string_lossy())];
            let opened: BOOL = msg_send![ws,openURL:url];
            if opened == YES {
                hide()
            } else {
                let footer = ui(|s| s.footer);
                let _: () = msg_send![footer,setStringValue:ns("Could not open this application")];
            }
        }
    }
}
extern "C" fn changed(_: &Object, _: Sel, _: id) {
    refresh()
}
extern "C" fn rows(_: &Object, _: Sel, _: id) -> isize {
    ui(|s| s.hits.len() as isize)
}
extern "C" fn value(_: &Object, _: Sel, _: id, _: id, row: isize) -> id {
    ui(|s| {
        s.hits
            .get(row as usize)
            .map(|&i| ns(&s.apps[i].name))
            .unwrap_or(nil)
    })
}
extern "C" fn clicked(_: &Object, _: Sel, _: id) {
    launch()
}
extern "C" fn reopen(_: &Object, _: Sel, _: id, _: BOOL) -> BOOL {
    show();
    YES
}
const KEY_DOWN: usize = 10;
const RETURN_KEY: u16 = 36;
const KEYPAD_ENTER: u16 = 76;
const ESCAPE_KEY: u16 = 53;
const UP_ARROW: u16 = 126;
const DOWN_ARROW: u16 = 125;

extern "C" fn window_event(window: &Object, _: Sel, event: id) {
    unsafe {
        let kind: usize = msg_send![event, type];
        if kind == KEY_DOWN {
            let code: u16 = msg_send![event, keyCode];
            match code {
                ESCAPE_KEY => return hide(),
                RETURN_KEY | KEYPAD_ENTER => return launch(),
                UP_ARROW | DOWN_ARROW => {
                    let (table, count) = ui(|s| (s.table, s.hits.len() as isize));
                    if count > 0 {
                        let row: isize = msg_send![table, selectedRow];
                        let delta = if code == DOWN_ARROW { 1 } else { -1 };
                        select(table, (row + delta).clamp(0, count - 1));
                    }
                    return;
                }
                _ => {}
            }
        }
        let _: () = msg_send![super(window, class!(NSWindow)), sendEvent:event];
    }
}

unsafe fn launcher_window() -> id {
    let mut decl = ClassDecl::new("RustLauncherWindow", class!(NSWindow)).unwrap();
    decl.add_method(
        sel!(sendEvent:),
        window_event as extern "C" fn(&Object, Sel, id),
    );
    msg_send![decl.register(), alloc]
}
unsafe fn delegate() -> id {
    let mut decl = ClassDecl::new("RustLauncherDelegate", class!(NSObject)).unwrap();
    decl.add_method(
        sel!(numberOfRowsInTableView:),
        rows as extern "C" fn(&Object, Sel, _) -> _,
    );
    decl.add_method(
        sel!(tableView:objectValueForTableColumn:row:),
        value as extern "C" fn(&Object, Sel, _, _, _) -> _,
    );
    decl.add_method(
        sel!(controlTextDidChange:),
        changed as extern "C" fn(&Object, Sel, _),
    );
    decl.add_method(
        sel!(openSelected:),
        clicked as extern "C" fn(&Object, Sel, _),
    );
    decl.add_method(
        sel!(applicationShouldHandleReopen:hasVisibleWindows:),
        reopen as extern "C" fn(&Object, Sel, _, _) -> _,
    );
    msg_send![decl.register(), new]
}

unsafe fn make_menu(app: id) {
    let menu: id = msg_send![class!(NSMenu), new];
    let root: id = msg_send![class!(NSMenuItem), new];
    let _: () = msg_send![menu,addItem:root];
    let submenu: id = msg_send![class!(NSMenu), new];
    let _: id = msg_send![submenu,addItemWithTitle:ns("Quit Raycast Rust") action:sel!(terminate:) keyEquivalent:ns("q")];
    let _: () = msg_send![root,setSubmenu:submenu];
    let _: () = msg_send![app,setMainMenu:menu];
}

fn main() {
    unsafe {
        let _pool = NSAutoreleasePool::new(nil);
        let apps = catalog::installed();
        let app: id = msg_send![class!(NSApplication), sharedApplication];
        let _: BOOL = msg_send![app,setActivationPolicy:ACCESSORY];
        let controller = delegate();
        let _: () = msg_send![app,setDelegate:controller];
        make_menu(app);
        let window = launcher_window();
        let window: id = msg_send![window,initWithContentRect:rect(0.,0.,WIDTH,HEIGHT) styleMask:WINDOW_STYLE backing:BUFFERED defer:NO];
        let _: () = msg_send![window,setTitle:ns(TITLE)];
        let _: () = msg_send![window,setReleasedWhenClosed:NO];
        let _: () = msg_send![window,setLevel:FLOATING];
        let _: () = msg_send![window,setCollectionBehavior:ALL_SPACES];
        let _: () = msg_send![window, center];
        let content: id = msg_send![window, contentView];
        let field: id = msg_send![class!(NSSearchField), alloc];
        let field: id = msg_send![field,initWithFrame:rect(PAD,HEIGHT-PAD-SEARCH_HEIGHT,WIDTH-2.*PAD,SEARCH_HEIGHT)];
        let _: () = msg_send![field,setPlaceholderString:ns("Search applications…")];
        let _: () = msg_send![field,setDelegate:controller];
        let _: () = msg_send![field,setTarget:controller];
        let _: () = msg_send![field,setAction:sel!(openSelected:)];
        let _: () = msg_send![content,addSubview:field];
        let list_bounds = rect(
            PAD,
            PAD + FOOTER_HEIGHT,
            WIDTH - 2. * PAD,
            HEIGHT - 3. * PAD - SEARCH_HEIGHT - FOOTER_HEIGHT,
        );
        let scroll: id = msg_send![class!(NSScrollView), alloc];
        let scroll: id = msg_send![scroll,initWithFrame:list_bounds];
        let table: id = msg_send![class!(NSTableView), alloc];
        let table: id = msg_send![table,initWithFrame:rect(0.,0.,list_bounds.size.width,list_bounds.size.height)];
        let col: id = msg_send![class!(NSTableColumn), alloc];
        let col: id = msg_send![col,initWithIdentifier:ns("application")];
        let _: () = msg_send![col,setWidth:WIDTH-2.*PAD];
        let _: () = msg_send![table,addTableColumn:col];
        let _: () = msg_send![table,setHeaderView:nil];
        let _: () = msg_send![table,setRowHeight:ROW_HEIGHT];
        let _: () = msg_send![table,setTarget:controller];
        let _: () = msg_send![table,setDoubleAction:sel!(openSelected:)];
        let _: () = msg_send![scroll,setHasVerticalScroller:YES];
        let _: () = msg_send![scroll,setAutohidesScrollers:YES];
        let _: () = msg_send![scroll,setDocumentView:table];
        let _: () = msg_send![content,addSubview:scroll];
        let footer: id = msg_send![class!(NSTextField),labelWithString:ns(HINT)];
        let _: () = msg_send![footer,setFrame:rect(PAD,PAD/2.,WIDTH-2.*PAD,FOOTER_HEIGHT)];
        let _: () = msg_send![content,addSubview:footer];
        let hint = match shortcut::register() {
            Ok(()) => HINT.to_owned(),
            Err(status) => format!("Shortcut unavailable ({status}). Reopen the app from Finder."),
        };
        UI.with_borrow_mut(|s| {
            *s = Some(State {
                apps,
                hits: vec![],
                window,
                field,
                table,
                footer,
                hint,
            })
        });
        let _: () = msg_send![table,setDataSource:controller];
        let _: () = msg_send![app, finishLaunching];
        show();
        let _: () = msg_send![app, run];
    }
}
