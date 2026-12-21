# Zenith for iOS (`.ipa`)

Native **Swift 6 + SwiftUI** port of [rezapranata089-bit/Zenith](https://github.com/rezapranata089-bit/Zenith) — a YouTube Music client with an Apple Music–inspired interface, **iOS 26 Native Liquid Glass**, **Dual-Path Dolby Atmos (`ec-3` JOC) Spatial Audio**, **Hi-Res Lossless FLAC/ALAC**, **Word-Synced LiquidFlow Lyrics**, and the original **Rust + C++ DSP/Automix** engines.

## Highlights

- **iOS 26 Native Liquid Glass UI** (with graceful material fallback on iOS 18 SDK): floating 4-tab pill (`Home`, `New`, `Together`, `Library`), detached morphing `Search` capsule, unified Mini-to-Full Player transition, and Rockly Flow `MeshGradient` + Metal shader backdrop.
- **Dual-Path Audio Engine (`SmartAudioRouter`)**:
  - **Path A — Dolby Atmos Passthrough (`AtmosAudioPlayer`)**: Detects `ec-3` JOC / Spatial Atmos streams and plays them directly via `AVQueuePlayer` + `setSupportsMultichannelContent(true)` + `.monoStereoAndMultichannel` so AirPods Dynamic Head Tracking and Spatial Audio stay 100% intact.
  - **Path B — Stereo / Hi-Res PCM DSP (`DualDeckPCMPlayer`)**: Dual-deck `AVAudioEngine` with 0–12s equal-power crossfade, native USB DAC sample rate matching, **Rust `zenith_dsp`** 10-slot SVF Equalizer & 24 dB/oct Butterworth transition filter, and **C++ `analyzer` + `loopmix`** (Signalsmith Stretch) beat-matched Automix.
- **Hybrid YouTube Music Engine**: Direct Swift InnerTube API (`URLSession`) + on-device `JavaScriptCore` (`JSContext`) signature/`n`-parameter decipher + optional remote cipher fallback + pluggable external modules for Dolby Atmos / Hi-Res FLAC.
- **12-Provider Synced Lyrics**: Word-by-word Enhanced LRC & Apple Music TTML parsing, on-device `CFStringTransform` Romanization, and optional AI translation (Gemini / Groq / OpenRouter).
- **Offline & Integrations**: Background downloads, Apple Catalogue album metadata enrichment (`℗` footer), Keychain-backed Google `WKWebView` sign-in, Spotify playlist import, and Listen Together WebSocket sync.

---

## วิธีสร้างไฟล์ `.ipa` บน GitHub Actions (ไม่ต้องมีเครื่อง Mac)

1. สร้าง Repository ใหม่บน GitHub (เช่น `Zenith-iOS`)
2. Push โฟลเดอร์นี้ขึ้น branch `main`:
   ```powershell
   git remote add origin https://github.com/<USERNAME>/Zenith-iOS.git
   git push -u origin main
   ```
3. เปิดแท็บ **Actions** บน GitHub → เลือก workflow **Build Zenith iOS (.ipa)**
4. เมื่อ Build เสร็จ ดาวน์โหลดไฟล์ **`Zenith-iOS-unsigned-ipa`** (`Zenith-iOS-unsigned.ipa`)
5. นำไฟล์ `.ipa` ไปติดตั้งลง iPhone ผ่าน **SideStore**, **AltStore**, **LiveContainer**, หรือ **ESign**

## License

- Core application & `native/loopmix/`: **GPL-3.0-or-later** (see [LICENSE](LICENSE))
- `native/analyzer/`: **AGPL-3.0-or-later** (adapted from Orchard / Zenith)
- `native/third_party/signalsmith-*`: **MIT**
