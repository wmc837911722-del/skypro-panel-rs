//! Standalone Windows settings dialog. All interaction runs on the dialog thread.
#![cfg_attr(windows, windows_subsystem = "windows")]

#[cfg(not(windows))]
fn main() {
    eprintln!("The settings panel requires Windows 11.");
}

#[cfg(windows)]
fn main() -> std::process::ExitCode {
    windows::run()
}

#[cfg(windows)]
mod windows {
    use panel_core::{is_newer, resolve_language};
    use std::process::ExitCode;
    use std::ptr::{null, null_mut};
    use std::sync::LazyLock;
    use windows_sys::Win32::{
        Foundation::{ERROR_SUCCESS, HWND, LPARAM, WPARAM},
        Globalization::{GetUserDefaultUILanguage, GetUserPreferredUILanguages, MUI_LANGUAGE_NAME},
        System::{LibraryLoader::GetModuleHandleW, Registry::*},
        UI::{
            Controls::CheckRadioButton,
            HiDpi::{DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2, SetProcessDpiAwarenessContext},
            WindowsAndMessaging::*,
        },
    };
    use windows_sys::core::{PCWSTR, w};

    const KEY: PCWSTR = w!(r"Software\Skypro\OfflinePanel");
    const VALUE: PCWSTR = w!("SDLanguageSetting");
    const LOCAL: &str = env!("CARGO_PKG_VERSION");
    static SYSTEM_LANGUAGE: LazyLock<&str> = LazyLock::new(system_language);
    const LANGUAGE: i32 = 10;
    const AUTO: i32 = 11;
    const ZH: i32 = 12;
    const EN: i32 = 13;
    const VERSIONS: i32 = 14;
    const LABEL: i32 = 15;
    const VERSION: i32 = 16;
    const RESULT: i32 = 17;

    fn wide(text: &str) -> Vec<u16> {
        text.encode_utf16().chain([0]).collect()
    }

