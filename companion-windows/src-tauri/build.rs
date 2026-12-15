fn main() {
    // Forward prebuilt/dynamic transcribe.cpp DLLs into target profile root so both `cargo test` and
    // launched `VibeRemote.exe` resolve `transcribe.dll` + `ggml-vulkan.dll` + CPU backends directly.
    if let Ok(runtime_dir) = std::env::var("DEP_TRANSCRIBE_CPP_RUNTIME_DIR") {
        let src = std::path::PathBuf::from(&runtime_dir);
        println!("cargo:rerun-if-changed={}", src.display());
        if let Ok(out_dir) = std::env::var("OUT_DIR") {
            if let Some(profile_dir) = std::path::Path::new(&out_dir)
                .ancestors()
                .find(|p| p.file_name().and_then(|n| n.to_str()) == Some("build"))
                .and_then(|p| p.parent())
            {
                if let Ok(entries) = std::fs::read_dir(&src) {
                    for entry in entries.flatten() {
                        let p = entry.path();
                        if p.extension().and_then(|e| e.to_str()) == Some("dll") {
                            if let Some(name) = p.file_name() {
                                let _ = std::fs::copy(&p, profile_dir.join(name));
                                let _ = std::fs::copy(&p, profile_dir.join("deps").join(name));
                            }
                        }
                    }
                }
            }
        }
    }
    tauri_build::build()
}
