//! C ABI bindings for Zenith DSP on iOS / Apple platforms.
//!
//! Declared in `include/zenith_dsp.h`. Every entrypoint guards against null
//! pointers and catches panics so unwinding never crosses into Swift/C.

use crate::align::{cross_terms, envelope};
use crate::equalizer::{Equalizer, SLOTS};
use crate::pcm::Accumulator;
use crate::resample::Resampler;
use crate::transition::{TransitionFilter, STATUS_FALLBACK, STATUS_PARKED, STATUS_SHAPED};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::slice;

// ---------------------------------------------------------------------------
// Equalizer (10 trapezoidal state-variable filter slots)
// ---------------------------------------------------------------------------

#[no_mangle]
pub extern "C" fn zenith_eq_create() -> *mut Equalizer {
    Box::into_raw(Box::new(Equalizer::new()))
}

#[no_mangle]
pub unsafe extern "C" fn zenith_eq_destroy(handle: *mut Equalizer) {
    if !handle.is_null() {
        drop(Box::from_raw(handle));
    }
}

#[no_mangle]
pub unsafe extern "C" fn zenith_eq_configure(
    handle: *mut Equalizer,
    sample_rate: i32,
    channels: i32,
    kinds: *const i32,
    freqs: *const f32,
    gains: *const f32,
    qs: *const f32,
    preamp_db: f32,
    balance: f32,
) {
    if handle.is_null()
        || channels < 1
        || sample_rate <= 0
        || kinds.is_null()
        || freqs.is_null()
        || gains.is_null()
        || qs.is_null()
    {
        return;
    }
    let eq = &mut *handle;
    let k: [i32; SLOTS] = match slice::from_raw_parts(kinds, SLOTS).try_into() {
        Ok(v) => v,
        Err(_) => return,
    };
    let f: [f32; SLOTS] = match slice::from_raw_parts(freqs, SLOTS).try_into() {
        Ok(v) => v,
        Err(_) => return,
    };
    let g: [f32; SLOTS] = match slice::from_raw_parts(gains, SLOTS).try_into() {
        Ok(v) => v,
        Err(_) => return,
    };
    let q: [f32; SLOTS] = match slice::from_raw_parts(qs, SLOTS).try_into() {
        Ok(v) => v,
        Err(_) => return,
    };
    let _ = catch_unwind(AssertUnwindSafe(|| {
        eq.configure(sample_rate, channels as usize, &k, &f, &g, &q, preamp_db, balance);
    }));
}

#[no_mangle]
pub unsafe extern "C" fn zenith_eq_flush(
    handle: *mut Equalizer,
    gains: *const f32,
    qs: *const f32,
    preamp_db: f32,
    balance: f32,
) {
    if handle.is_null() || gains.is_null() || qs.is_null() {
        return;
    }
    let eq = &mut *handle;
    let g: [f32; SLOTS] = match slice::from_raw_parts(gains, SLOTS).try_into() {
        Ok(v) => v,
        Err(_) => return,
    };
    let q: [f32; SLOTS] = match slice::from_raw_parts(qs, SLOTS).try_into() {
        Ok(v) => v,
        Err(_) => return,
    };
    let _ = catch_unwind(AssertUnwindSafe(|| eq.flush(&g, &q, preamp_db, balance)));
}

