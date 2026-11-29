//! The window's native menu bar.
//!
//! **Described by the frontend, built here.** What the menu holds depends on
//! what the window is doing — a project open or not, its recent list, and,
//! while a book is open in the editor, the editor's own commands merged in
//! (ADR-010) — and all of that is the frontend's state. So the frontend sends
//! a description (`set_app_menu`), this builds the native menu from it, and a
//! choice goes back to the frontend as a `menu` event with the item's id. The
//! menu decides nothing; it is another way to ask for commands the window
//! already has.
//!
//! # Off the main thread
//!
//! `set_app_menu` is `async` so it runs off the main thread. `Window::set_menu`
//! called on the main thread waits on the main thread, and the window stops
//! answering (easy-usfm's plugin met this first).

use serde::Deserialize;
use tauri::menu::{
    AboutMetadata, Menu, MenuBuilder, MenuItemBuilder, PredefinedMenuItem, Submenu, SubmenuBuilder,
};
use tauri::{AppHandle, Emitter, Manager, Runtime};

/// The event a menu choice is sent to the main window as.
pub const MENU_EVENT: &str = "app-menu";

/// One entry in a menu, as the frontend describes it.
#[derive(Debug, Clone, Deserialize, PartialEq)]
#[serde(tag = "kind", rename_all = "kebab-case")]
pub enum Entry {
    /// Something the frontend does, sent back by `id`.
    Item {
        id: String,
        label: String,
        #[serde(default)]
        accelerator: Option<String>,
        #[serde(default = "enabled")]
        enabled: bool,
    },
    Separator,
    /// One the platform does itself: undo, copy, quit and the like.
    Predefined {
        name: String,
    },
    Submenu {
        label: String,
        items: Vec<Entry>,
    },
}

fn enabled() -> bool {
    true
}

/// A top-level menu.
#[derive(Debug, Clone, Deserialize, PartialEq)]
pub struct TopMenu {
    pub label: String,
    pub items: Vec<Entry>,
}

fn predefined<R: Runtime>(
    app: &AppHandle<R>,
    name: &str,
) -> tauri::Result<Option<PredefinedMenuItem<R>>> {
    let product = app.package_info().name.clone();
    Ok(Some(match name {
        "undo" => PredefinedMenuItem::undo(app, None)?,
        "redo" => PredefinedMenuItem::redo(app, None)?,
        "cut" => PredefinedMenuItem::cut(app, None)?,
        "copy" => PredefinedMenuItem::copy(app, None)?,
        "paste" => PredefinedMenuItem::paste(app, None)?,
        "select-all" => PredefinedMenuItem::select_all(app, None)?,
        "minimize" => PredefinedMenuItem::minimize(app, None)?,
        "close-window" => PredefinedMenuItem::close_window(app, None)?,
        "hide" => PredefinedMenuItem::hide(app, None)?,
        "hide-others" => PredefinedMenuItem::hide_others(app, None)?,
        "show-all" => PredefinedMenuItem::show_all(app, None)?,
        "services" => PredefinedMenuItem::services(app, None)?,
        "quit" => PredefinedMenuItem::quit(
            app,
            Some(if cfg!(target_os = "macos") {
                "Quit BibleCompose"
            } else {
                "E&xit"
            }),
        )?,
        "about" => PredefinedMenuItem::about(
            app,
            Some(&format!("About {product}")),
            Some(AboutMetadata {
                name: Some(product.clone()),
                version: Some(app.package_info().version.to_string()),
                comments: Some("Typeset Scripture from USFM.".into()),
                license: Some("MIT".into()),
                ..Default::default()
            }),
        )?,
        _ => return Ok(None),
    }))
}

