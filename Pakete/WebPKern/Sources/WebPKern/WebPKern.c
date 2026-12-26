#include "WebPKern.h"

#include <stdlib.h>
#include <string.h>

#include "webp/decode.h"
#include "webp/demux.h"
#include "webp/encode.h"
#include "webp/mux.h"

#define WK_MAX_PIXELS (4096LL * 4096LL)
#define WK_MIN_FRAME_MS 20
#define WK_MAX_FPS 21

// MARK: - Speicher

int wk_anim_alloc(wk_anim *anim, int width, int height, int frame_count) {
    memset(anim, 0, sizeof(*anim));
    if (width <= 0 || height <= 0 || frame_count <= 0) return WK_ERR_INVALID;
    if ((long long)width * height > WK_MAX_PIXELS) return WK_ERR_INVALID;
    const size_t frame_bytes = (size_t)width * (size_t)height * 4;
    anim->rgba = (uint8_t *)calloc((size_t)frame_count, frame_bytes);
    anim->durations_ms = (int *)calloc((size_t)frame_count, sizeof(int));
    if (anim->rgba == NULL || anim->durations_ms == NULL) {
        wk_anim_free(anim);
        return WK_ERR_MEMORY;
    }
    anim->width = width;
    anim->height = height;
    anim->frame_count = frame_count;
    return WK_OK;
}

void wk_anim_free(wk_anim *anim) {
    free(anim->rgba);
    free(anim->durations_ms);
    memset(anim, 0, sizeof(*anim));
}

void wk_result_free(wk_result *result) {
    WebPFree(result->data);
    memset(result, 0, sizeof(*result));
}

void wk_unpremultiply(uint8_t *rgba, size_t pixel_count) {
    for (size_t i = 0; i < pixel_count; ++i, rgba += 4) {
        const unsigned a = rgba[3];
        if (a == 255) continue;
        if (a == 0) {
            rgba[0] = rgba[1] = rgba[2] = 0;
            continue;
        }
        for (int c = 0; c < 3; ++c) {
            const unsigned v = (rgba[c] * 255u + a / 2) / a;
            rgba[c] = (uint8_t)(v > 255 ? 255 : v);
        }
    }
}

// MARK: - Lesen

int wk_webp_info(const uint8_t *data, size_t size, wk_info *out) {
    memset(out, 0, sizeof(*out));
    WebPData input = {data, size};
    WebPDemuxer *demux = WebPDemux(&input);
    if (demux == NULL) return WK_ERR_INVALID;
    out->width = (int)WebPDemuxGetI(demux, WEBP_FF_CANVAS_WIDTH);
    out->height = (int)WebPDemuxGetI(demux, WEBP_FF_CANVAS_HEIGHT);
    out->frames = (int)WebPDemuxGetI(demux, WEBP_FF_FRAME_COUNT);
    WebPIterator iter;
    if (out->frames > 1 && WebPDemuxGetFrame(demux, 1, &iter)) {
        out->min_frame_ms = iter.duration;
        do {
            if (iter.duration < out->min_frame_ms) out->min_frame_ms = iter.duration;
            out->duration_ms += iter.duration;
        } while (WebPDemuxNextFrame(&iter));
        WebPDemuxReleaseIterator(&iter);
    }
    WebPDemuxDelete(demux);
    return out->frames > 0 ? WK_OK : WK_ERR_INVALID;
}

int wk_decode_webp(const uint8_t *data, size_t size, int max_frames, wk_anim *out) {
    memset(out, 0, sizeof(*out));
    WebPAnimDecoderOptions options;
    if (max_frames <= 0 || !WebPAnimDecoderOptionsInit(&options)) return WK_ERR_INVALID;
    options.color_mode = MODE_RGBA;
    options.use_threads = 1;

    WebPData input = {data, size};
    WebPAnimDecoder *decoder = WebPAnimDecoderNew(&input, &options);
    if (decoder == NULL) return WK_ERR_INVALID;

    WebPAnimInfo info;
    if (!WebPAnimDecoderGetInfo(decoder, &info) || info.frame_count == 0) {
        WebPAnimDecoderDelete(decoder);
        return WK_ERR_INVALID;
    }
    int count = (int)info.frame_count;
    if (count > max_frames) count = max_frames;

    int status = wk_anim_alloc(out, (int)info.canvas_width, (int)info.canvas_height, count);
    const size_t frame_bytes = (size_t)info.canvas_width * info.canvas_height * 4;
    int previous = 0;
    int index = 0;
    while (status == WK_OK && index < count && WebPAnimDecoderHasMoreFrames(decoder)) {
        uint8_t *pixels = NULL;
        int timestamp = 0;
        if (!WebPAnimDecoderGetNext(decoder, &pixels, &timestamp)) break;
        memcpy(out->rgba + frame_bytes * (size_t)index, pixels, frame_bytes);
        out->durations_ms[index] = timestamp - previous;
        previous = timestamp;
        ++index;
    }
    WebPAnimDecoderDelete(decoder);
    if (status != WK_OK) return status;
    if (index == 0) {
        wk_anim_free(out);
        return WK_ERR_INVALID;
    }
    out->frame_count = index;  // beschädigtes Ende: behalten, was lesbar war
    return WK_OK;
}