#[no_mangle]
pub unsafe extern "C" fn zenith_eq_process(
    handle: *mut Equalizer,
    samples: *mut f32,
    frames: i32,
    gains: *const f32,
    qs: *const f32,
    preamp_db: f32,
    balance: f32,
) -> bool {
    if handle.is_null() || samples.is_null() || frames <= 0 || gains.is_null() || qs.is_null() {
        return false;
    }
    let eq = &mut *handle;
    let channels = eq.channels();
    if channels == 0 {
        return false;
    }
    let total = match (frames as usize).checked_mul(channels) {
        Some(t) if t > 0 => t,
        _ => return false,
    };
    let g: [f32; SLOTS] = match slice::from_raw_parts(gains, SLOTS).try_into() {
        Ok(v) => v,
        Err(_) => return false,
    };
    let q: [f32; SLOTS] = match slice::from_raw_parts(qs, SLOTS).try_into() {
        Ok(v) => v,
        Err(_) => return false,
    };
    let buf = slice::from_raw_parts_mut(samples, total);
    catch_unwind(AssertUnwindSafe(|| {
        eq.process(buf, frames as usize, &g, &q, preamp_db, balance)
    }))
    .unwrap_or(false)
}

// ---------------------------------------------------------------------------
// Transition Filter (24 dB/oct Butterworth LP + HP)
// ---------------------------------------------------------------------------

#[no_mangle]
pub extern "C" fn zenith_transition_create() -> *mut TransitionFilter {
    Box::into_raw(Box::new(TransitionFilter::new()))
}

#[no_mangle]
pub unsafe extern "C" fn zenith_transition_destroy(handle: *mut TransitionFilter) {
    if !handle.is_null() {
        drop(Box::from_raw(handle));
    }
}

#[no_mangle]
pub unsafe extern "C" fn zenith_transition_configure(
    handle: *mut TransitionFilter,
    sample_rate: i32,
    channels: i32,
    low_hz: f32,
    high_hz: f32,
) {
    if handle.is_null() || channels < 1 || sample_rate <= 0 {
        return;
    }
    let filter = &mut *handle;
    let _ = catch_unwind(AssertUnwindSafe(|| {
        filter.configure(sample_rate, channels as usize, low_hz, high_hz);
    }));
}

#[no_mangle]
pub unsafe extern "C" fn zenith_transition_flush(
    handle: *mut TransitionFilter,
    low_hz: f32,
    high_hz: f32,
) {
    if handle.is_null() {
        return;
    }
    let filter = &mut *handle;
    let _ = catch_unwind(AssertUnwindSafe(|| filter.flush(low_hz, high_hz)));
}

#[no_mangle]
pub unsafe extern "C" fn zenith_transition_process(
    handle: *mut TransitionFilter,
    samples: *mut f32,
    frames: i32,
    low_hz: f32,
    high_hz: f32,
) -> i32 {
    if handle.is_null() || samples.is_null() || frames <= 0 {
        return STATUS_FALLBACK;
    }
    let filter = &mut *handle;
    if filter.channels < 1 || filter.sample_rate <= 0 {
        return STATUS_FALLBACK;
    }
    if filter.settle_if_parked(low_hz, high_hz) {
        return STATUS_PARKED;
    }
    let total = match (frames as usize).checked_mul(filter.channels) {
        Some(t) => t,
        None => return STATUS_FALLBACK,
    };
    let buf = slice::from_raw_parts_mut(samples, total);
    let ok = catch_unwind(AssertUnwindSafe(|| {
        filter.process(buf, frames as usize, low_hz, high_hz);
    }))
    .is_ok();
    if ok {
        STATUS_SHAPED
    } else {
        STATUS_FALLBACK
    }
}

// ---------------------------------------------------------------------------
// Polyphase Windowed-Sinc Resampler
// ---------------------------------------------------------------------------

#[no_mangle]
pub unsafe extern "C" fn zenith_resampler_create(
    table: *const f64,
    table_len: usize,
    taps: i32,
    up: i32,
    down: i32,
    half_taps: i32,
    channels: i32,
    headroom: f64,
) -> *mut Resampler {
    if table.is_null() || table_len == 0 {
        return std::ptr::null_mut();
    }
    let table_vec = slice::from_raw_parts(table, table_len).to_vec();
    let made = catch_unwind(AssertUnwindSafe(|| {
        Resampler::new(table_vec, taps, up, down, half_taps, channels, headroom)
    }))
    .ok()
    .flatten();
    match made {
        Some(r) => Box::into_raw(Box::new(r)),
        None => std::ptr::null_mut(),
    }
}

