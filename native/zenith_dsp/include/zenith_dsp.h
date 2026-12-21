#ifndef ZENITH_DSP_H
#define ZENITH_DSP_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define ZENITH_EQ_SLOTS 10
#define ZENITH_TRANSITION_FALLBACK 0
#define ZENITH_TRANSITION_PARKED 1
#define ZENITH_TRANSITION_SHAPED 2

typedef struct ZenithEqualizerHandle ZenithEqualizerHandle;
typedef struct ZenithTransitionFilterHandle ZenithTransitionFilterHandle;
typedef struct ZenithResamplerHandle ZenithResamplerHandle;
typedef struct ZenithPcmAccumulatorHandle ZenithPcmAccumulatorHandle;

/* Equalizer (10 trapezoidal state-variable sections) */
ZenithEqualizerHandle *zenith_eq_create(void);
void zenith_eq_destroy(ZenithEqualizerHandle *handle);
void zenith_eq_configure(
    ZenithEqualizerHandle *handle,
    int32_t sample_rate,
    int32_t channels,
    const int32_t *kinds,
    const float *freqs,
    const float *gains,
    const float *qs,
    float preamp_db,
    float balance
);
void zenith_eq_flush(
    ZenithEqualizerHandle *handle,
    const float *gains,
    const float *qs,
    float preamp_db,
    float balance
);
bool zenith_eq_process(
    ZenithEqualizerHandle *handle,
    float *samples,
    int32_t frames,
    const float *gains,
    const float *qs,
    float preamp_db,
    float balance
);

/* Transition Filter (24 dB/oct Butterworth LP + HP) */
ZenithTransitionFilterHandle *zenith_transition_create(void);
void zenith_transition_destroy(ZenithTransitionFilterHandle *handle);
void zenith_transition_configure(
    ZenithTransitionFilterHandle *handle,
    int32_t sample_rate,
    int32_t channels,
    float low_hz,
    float high_hz
);
void zenith_transition_flush(
    ZenithTransitionFilterHandle *handle,
    float low_hz,
    float high_hz
);
int32_t zenith_transition_process(
    ZenithTransitionFilterHandle *handle,
    float *samples,
    int32_t frames,
    float low_hz,
    float high_hz
);

/* Polyphase Windowed-Sinc Resampler */
ZenithResamplerHandle *zenith_resampler_create(
    const double *table,
    size_t table_len,
    int32_t taps,
    int32_t up,
    int32_t down,
    int32_t half_taps,
    int32_t channels,
    double headroom
);
void zenith_resampler_destroy(ZenithResamplerHandle *handle);
void zenith_resampler_reset(ZenithResamplerHandle *handle);
int64_t zenith_resampler_process(
    ZenithResamplerHandle *handle,
    const double *input,
    int32_t in_frames,
    double *out,
    int32_t max_out
);
int32_t zenith_resampler_drain(
    ZenithResamplerHandle *handle,
    double *out,
    int32_t max_out
);
bool zenith_resampler_drained(const ZenithResamplerHandle *handle);

/* PCM Reduction (i16 LE interleaved -> Float32 mono or planar stereo) */
ZenithPcmAccumulatorHandle *zenith_pcm_create(bool stereo);
void zenith_pcm_destroy(ZenithPcmAccumulatorHandle *handle);
bool zenith_pcm_append(
    ZenithPcmAccumulatorHandle *handle,
    const uint8_t *bytes,
    size_t size,
    int32_t channels
);
size_t zenith_pcm_plane_len(const ZenithPcmAccumulatorHandle *handle, int32_t plane);
size_t zenith_pcm_take_plane(
    ZenithPcmAccumulatorHandle *handle,
    int32_t plane,
    float *out,
    size_t capacity
);

/* Version Alignment (RMS Envelope & FFT Cross-Terms) */
size_t zenith_align_envelope_len(size_t sample_len, int32_t hop, int32_t win);
size_t zenith_align_envelope(
    const float *samples,
    size_t sample_len,
    int32_t hop,
    int32_t win,
    float *out,
    size_t out_capacity
);
size_t zenith_align_cross_terms(
    const float *source,
    size_t source_len,
    const float *target,
    size_t target_len,
    double *out,
    size_t out_capacity
);

#ifdef __cplusplus
}
#endif

#endif /* ZENITH_DSP_H */
