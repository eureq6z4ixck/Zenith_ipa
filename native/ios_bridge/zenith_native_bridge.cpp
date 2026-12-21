#include "zenith_native_bridge.h"

#include "audio_analysis.h"
#include "loop_mix_renderer.h"

#include <algorithm>
#include <cstring>

struct ZenithLoopMixHandle {
    zenith::loopmix::Renderer renderer;
    explicit ZenithLoopMixHandle(int32_t sample_rate) : renderer(sample_rate) {}
};

extern "C" {

bool zenith_analyze_track(
    const float *mono_samples,
    size_t sample_count,
    double sample_rate,
    ZenithAnalysisSummary *out_summary,
    double *out_beats,
    size_t max_beats,
    double *out_downbeats,
    size_t max_downbeats
) {
    if (!mono_samples || sample_count == 0 || sample_rate <= 0.0 || !out_summary) {
        return false;
    }

    try {
        std::vector<float> samples(mono_samples, mono_samples + sample_count);
        const double duration = static_cast<double>(sample_count) / sample_rate;
        zenith::smart::AnalysisResult result =
            zenith::smart::AnalyzeAudio(samples, sample_rate, duration);

        std::memset(out_summary, 0, sizeof(ZenithAnalysisSummary));
        out_summary->duration = result.duration;
        out_summary->bpm = result.bpm;
        out_summary->beat_interval = result.beat_interval;
        out_summary->first_beat = result.first_beat;
        out_summary->beat_confidence = result.beat_confidence;
        if (!result.key.empty()) {
            std::strncpy(out_summary->key, result.key.c_str(), sizeof(out_summary->key) - 1);
        }
        out_summary->key_confidence = result.key_confidence;
        out_summary->audible_start_time = result.audible_start_time;
        out_summary->pickup_time = result.pickup_time;
        out_summary->pickup_confidence = result.pickup_confidence;
        out_summary->mix_in_time = result.mix_in_time;
        out_summary->mix_in_confidence = result.mix_in_confidence;
        out_summary->intro_end_time = result.intro_end_time;
        out_summary->outro_start_time = result.outro_start_time;
        out_summary->content_end_time = result.content_end_time;
        out_summary->mix_out_time = result.mix_out_time;
        out_summary->loudness_lufs = result.loudness_lufs;
        out_summary->peak_dbfs = result.peak_dbfs;
        out_summary->dynamic_range_db = result.dynamic_range_db;
        out_summary->vocal_probability = result.vocal_probability;
        out_summary->beat_count = result.beats.size();
        out_summary->downbeat_count = result.downbeats.size();

        const size_t chroma_n = std::min<size_t>(result.chroma.size(), 12);
        for (size_t i = 0; i < chroma_n; ++i) {
            out_summary->chroma[i] = result.chroma[i];
        }

        if (out_beats && max_beats > 0) {
            const size_t n = std::min(result.beats.size(), max_beats);
            std::copy_n(result.beats.data(), n, out_beats);
        }
        if (out_downbeats && max_downbeats > 0) {
            const size_t n = std::min(result.downbeats.size(), max_downbeats);
            std::copy_n(result.downbeats.data(), n, out_downbeats);
        }
        return true;
    } catch (...) {
        return false;
    }
}

ZenithLoopMixHandle *zenith_loopmix_create(int32_t sample_rate) {
    if (sample_rate <= 0) {
        return nullptr;
    }
    try {
        return new ZenithLoopMixHandle(sample_rate);
    } catch (...) {
        return nullptr;
    }
}

void zenith_loopmix_destroy(ZenithLoopMixHandle *handle) {
    delete handle;
}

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
) {
    if (!handle || deck_index < 0 || deck_index > 1 || !left_samples || !right_samples || sample_count == 0) {
        return false;
    }
    try {
        auto &deck = handle->renderer.deck(deck_index);
        deck.left.assign(left_samples, left_samples + sample_count);
        deck.right.assign(right_samples, right_samples + sample_count);
        deck.regionStart = region_start;
        deck.loopStart = loop_start;
        deck.loopEnd = loop_end;
        deck.releaseAt = release_at;
        if (knot_times && knot_positions && knot_count > 0) {
            deck.knotTimes.assign(knot_times, knot_times + knot_count);
            deck.knotPositions.assign(knot_positions, knot_positions + knot_count);
        } else {
            deck.knotTimes.clear();
            deck.knotPositions.clear();
        }
        deck.runOn = run_on;
        deck.stopAt = stop_at;
        deck.preroll = preroll;
        deck.level = level;
        return true;
    } catch (...) {
        return false;
    }
}

void zenith_loopmix_set_deck_envelope(
    ZenithLoopMixHandle *handle,
    int32_t deck_index,
    int32_t envelope_kind,
    const double *times,
    const float *values,
    size_t count,
    bool exponential
) {
    if (!handle || deck_index < 0 || deck_index > 1 || !times || !values || count == 0) {
        return;
    }
    try {
        auto &deck = handle->renderer.deck(deck_index);
        zenith::loopmix::Envelope *target = nullptr;
        switch (envelope_kind) {
            case 0: target = &deck.gain; break;
            case 1: target = &deck.lowDb; break;
            case 2: target = &deck.highPassHz; break;
            default: return;
        }
        target->times.assign(times, times + count);
        target->values.assign(values, values + count);
        target->exponential = exponential;
    } catch (...) {
    }
}

bool zenith_loopmix_prepare(ZenithLoopMixHandle *handle) {
    if (!handle) {
        return false;
    }
    try {
        handle->renderer.prepare();
        return true;
    } catch (...) {
        return false;
    }
}

int64_t zenith_loopmix_first_frame(const ZenithLoopMixHandle *handle) {
    if (!handle) {
        return 0;
    }
    return handle->renderer.firstFrame();
}

void zenith_loopmix_render(
    ZenithLoopMixHandle *handle,
    int64_t frame,
    float *interleaved_stereo_out,
    int32_t frames
) {
    if (!handle || !interleaved_stereo_out || frames <= 0) {
        return;
    }
    try {
        handle->renderer.render(frame, interleaved_stereo_out, frames);
    } catch (...) {
        std::fill_n(interleaved_stereo_out, static_cast<size_t>(frames) * 2, 0.0f);
    }
}

double zenith_loopmix_deck_heard(const ZenithLoopMixHandle *handle, int32_t deck_index) {
    if (!handle || deck_index < 0 || deck_index > 1) {
        return 0.0;
    }
    return const_cast<ZenithLoopMixHandle *>(handle)->renderer.deck(deck_index).heard.load();
}

} // extern "C"