#[no_mangle]
pub unsafe extern "C" fn zenith_resampler_destroy(handle: *mut Resampler) {
    if !handle.is_null() {
        drop(Box::from_raw(handle));
    }
}

#[no_mangle]
pub unsafe extern "C" fn zenith_resampler_reset(handle: *mut Resampler) {
    if !handle.is_null() {
        let r = &mut *handle;
        let _ = catch_unwind(AssertUnwindSafe(|| r.reset()));
    }
}

/// Returns `(consumed << 32) | produced`, or `-1` on failure.
#[no_mangle]
pub unsafe extern "C" fn zenith_resampler_process(
    handle: *mut Resampler,
    input: *const f64,
    in_frames: i32,
    out: *mut f64,
    max_out: i32,
) -> i64 {
    if handle.is_null() || input.is_null() || out.is_null() || in_frames < 0 || max_out < 0 {
        return -1;
    }
    let r = &mut *handle;
    let in_len = (in_frames as usize).saturating_mul(r.channels);
    let out_len = (max_out as usize).saturating_mul(r.channels);
    let in_slice = slice::from_raw_parts(input, in_len);
    let out_slice = slice::from_raw_parts_mut(out, out_len);
    match catch_unwind(AssertUnwindSafe(|| {
        r.process(in_slice, in_frames as usize, out_slice, max_out as usize)
    })) {
        Ok((consumed, produced)) => ((consumed as i64) << 32) | (produced as i64),
        Err(_) => -1,
    }
}

#[no_mangle]
pub unsafe extern "C" fn zenith_resampler_drain(
    handle: *mut Resampler,
    out: *mut f64,
    max_out: i32,
) -> i32 {
    if handle.is_null() || out.is_null() || max_out < 0 {
        return -1;
    }
    let r = &mut *handle;
    let out_len = (max_out as usize).saturating_mul(r.channels);
    let out_slice = slice::from_raw_parts_mut(out, out_len);
    match catch_unwind(AssertUnwindSafe(|| r.drain(out_slice, max_out as usize))) {
        Ok(produced) => produced as i32,
        Err(_) => -1,
    }
}

#[no_mangle]
pub unsafe extern "C" fn zenith_resampler_drained(handle: *const Resampler) -> bool {
    if handle.is_null() {
        return true;
    }
    (&*handle).drained()
}

// ---------------------------------------------------------------------------
// PCM Reduction (i16 LE interleaved -> Float32 mono / planar stereo)
// ---------------------------------------------------------------------------

#[no_mangle]
pub extern "C" fn zenith_pcm_create(stereo: bool) -> *mut Accumulator {
    Box::into_raw(Box::new(Accumulator::new(stereo)))
}

#[no_mangle]
pub unsafe extern "C" fn zenith_pcm_destroy(handle: *mut Accumulator) {
    if !handle.is_null() {
        drop(Box::from_raw(handle));
    }
}

#[no_mangle]
pub unsafe extern "C" fn zenith_pcm_append(
    handle: *mut Accumulator,
    bytes: *const u8,
    size: usize,
    channels: i32,
) -> bool {
    if handle.is_null() || bytes.is_null() || channels < 1 {
        return false;
    }
    let acc = &mut *handle;
    let data = slice::from_raw_parts(bytes, size);
    catch_unwind(AssertUnwindSafe(|| acc.append(data, channels as usize))).is_ok()
}

#[no_mangle]
pub unsafe extern "C" fn zenith_pcm_plane_len(handle: *const Accumulator, plane: i32) -> usize {
    if handle.is_null() {
        return 0;
    }
    let acc = &*handle;
    match plane {
        0 => acc.first.len(),
        1 if acc.stereo => acc.second.len(),
        _ => 0,
    }
}