/// Builds one entry's item and adds it, skipping what cannot be built rather
/// than losing the whole menu over one accelerator a platform will not take.
fn add<'a, R: Runtime>(
    app: &'a AppHandle<R>,
    menu: SubmenuBuilder<'a, R, AppHandle<R>>,
    entry: &Entry,
) -> tauri::Result<SubmenuBuilder<'a, R, AppHandle<R>>> {
    Ok(match entry {
        Entry::Separator => menu.separator(),
        Entry::Predefined { name } => match predefined(app, name)? {
            Some(item) => menu.item(&item),
            None => menu,
        },
        Entry::Item {
            id,
            label,
            accelerator,
            enabled,
        } => {
            let plain = || MenuItemBuilder::with_id(id.as_str(), label).enabled(*enabled);
            let built = match accelerator {
                Some(keys) => plain()
                    .accelerator(keys)
                    .build(app)
                    .or_else(|_| plain().build(app)),
                None => plain().build(app),
            }?;
            menu.item(&built)
        }
        Entry::Submenu { label, items } => {
            let sub = submenu(app, label, items)?;
            menu.item(&sub)
        }
    })
}

fn submenu<R: Runtime>(
    app: &AppHandle<R>,
    label: &str,
    items: &[Entry],
) -> tauri::Result<Submenu<R>> {
    let mut sub = SubmenuBuilder::new(app, label);
    for entry in items {
        sub = add(app, sub, entry)?;
    }
    sub.build()
}

/// The native menu for a description.
pub fn build<R: Runtime>(app: &AppHandle<R>, menus: &[TopMenu]) -> tauri::Result<Menu<R>> {
    let tops = menus
        .iter()
        .map(|top| submenu(app, &top.label, &top.items))
        .collect::<tauri::Result<Vec<_>>>()?;
    let refs: Vec<&dyn tauri::menu::IsMenuItem<R>> = tops
        .iter()
        .map(|s| s as &dyn tauri::menu::IsMenuItem<R>)
        .collect();
    MenuBuilder::new(app).items(&refs).build()
}

/// Puts a menu up for the main window. Windows and Linux have a bar per
/// window; macOS has one for the application.
pub fn install<R: Runtime>(app: &AppHandle<R>, menus: &[TopMenu]) -> tauri::Result<()> {
    let menu = build(app, menus)?;
    if cfg!(target_os = "macos") {
        app.set_menu(menu)?;
    } else if let Some(window) = app.get_webview_window("main") {
        window.set_menu(menu)?;
    }
    Ok(())
}

/// Sends every choice from this menu to the main window. Once, at start.
pub fn forward<R: Runtime>(app: &AppHandle<R>) {
    app.on_menu_event(|app, event| {
        let id = event.id().0.as_str();
        // Only the frontend's own items: easy-usfm's plugin forwards its own
        // ids on macOS, and predefined items have ids nobody listens for.
        if let Some(rest) = id.strip_prefix("app:") {
            let _ = app.emit_to("main", MENU_EVENT, rest);
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The description the frontend sends reads as what it means.
    #[test]
    fn a_menu_description_reads_from_its_json() {
        let json = r#"[{"label":"File","items":[
            {"kind":"item","id":"app:open","label":"Open…","accelerator":"CmdOrCtrl+O"},
            {"kind":"separator"},
            {"kind":"submenu","label":"Open Recent","items":[
                {"kind":"item","id":"app:recent:0","label":"Genesis","enabled":false}
            ]},
            {"kind":"predefined","name":"quit"}
        ]}]"#;
        let menus: Vec<TopMenu> = serde_json::from_str(json).expect("parses");
        assert_eq!(menus[0].label, "File");
        assert_eq!(
            menus[0].items[0],
            Entry::Item {
                id: "app:open".into(),
                label: "Open…".into(),
                accelerator: Some("CmdOrCtrl+O".into()),
                enabled: true,
            }
        );
        assert_eq!(menus[0].items[1], Entry::Separator);
        match &menus[0].items[2] {
            Entry::Submenu { items, .. } => {
                assert!(matches!(&items[0], Entry::Item { enabled: false, .. }))
            }
            other => panic!("not a submenu: {other:?}"),
        }
        assert_eq!(
            menus[0].items[3],
            Entry::Predefined {
                name: "quit".into()
            }
        );
    }
}