// MARK: - Schreiben

// Passt ein Bild mittig in eine durchsichtige side x side Fläche ein.
static int make_canvas(const uint8_t *rgba, int width, int height, int side, WebPPicture *canvas) {
    WebPPicture source;
    if (!WebPPictureInit(&source) || !WebPPictureInit(canvas)) return WK_ERR_ENCODE;
    source.use_argb = 1;
    source.width = width;
    source.height = height;
    if (!WebPPictureImportRGBA(&source, rgba, width * 4)) {
        WebPPictureFree(&source);
        return WK_ERR_MEMORY;
    }
    int w = side, h = side;
    if (width > height) h = (int)(((long long)height * side + width / 2) / width);
    if (height > width) w = (int)(((long long)width * side + height / 2) / height);
    if (w < 1) w = 1;
    if (h < 1) h = 1;
    if ((w != width || h != height) && !WebPPictureRescale(&source, w, h)) {
        WebPPictureFree(&source);
        return WK_ERR_MEMORY;
    }
    canvas->use_argb = 1;
    canvas->width = side;
    canvas->height = side;
    if (!WebPPictureAlloc(canvas)) {
        WebPPictureFree(&source);
        return WK_ERR_MEMORY;
    }
    const int left = (side - w) / 2;
    const int top = (side - h) / 2;
    for (int y = 0; y < side; ++y) {
        uint32_t *row = canvas->argb + (size_t)y * canvas->argb_stride;
        memset(row, 0, (size_t)side * sizeof(*row));
        if (y >= top && y < top + h) {
            memcpy(row + left, source.argb + (size_t)(y - top) * source.argb_stride,
                   (size_t)w * sizeof(*row));
        }
    }
    WebPPictureFree(&source);
    return WK_OK;
}

static int encode_static(const WebPPicture *canvas, size_t limit, wk_result *out) {
    static const int qualities[] = {90, 80, 65, 50, 35, 20, 5};
    for (size_t i = 0; i < sizeof(qualities) / sizeof(qualities[0]); ++i) {
        WebPConfig config;
        if (!WebPConfigInit(&config)) return WK_ERR_ENCODE;
        config.quality = (float)qualities[i];
        config.method = 4;
        config.alpha_quality = 90;

        // WebPEncode verändert das Bild, daher jedes Mal eine Kopie.
        WebPPicture copy;
        if (!WebPPictureInit(&copy) || !WebPPictureCopy(canvas, &copy)) return WK_ERR_MEMORY;
        WebPMemoryWriter writer;
        WebPMemoryWriterInit(&writer);
        copy.writer = WebPMemoryWrite;
        copy.custom_ptr = &writer;
        const int ok = WebPEncode(&config, &copy);
        WebPPictureFree(&copy);
        if (!ok) {
            WebPMemoryWriterClear(&writer);
            return WK_ERR_ENCODE;
        }
        if (writer.size <= limit) {
            out->data = writer.mem;
            out->size = writer.size;
            out->frames = 1;
            out->duration_ms = 0;
            out->quality = qualities[i];
            return WK_OK;
        }
        WebPMemoryWriterClear(&writer);
    }
    return WK_ERR_TOO_BIG;
}