#[no_mangle]
pub unsafe extern "C" fn zenith_pcm_take_plane(
    handle: *mut Accumulator,
    plane: i32,
    out: *mut f32,
    capacity: usize,
) -> usize {
    if handle.is_null() || out.is_null() {
        return 0;
    }
    let acc = &mut *handle;
    let src = match plane {
        0 => &mut acc.first,
        1 if acc.stereo => &mut acc.second,
        _ => return 0,
    };
    let count = src.len().min(capacity);
    let dst = slice::from_raw_parts_mut(out, count);
    dst.copy_from_slice(&src[..count]);
    src.clear();
    count
}

// ---------------------------------------------------------------------------
// Version Alignment (RMS Envelope & FFT Cross-Terms)
// ---------------------------------------------------------------------------

#[no_mangle]
pub unsafe extern "C" fn zenith_align_envelope_len(sample_len: usize, hop: i32, win: i32) -> usize {
    if hop <= 0 || win < hop {
        return 0;
    }
    sample_len.saturating_sub(win as usize) / (hop as usize)
}

#[no_mangle]
pub unsafe extern "C" fn zenith_align_envelope(
    samples: *const f32,
    sample_len: usize,
    hop: i32,
    win: i32,
    out: *mut f32,
    out_capacity: usize,
) -> usize {
    if samples.is_null() || out.is_null() || hop <= 0 || win < hop {
        return 0;
    }
    let input = slice::from_raw_parts(samples, sample_len);
    let result = match catch_unwind(|| envelope(input, hop as usize, win as usize)) {
        Ok(r) => r,
        Err(_) => return 0,
    };
    let count = result.len().min(out_capacity);
    slice::from_raw_parts_mut(out, count).copy_from_slice(&result[..count]);
    count
}

#[no_mangle]
pub unsafe extern "C" fn zenith_align_cross_terms(
    source: *const f32,
    source_len: usize,
    target: *const f32,
    target_len: usize,
    out: *mut f64,
    out_capacity: usize,
) -> usize {
    if source.is_null() || target.is_null() || out.is_null() || source_len == 0 || target_len == 0 {
        return 0;
    }
    let src = slice::from_raw_parts(source, source_len);
    let tgt = slice::from_raw_parts(target, target_len);
    let result = match catch_unwind(|| cross_terms(src, tgt)) {
        Ok(Some(r)) => r,
        _ => return 0,
    };
    let count = result.len().min(out_capacity);
    slice::from_raw_parts_mut(out, count).copy_from_slice(&result[..count]);
    count
}

#[cfg(test)]
mod tests {
    use super::*;

    const KINDS: [i32; SLOTS] = [1, 0, 0, 0, 0, 0, 2, 1, 0, 2];
    const FREQS: [f32; SLOTS] = [
        60.0, 150.0, 400.0, 1000.0, 2500.0, 6000.0, 14000.0, 250.0, 1000.0, 4000.0,
    ];

    #[test]
    fn ffi_equalizer_roundtrip_and_bypass() {
        unsafe {
            let eq = zenith_eq_create();
            assert!(!eq.is_null());
            let mut gains = [0.0f32; SLOTS];
            let qs = [1.0f32; SLOTS];
            zenith_eq_configure(eq, 48_000, 2, KINDS.as_ptr(), FREQS.as_ptr(), gains.as_ptr(), qs.as_ptr(), 0.0, 0.0);

            let mut samples = vec![0.1f32; 512];
            let untouched = samples.clone();
            assert!(!zenith_eq_process(eq, samples.as_mut_ptr(), 256, gains.as_ptr(), qs.as_ptr(), 0.0, 0.0));
            assert_eq!(samples, untouched);

            gains[3] = 6.0;
            for f in 0..256 {
                let s = 0.2 * (2.0 * std::f32::consts::PI * 1000.0 * f as f32 / 48_000.0).sin();
                samples[f * 2] = s;
                samples[f * 2 + 1] = s;
            }
            let before = samples.clone();
            assert!(zenith_eq_process(eq, samples.as_mut_ptr(), 256, gains.as_ptr(), qs.as_ptr(), -3.0, 0.0));
            assert_ne!(samples, before);

            zenith_eq_flush(eq, gains.as_ptr(), qs.as_ptr(), 0.0, 0.0);
            zenith_eq_destroy(eq);
        }
    }