    fn system_language() -> &'static str {
        let mut count = 0;
        let mut len = 0;
        // Windows returns an ordered double-NUL-terminated list of language tags.
        let query = |ptr, size: &mut u32, n: &mut u32| unsafe {
            GetUserPreferredUILanguages(MUI_LANGUAGE_NAME, n, ptr, size) != 0
        };
        if query(null_mut(), &mut len, &mut count) {
            let mut data = vec![0; len as usize];
            if query(data.as_mut_ptr(), &mut len, &mut count) {
                let names = String::from_utf16_lossy(&data);
                return resolve_language("auto", &names.split('\0').collect::<Vec<_>>());
            }
        }
        // If the list changed between calls, fall back to the primary LANGID.
        if unsafe { GetUserDefaultUILanguage() } & 0x3ff == 4 {
            "zh"
        } else {
            "en"
        }
    }

    fn load_choice() -> i32 {
        let mut data = [0u16; 5];
        let mut bytes = size_of_val(&data) as u32;
        let status = unsafe {
            RegGetValueW(
                HKEY_CURRENT_USER,
                KEY,
                VALUE,
                RRF_RT_REG_SZ,
                null_mut(),
                data.as_mut_ptr().cast(),
                &mut bytes,
            )
        };
        if status != ERROR_SUCCESS {
            return AUTO;
        }
        match String::from_utf16_lossy(&data).trim_end_matches('\0') {
            "zh" => ZH,
            "en" => EN,
            _ => AUTO,
        }
    }

    fn setting(id: i32) -> &'static str {
        match id {
            ZH => "zh",
            EN => "en",
            _ => "auto",
        }
    }

    fn save_choice(id: i32) -> bool {
        let value = wide(setting(id));
        unsafe {
            RegSetKeyValueW(
                HKEY_CURRENT_USER,
                KEY,
                VALUE,
                REG_SZ,
                value.as_ptr().cast(),
                size_of_val(value.as_slice()) as u32,
            ) == ERROR_SUCCESS
        }
    }

    // A standard dialog resource in memory. Each item starts on a DWORD boundary.
    // Empty titles are populated synchronously on WM_INITDIALOG.
    #[repr(C, align(4))]
    struct Item {
        header: DLGITEMTEMPLATE,
        class: [u16; 2],
        title: u16,
        extra_bytes: u16,
    }

    fn item(id: i32, class: u16, style: u32, [x, y, cx, cy]: [i16; 4]) -> Item {
        Item {
            header: DLGITEMTEMPLATE {
                style: WS_CHILD | WS_VISIBLE | style,
                dwExtendedStyle: if id == VERSION { WS_EX_CLIENTEDGE } else { 0 },
                x,
                y,
                cx,
                cy,
                id: id as u16,
            },
            class: [0xffff, class],
            title: 0,
            extra_bytes: 0,
        }
    }

    #[repr(C)]
    struct Dialog {
        header: DLGTEMPLATE,
        menu_class_title: [u16; 3],
        point_size: u16,
        font: [u16; 9],
        items: [Item; 10],
    }
    const _: () = assert!(std::mem::offset_of!(Dialog, items) == 44 && size_of::<Item>() == 28);

    fn template() -> Dialog {
        const BUTTON: u16 = 0x80;
        const EDIT: u16 = 0x81;
        const STATIC: u16 = 0x82;
        let radio = BS_AUTORADIOBUTTON as u32;
        // Coordinates are in dialog units, scaled by the dialog manager with the font.
        let items = [
            item(LANGUAGE, BUTTON, BS_GROUPBOX as u32, [10, 8, 276, 40]),
            item(
                AUTO,
                BUTTON,
                WS_GROUP | WS_TABSTOP | radio,
                [21, 24, 115, 14],
            ),
            item(ZH, BUTTON, radio, [141, 24, 59, 14]),
            item(EN, BUTTON, radio, [208, 24, 66, 14]),
            item(
                VERSIONS,
                BUTTON,
                WS_GROUP | BS_GROUPBOX as u32,
                [10, 55, 276, 85],
            ),
            item(LABEL, STATIC, 0, [21, 70, 255, 13]),
            item(
                VERSION,
                EDIT,
                WS_TABSTOP | ES_AUTOHSCROLL as u32,
                [21, 86, 176, 17],
            ),
            item(
                IDOK,
                BUTTON,
                WS_TABSTOP | BS_DEFPUSHBUTTON as u32,
                [203, 85, 72, 19],
            ),
            item(RESULT, STATIC, 0, [21, 111, 254, 24]),
            item(IDCANCEL, BUTTON, WS_TABSTOP, [214, 148, 72, 19]),
        ];
        Dialog {
            header: DLGTEMPLATE {
                style: WS_POPUP
                    | WS_CAPTION
                    | WS_SYSMENU
                    | (DS_SETFONT | DS_CENTER | DS_MODALFRAME) as u32,
                cdit: items.len() as u16,
                cx: 296,
                cy: 176,
                ..Default::default()
            },
            menu_class_title: [0; 3],
            point_size: 10,
            font: (*b"Segoe UI\0").map(u16::from),
            items,
        }
    }

    fn set_text(hwnd: HWND, id: i32, text: &str) {
        unsafe {
            SetDlgItemTextW(hwnd, id, wide(text).as_ptr());
        }
    }

    #[derive(Clone, Copy)]
    struct Language(&'static str);
    impl Language {
        fn text<'a>(self, zh: &'a str, en: &'a str) -> &'a str {
            if self.0 == "zh" { zh } else { en }
        }
    }

    fn compare(hwnd: HWND, lang: Language) {
        let mut data =
            vec![0; unsafe { GetWindowTextLengthW(GetDlgItem(hwnd, VERSION)) } as usize + 1];
        let len = unsafe { GetDlgItemTextW(hwnd, VERSION, data.as_mut_ptr(), data.len() as i32) };
        let remote = String::from_utf16_lossy(&data[..len as usize]);
        let result = if panel_core::trim_version(&remote).is_empty() {
            lang.text("请先输入版本号。", "Enter a version number first.")
        } else if is_newer(&remote, LOCAL) {
            lang.text("输入的版本较新。", "The entered version is newer.")
        } else if is_newer(LOCAL, &remote) {
            lang.text("输入的版本较旧。", "The entered version is older.")
        } else {
            lang.text("两个版本相同。", "Both versions are equivalent.")
        };
        set_text(hwnd, RESULT, result);
    }

    fn select(hwnd: HWND, id: i32, persist: bool) {
        let system = *SYSTEM_LANGUAGE;
        let lang = Language(resolve_language(setting(id), &[system]));
        let title = wide(lang.text("Skypro 设置", "Skypro Settings"));
        unsafe {
            SetWindowLongPtrW(hwnd, GWLP_USERDATA, id as isize);
            CheckRadioButton(hwnd, AUTO, EN, id);
            SetWindowTextW(hwnd, title.as_ptr());
        }
        set_text(hwnd, LANGUAGE, lang.text("界面语言", "Display language"));
        let name = Language(system).text("中文", "English");
        set_text(
            hwnd,
            AUTO,
            &format!("{} ({name})", lang.text("跟随系统", "System")),
        );
        set_text(hwnd, ZH, "中文");
        set_text(hwnd, EN, "English");
        set_text(
            hwnd,
            VERSIONS,
            lang.text("离线版本比较", "Offline version comparison"),
        );
        set_text(
            hwnd,
            LABEL,
            &format!(
                "{} {LOCAL}",
                lang.text(
                    "输入版本号，对比当前版本",
                    "Enter a version to compare with"
                )
            ),
        );
        set_text(hwnd, IDOK, lang.text("比较", "Compare"));
        set_text(hwnd, IDCANCEL, lang.text("关闭", "Close"));
        if unsafe { GetWindowTextLengthW(GetDlgItem(hwnd, RESULT)) } > 0 {
            compare(hwnd, lang);
        }
        if persist && !save_choice(id) {
            let error = wide(lang.text(
                "无法保存语言设置，本次选择仅在关闭前有效。",
                "Unable to save your language. This choice applies only until you close the panel.",
            ));
            unsafe {
                MessageBoxW(hwnd, error.as_ptr(), title.as_ptr(), MB_ICONWARNING);
            }
        }
    }

    unsafe extern "system" fn dialog_proc(hwnd: HWND, msg: u32, wp: WPARAM, _: LPARAM) -> isize {
        match msg {
            WM_INITDIALOG => select(hwnd, load_choice(), false),
            WM_COMMAND => {
                let choice = unsafe { GetWindowLongPtrW(hwnd, GWLP_USERDATA) } as i32;
                match ((wp & 0xffff) as i32, (wp >> 16) as u32) {
                    (id @ AUTO..=EN, BN_CLICKED) if id != choice => select(hwnd, id, true),
                    (VERSION, EN_CHANGE) => set_text(hwnd, RESULT, ""),
                    (IDOK, BN_CLICKED) => compare(
                        hwnd,
                        Language(resolve_language(setting(choice), &[*SYSTEM_LANGUAGE])),
                    ),
                    (IDCANCEL, _) => unsafe {
                        EndDialog(hwnd, 0);
                    },
                    _ => return 0,
                }
            }
            WM_CLOSE => unsafe {
                EndDialog(hwnd, 0);
            },
            _ => return 0,
        }
        1
    }

    pub fn run() -> ExitCode {
        let dialog = template();
        unsafe {
            SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
            // The resource lives for the entire synchronous modal message loop.
            let result = DialogBoxIndirectParamW(
                GetModuleHandleW(null()),
                std::ptr::from_ref(&dialog).cast(),
                null_mut(),
                Some(dialog_proc),
                0,
            );
            if result == -1 {
                let error = std::io::Error::last_os_error();
                let message = wide(&format!(
                    "无法打开设置窗口。\nUnable to open settings.\n{error}"
                ));
                MessageBoxW(null_mut(), message.as_ptr(), w!("Skypro"), MB_ICONERROR);
                return ExitCode::FAILURE;
            }
        }
        ExitCode::SUCCESS
    }
}
