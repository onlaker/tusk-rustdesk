// Tuskdesk overlay patch for rustdesk-org/rust-webm (webm-sys).
// Upstream unconditionally passes GCC flags that MSVC cl.exe rejects (D9002 / exit 2).
// Keep GCC flags for gcc/clang; skip them on MSVC cl so dylib_virtual_display can stay on cl.
fn main() {
    println!("cargo:rerun-if-changed=ffi.cpp");
    let files = &[
        "libwebm/mkvmuxer/mkvmuxer.cc",
        "libwebm/mkvmuxer/mkvwriter.cc",
        "libwebm/mkvmuxer/mkvmuxerutil.cc",
        "libwebm/mkvparser/mkvparser.cc",
        "libwebm/mkvparser/mkvreader.cc",
        "ffi.cpp",
    ];
    let mut c = cc::Build::new();
    c.cpp(true);
    c.warnings(false);
    let compiler = c.get_compiler();
    // clang-cl reports both is_like_msvc and is_like_clang; plain cl.exe is msvc-only.
    let plain_msvc = compiler.is_like_msvc() && !compiler.is_like_clang();
    if plain_msvc {
        // Optional MSVC equivalents; do not pass -f* / -std=gnu++* to cl.exe.
        c.flag_if_supported("/GR-");
        c.flag_if_supported("/EHs-c-");
    } else {
        c.flag("-fno-rtti");
        c.flag("-std=gnu++11");
        c.flag("-fno-exceptions");
    }
    c.include("libwebm");
    for &f in files.iter() {
        c.file(f);
    }
    c.compile("libwebmadapter.a");
}