    #[test]
    fn ffi_transition_filter_lifecycle() {
        unsafe {
            let f = zenith_transition_create();
            assert!(!f.is_null());
            zenith_transition_configure(f, 48_000, 2, 20_000.0, 20.0);
            let mut buf = vec![0.25f32; 512];
            assert_eq!(zenith_transition_process(f, buf.as_mut_ptr(), 256, 20_000.0, 20.0), STATUS_PARKED);
            assert_eq!(zenith_transition_process(f, buf.as_mut_ptr(), 256, 500.0, 20.0), STATUS_SHAPED);
            zenith_transition_flush(f, 20_000.0, 20.0);
            zenith_transition_destroy(f);
        }
    }

    #[test]
    fn ffi_resampler_and_pcm_and_align() {
        unsafe {
            let table = [0.0f64, 1.0, 0.0, 0.0];
            let r = zenith_resampler_create(table.as_ptr(), table.len(), 4, 1, 1, 2, 1, 1.0);
            assert!(!r.is_null());
            let input = [1.0f64, 2.0, 3.0, 4.0];
            let mut out = [0.0f64; 8];
            let packed = zenith_resampler_process(r, input.as_ptr(), 4, out.as_mut_ptr(), 8);
            assert_eq!(packed >> 32, 4);
            assert_eq!(packed & 0xFFFF_FFFF, 2);
            let drained = zenith_resampler_drain(r, out.as_mut_ptr(), 8);
            assert_eq!(drained, 2);
            assert!(zenith_resampler_drained(r));
            zenith_resampler_destroy(r);

            let pcm = zenith_pcm_create(true);
            let raw: Vec<u8> = [16384i16, -16384i16].iter().flat_map(|s| s.to_le_bytes()).collect();
            assert!(zenith_pcm_append(pcm, raw.as_ptr(), raw.len(), 2));
            assert_eq!(zenith_pcm_plane_len(pcm, 0), 1);
            let mut l = [0.0f32; 1];
            let mut rr = [0.0f32; 1];
            assert_eq!(zenith_pcm_take_plane(pcm, 0, l.as_mut_ptr(), 1), 1);
            assert_eq!(zenith_pcm_take_plane(pcm, 1, rr.as_mut_ptr(), 1), 1);
            assert!((l[0] - 0.5).abs() < 1e-6);
            assert!((rr[0] + 0.5).abs() < 1e-6);
            zenith_pcm_destroy(pcm);

            let sig = vec![0.5f32; 64];
            let env_len = zenith_align_envelope_len(sig.len(), 8, 16);
            assert_eq!(env_len, 6);
            let mut env_out = vec![0.0f32; env_len];
            assert_eq!(zenith_align_envelope(sig.as_ptr(), sig.len(), 8, 16, env_out.as_mut_ptr(), env_len), 6);
            assert!((env_out[0] - 0.5).abs() < 1e-5);

            let a = [0.0f32, 1.0, 0.0, 0.0];
            let b = [0.0f32, 0.0, 1.0, 0.0];
            let mut xcorr = vec![0.0f64; a.len() + b.len() - 1];
            let n = zenith_align_cross_terms(a.as_ptr(), a.len(), b.as_ptr(), b.len(), xcorr.as_mut_ptr(), xcorr.len());
            assert_eq!(n, 7);
            // lag = +1 corresponds to index (1 + a.len() - 1) = 4
            assert!((xcorr[4] - 1.0).abs() < 1e-6);
        }
    }
}
