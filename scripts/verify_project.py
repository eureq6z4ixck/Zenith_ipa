#!/usr/bin/env python3
"""
Static & Cross-Language Integrity Verifier for Zenith iOS.
Checks:
  1. Package.swift & project.yml paths exist on disk.
  2. All .swift and .metal files are valid UTF-8 (no BOM), balanced braces/parens,
     contain no unfinished TODO/FIXME/fatalError placeholders.
  3. iOS 26 Liquid Glass APIs (.glassEffect / GlassEffectContainer) are properly
     guarded by #if compiler(>=6.2) and #available(iOS 26.0, *).
  4. Every C FFI symbol in native/zenith_dsp/include/zenith_dsp.h exists in
     native/zenith_dsp/src/ffi.rs, and every symbol in zenith_native_bridge.h
     exists in zenith_native_bridge.cpp.
  5. Every local #include inside native C++ sources resolves inside configured
     header search paths.
  6. YAML manifests (project.yml and .github/workflows/build-ipa.yml) contain all
     required keys and valid structure.
"""

import os
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ERRORS: list[str] = []


def err(msg: str) -> None:
    ERRORS.append(msg)
    print(f"[FAIL] {msg}")


def ok(msg: str) -> None:
    print(f"[PASS] {msg}")


def check_required_paths() -> None:
    required = [
        "Package.swift",
        "project.yml",
        "README.md",
        "LICENSE",
        ".github/workflows/build-ipa.yml",
        "scripts/build_rust_ios.sh",
        "scripts/package_unsigned_ipa.sh",
        "native/zenith_dsp/Cargo.toml",
        "native/zenith_dsp/src/lib.rs",
        "native/zenith_dsp/src/ffi.rs",
        "native/zenith_dsp/include/zenith_dsp.h",
        "native/zenith_dsp/include/module.modulemap",
        "native/ios_bridge/include/zenith_native_bridge.h",
        "native/ios_bridge/zenith_native_bridge.cpp",
        "native/analyzer/audio_analysis.cpp",
        "native/analyzer/mel_spectrogram.cpp",
        "native/analyzer/resampler.cpp",
        "native/analyzer/tempo_analysis.cpp",
        "native/analyzer/vocal_spectrogram.cpp",
        "native/loopmix/loop_mix_renderer.cpp",
        "Sources/ZenithCore",
        "Sources/ZenithInnerTube",
        "Sources/ZenithLyrics",
        "Sources/ZenithAudioEngine",
        "Sources/ZenithUI",
        "Sources/ZenithUI/Shaders/RocklyFlow.metal",
        "ZenithApp/ZenithApp.swift",
        "ZenithApp/Info.plist",
        "Tests/ZenithCoreTests",
        "Tests/ZenithInnerTubeTests",
        "Tests/ZenithLyricsTests",
        "Tests/ZenithAudioEngineTests",
    ]
    missing = [p for p in required if not (ROOT / p).exists()]
    if missing:
        for m in missing:
            err(f"Missing required path: {m}")
    else:
        ok(f"All {len(required)} required project paths exist")


def strip_comments_and_strings(code: str) -> str:
    """Removes // line comments, /* */ block comments, and quoted strings for balance check."""
    out = []
    i = 0
    n = len(code)
    while i < n:
        c = code[i]
        nxt = code[i + 1] if i + 1 < n else ""
        if c == "/" and nxt == "/":
            while i < n and code[i] != "\n":
                i += 1
        elif c == "/" and nxt == "*":
            i += 2
            while i + 1 < n and not (code[i] == "*" and code[i + 1] == "/"):
                i += 1
            i += 2
        elif c == '"' and code[i:i + 3] == '"""':
            i += 3
            while i + 2 < n and code[i:i + 3] != '"""':
                i += 1
            i += 3
        elif c == '"':
            i += 1
            while i < n and code[i] != '"':
                if code[i] == "\\":
                    i += 1
                elif code[i] == "(" and i > 0 and code[i - 1] == "\\":
                    pass
                i += 1
            i += 1
        else:
            out.append(c)
            i += 1
    return "".join(out)


def check_swift_and_metal_files() -> None:
    files = list((ROOT / "Sources").rglob("*.swift"))
    files += list((ROOT / "Sources").rglob("*.metal"))
    files += list((ROOT / "ZenithApp").rglob("*.swift"))
    files += list((ROOT / "Tests").rglob("*.swift"))

    bad_placeholders = [r"\bTODO\b", r"\bFIXME\b", r'fatalError\(\s*"Not implemented"']
    for path in files:
        rel = path.relative_to(ROOT)
        raw = path.read_bytes()
        if raw.startswith(b"\xef\xbb\xbf"):
            err(f"{rel}: contains UTF-8 BOM")
            continue
        try:
            text = raw.decode("utf-8")
        except UnicodeDecodeError as exc:
            err(f"{rel}: invalid UTF-8 ({exc})")
            continue

        for pat in bad_placeholders:
            if re.search(pat, text):
                err(f"{rel}: contains unfinished placeholder matching {pat}")

        cleaned = strip_comments_and_strings(text)
        brace_delta = cleaned.count("{") - cleaned.count("}")
        paren_delta = cleaned.count("(") - cleaned.count(")")
        if brace_delta != 0:
            err(f"{rel}: unbalanced curly braces (delta={brace_delta})")
        if paren_delta != 0:
            err(f"{rel}: unbalanced parentheses (delta={paren_delta})")

        # Ensure iOS 26 Liquid Glass APIs are guarded for Xcode 16/26 dual-SDK CI safety
        if ".glassEffect(" in text or "GlassEffectContainer(" in text:
            has_guard = (
                "#available(iOS 26.0" in text
                and ("#if ZENITH_IOS26_SDK" in text or "#if compiler(>=6.2)" in text)
            )
            if not has_guard:
                err(f"{rel}: uses iOS 26 Liquid Glass API without ZENITH_IOS26_SDK/compiler(>=6.2) + #available(iOS 26.0) guard")

        # Ensure iOS-only SwiftUI modifiers are guarded by #if os(iOS)
        ios_only_mods = [".navigationBarHidden(", ".textInputAutocapitalization(", ".topBarLeading", "EditButton()"]
        for mod in ios_only_mods:
            if mod in text and "#if os(iOS)" not in text:
                err(f"{rel}: uses iOS-only modifier {mod} without #if os(iOS) guard")

    ok(f"Validated {len(files)} Swift & Metal source files (UTF-8, balance, guards, no placeholders)")