// Schreibt jedes step-te Bild. Die Gesamtdauer bleibt dabei gleich.
static int encode_animated(WebPPicture *frames, const int *durations, int count, int step,
                           int quality, int side, wk_result *out) {
    WebPAnimEncoderOptions options;
    WebPConfig config;
    if (!WebPAnimEncoderOptionsInit(&options) || !WebPConfigInit(&config)) return WK_ERR_ENCODE;
    options.anim_params.loop_count = 0;
    options.allow_mixed = 0;
    config.quality = (float)quality;
    config.method = 3;
    config.alpha_quality = quality < 60 ? 60 : quality;

    WebPAnimEncoder *encoder = WebPAnimEncoderNew(side, side, &options);
    if (encoder == NULL) return WK_ERR_MEMORY;

    int status = WK_OK;
    int timestamp = 0;
    for (int i = 0; i < count && status == WK_OK; i += step) {
        WebPPicture view;
        // Der Encoder rechnet auf dem übergebenen Bild, daher eine Kopie.
        if (!WebPPictureInit(&view) || !WebPPictureCopy(&frames[i], &view)) {
            status = WK_ERR_MEMORY;
            break;
        }
        if (!WebPAnimEncoderAdd(encoder, &view, timestamp, &config)) status = WK_ERR_ENCODE;
        WebPPictureFree(&view);
        for (int k = i; k < i + step && k < count; ++k) timestamp += durations[k];
    }
    if (status == WK_OK && !WebPAnimEncoderAdd(encoder, NULL, timestamp, NULL)) {
        status = WK_ERR_ENCODE;
    }
    WebPData data;
    WebPDataInit(&data);
    if (status == WK_OK && !WebPAnimEncoderAssemble(encoder, &data)) status = WK_ERR_ENCODE;
    WebPAnimEncoderDelete(encoder);
    if (status != WK_OK) {
        WebPDataClear(&data);
        return status;
    }
    out->data = (uint8_t *)data.bytes;
    out->size = data.size;
    out->duration_ms = timestamp;
    out->quality = quality;
    wk_info info;
    out->frames = wk_webp_info(out->data, out->size, &info) == WK_OK ? info.frames : 1;
    return WK_OK;
}

int wk_encode_sticker(const wk_anim *anim, int side, size_t static_limit, size_t animated_limit,
                      int max_duration_ms, wk_result *out) {
    memset(out, 0, sizeof(*out));
    if (anim->rgba == NULL || anim->frame_count <= 0 || side <= 0) return WK_ERR_INVALID;

    // Zeiten bis 10 ms gelten wie im Browser als 100 ms. Zu lange Animationen am Ende abschneiden.
    int *durations = (int *)calloc((size_t)anim->frame_count, sizeof(int));
    if (durations == NULL) return WK_ERR_MEMORY;
    int count = 0;
    int total = 0;
    for (; count < anim->frame_count; ++count) {
        int d = anim->durations_ms[count];
        if (d <= 10) d = 100;
        if (d < WK_MIN_FRAME_MS) d = WK_MIN_FRAME_MS;
        if (total + d > max_duration_ms) {
            if (count == 0) d = max_duration_ms; else break;
        }
        durations[count] = d;
        total += d;
    }

    // Mehr als 21 Bilder pro Sekunde kosten nur Platz: vorab ausdünnen, Dauer bleibt gleich.
    int thin = 1;
    while (count / thin >= 4 && (long long)count * 1000 > (long long)WK_MAX_FPS * total * thin) {
        thin *= 2;
    }
    int kept = 0;
    for (int i = 0; i < count; i += thin) {
        int d = 0;
        for (int k = i; k < i + thin && k < count; ++k) d += durations[k];
        durations[kept++] = d;
    }
    count = kept;

    WebPPicture *frames = (WebPPicture *)calloc((size_t)count, sizeof(WebPPicture));
    if (frames == NULL) {
        free(durations);
        return WK_ERR_MEMORY;
    }
    const size_t frame_bytes = (size_t)anim->width * (size_t)anim->height * 4;
    int status = WK_OK;
    int ready = 0;
    for (; ready < count && status == WK_OK; ++ready) {
        status = make_canvas(anim->rgba + frame_bytes * (size_t)ready * (size_t)thin, anim->width,
                             anim->height, side, &frames[ready]);
    }

    int needs_static = (count == 1);
    if (status == WK_OK && !needs_static) {
        static const int qualities[] = {75, 55, 40, 25, 12};
        const int quality_count = (int)(sizeof(qualities) / sizeof(qualities[0]));
        status = WK_ERR_TOO_BIG;
        for (int step = 1; step <= 4 && status == WK_ERR_TOO_BIG; step *= 2) {
            if (step > 1 && (count + step - 1) / step < 2) break;
            int q = 0;
            while (q < quality_count) {
                status = encode_animated(frames, durations, count, step, qualities[q], side, out);
                if (status != WK_OK) break;
                if (out->frames <= 1) {  // alle Bilder gleich: eigentlich statisch
                    needs_static = 1;
                    wk_result_free(out);
                    break;
                }
                if (out->size <= animated_limit) break;
                // Weit über dem Limit: eine Stufe überspringen, spart Rechenzeit.
                const int far_off = out->size > animated_limit * 2;
                const int hopeless = out->size > animated_limit * 5;
                wk_result_free(out);
                status = WK_ERR_TOO_BIG;
                if (hopeless || q == quality_count - 1) break;
                q += far_off ? 2 : 1;
                if (q >= quality_count) q = quality_count - 1;
            }
        }
    }
    if (status == WK_OK && needs_static) status = encode_static(&frames[0], static_limit, out);

    for (int i = 0; i < ready; ++i) WebPPictureFree(&frames[i]);
    free(frames);
    free(durations);
    return status;
}
