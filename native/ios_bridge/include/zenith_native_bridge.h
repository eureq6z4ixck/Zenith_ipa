#ifndef ZENITH_NATIVE_BRIDGE_H
#define ZENITH_NATIVE_BRIDGE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct ZenithAnalysisSummary {
    double duration;
    double bpm;
    double beat_interval;
    double first_beat;
    double beat_confidence;
    char key[16];
    double key_confidence;
    double audible_start_time;
    double pickup_time;
    double pickup_confidence;
    double mix_in_time;
    double mix_in_confidence;
    double intro_end_time;
    double outro_start_time;
    double content_end_time;
    double mix_out_time;
    double loudness_lufs;
    double peak_dbfs;
    double dynamic_range_db;
    double vocal_probability;
    size_t beat_count;
    size_t downbeat_count;
    double chroma[12];
} ZenithAnalysisSummary;

typedef struct ZenithLoopMixHandle ZenithLoopMixHandle;

/**
 * Runs whole-track DSP analysis on contiguous mono Float32 PCM (typically 11,025 Hz).
 * Optionally fills `out_beats` (up to `max_beats`) and `out_downbeats` (up to `max_downbeats`).
 * Returns true on success.
 */
bool zenith_analyze_track(
    const float *mono_samples,
    size_t sample_count,
    double sample_rate,
    ZenithAnalysisSummary *out_summary,
    double *out_beats,
    size_t max_beats,
    double *out_downbeats,
    size_t max_downbeats
);

/* LoopMix Renderer (Signalsmith Stretch dual-deck beat-matched renderer) */
ZenithLoopMixHandle *zenith_loopmix_create(int32_t sample_rate);
void zenith_loopmix_destroy(ZenithLoopMixHandle *handle);

bool zenith_loopmix_configure_deck(
    ZenithLoopMixHandle *handle,
    int32_t deck_index,
    const float *left_samples,
    const float *right_samples,
    size_t sample_count,
    double region_start,
    int64_t loop_start,
    int64_t loop_end,
    double release_at,
    const double *knot_times,
    const double *knot_positions,
    size_t knot_count,
    bool run_on,
    double stop_at,
    double preroll,
    float level
);

void zenith_loopmix_set_deck_envelope(
    ZenithLoopMixHandle *handle,
    int32_t deck_index,
    int32_t envelope_kind, /* 0 = gain, 1 = lowDb, 2 = highPassHz */
    const double *times,
    const float *values,
    size_t count,
    bool exponential
);

bool zenith_loopmix_prepare(ZenithLoopMixHandle *handle);
int64_t zenith_loopmix_first_frame(const ZenithLoopMixHandle *handle);
void zenith_loopmix_render(
    ZenithLoopMixHandle *handle,
    int64_t frame,
    float *interleaved_stereo_out,
    int32_t frames
);
double zenith_loopmix_deck_heard(const ZenithLoopMixHandle *handle, int32_t deck_index);

#ifdef __cplusplus
}
#endif

#endif /* ZENITH_NATIVE_BRIDGE_H */
