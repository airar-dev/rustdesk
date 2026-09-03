fn main() {
    println!("cargo:rerun-if-env-changed=AIRAR_ROLE");
    #[cfg(windows)]
    {
        use std::io::Write;
        let mut res = winres::WindowsResource::new();
        res.set_icon("../../res/icon.ico")
            .set_language(winapi::um::winnt::MAKELANGID(
                winapi::um::winnt::LANG_ENGLISH,
                winapi::um::winnt::SUBLANG_ENGLISH_US,
            ))
            .set_manifest_file("../../res/manifest.xml");
        // AIRAR managed Admin: brand the single-file installer's version info.
        if std::env::var("AIRAR_ROLE").as_deref() == Ok("admin") {
            res.set("CompanyName", "AIRAR")
                .set("ProductName", "AIRAR Remote Admin")
                .set("FileDescription", "AIRAR Remote Admin Setup")
                .set("OriginalFilename", "AIRAR-Remote-Admin-Setup-x64.exe")
                .set(
                    "LegalCopyright",
                    "Copyright © 2026 AIRAR. Based on RustDesk, licensed under AGPL-3.0.",
                );
        }
        match res.compile() {
            Err(e) => {
                write!(std::io::stderr(), "{}", e).unwrap();
                std::process::exit(1);
            }
            Ok(_) => {}
        }
    }
}