def check_ffi_symbols() -> None:
    # Rust DSP header vs src/ffi.rs
    h_text = (ROOT / "native/zenith_dsp/include/zenith_dsp.h").read_text(encoding="utf-8")
    rs_text = (ROOT / "native/zenith_dsp/src/ffi.rs").read_text(encoding="utf-8")
    rust_fns = sorted(set(re.findall(r"\b(zenith_[a-z0-9_]+)\s*\(", h_text)))
    for sym in rust_fns:
        if not re.search(rf"pub\s+(?:unsafe\s+)?extern\s+\"C\"\s+fn\s+{sym}\b", rs_text):
            err(f"Rust FFI symbol missing in src/ffi.rs: {sym}")
    ok(f"Verified {len(rust_fns)} Rust C-FFI symbols match zenith_dsp.h <-> src/ffi.rs")

    # C++ bridge header vs .cpp
    ch_text = (ROOT / "native/ios_bridge/include/zenith_native_bridge.h").read_text(encoding="utf-8")
    cpp_text = (ROOT / "native/ios_bridge/zenith_native_bridge.cpp").read_text(encoding="utf-8")
    cpp_fns = sorted(set(re.findall(r"\b(zenith_[a-z0-9_]+)\s*\(", ch_text)))
    for sym in cpp_fns:
        if not re.search(rf"\b{sym}\s*\(", cpp_text):
            err(f"C++ bridge symbol missing in zenith_native_bridge.cpp: {sym}")
    ok(f"Verified {len(cpp_fns)} C++ bridge symbols match zenith_native_bridge.h <-> .cpp")


def check_cpp_includes() -> None:
    search_dirs = [
        ROOT / "native",
        ROOT / "native/analyzer",
        ROOT / "native/loopmix",
        ROOT / "native/ios_bridge/include",
        ROOT / "native/third_party",
        ROOT / "native/third_party/signalsmith-linear",
    ]
    cpp_files = list((ROOT / "native/analyzer").glob("*.cpp"))
    cpp_files += list((ROOT / "native/loopmix").glob("*.cpp"))
    cpp_files += list((ROOT / "native/ios_bridge").glob("*.cpp"))
    unresolved = 0
    for cpp in cpp_files:
        text = cpp.read_text(encoding="utf-8", errors="replace")
        for inc in re.findall(r'#include\s+"([^"]+)"', text):
            found = (cpp.parent / inc).exists() or any((d / inc).exists() for d in search_dirs)
            if not found:
                err(f"{cpp.relative_to(ROOT)}: unresolved #include \"{inc}\"")
                unresolved += 1
    if unresolved == 0:
        ok(f"All local #includes resolved across {len(cpp_files)} C++ source files")


def check_plist_and_yaml() -> None:
    plist_path = ROOT / "ZenithApp/Info.plist"
    try:
        ET.parse(plist_path)
        plist_text = plist_path.read_text(encoding="utf-8")
        for key in ["UIBackgroundModes", "audio", "CFBundleIdentifier"]:
            if key not in plist_text:
                err(f"Info.plist missing expected key/value: {key}")
        ok("Info.plist is valid XML with background audio enabled")
    except ET.ParseError as exc:
        err(f"Info.plist XML parse error: {exc}")

    proj_text = (ROOT / "project.yml").read_text(encoding="utf-8")
    for k in ["name: Zenith", "CODE_SIGNING_ALLOWED: NO", "ZenithAudioEngine", "ZenithUI"]:
        if k not in proj_text:
            err(f"project.yml missing required token: {k}")

    wf_text = (ROOT / ".github/workflows/build-ipa.yml").read_text(encoding="utf-8")
    for k in ["macos-latest", "build_rust_ios.sh", "xcodegen generate", "package_unsigned_ipa.sh", "Zenith-iOS-unsigned.ipa"]:
        if k not in wf_text:
            err(f"build-ipa.yml missing required step/token: {k}")

    try:
        import yaml  # type: ignore
        yaml.safe_load(proj_text)
        yaml.safe_load(wf_text)
        ok("project.yml and build-ipa.yml parsed cleanly via PyYAML")
    except ImportError:
        ok("project.yml and build-ipa.yml passed token checks (PyYAML not installed)")
    except Exception as exc:
        err(f"YAML parse error: {exc}")


def main() -> None:
    check_required_paths()
    check_swift_and_metal_files()
    check_ffi_symbols()
    check_cpp_includes()
    check_plist_and_yaml()

    if ERRORS:
        print(f"\nVERIFICATION FAILED with {len(ERRORS)} error(s).")
        sys.exit(1)
    print("\nALL VERIFICATION CHECKS PASSED")


if __name__ == "__main__":
    main()
