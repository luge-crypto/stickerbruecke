// WebPKern: liest Bilder und Animationen und schreibt WhatsApp-taugliche WebP-Sticker.
// Reines C, damit es sich auch ohne iPhone testen lässt.
#ifndef WEBPKERN_H
#define WEBPKERN_H

#include <stddef.h>
#include <stdint.h>

#if !defined(__clang__)
#define _Nullable
#define _Nonnull
#endif

#ifdef __cplusplus
extern "C" {
#endif

// Bildfolge: frame_count Bilder hintereinander, RGBA, nicht vormultipliziert.
typedef struct {
    int width;
    int height;
    int frame_count;
    uint8_t *_Nullable rgba;       // width * height * 4 * frame_count Bytes
    int *_Nullable durations_ms;   // frame_count Einträge
} wk_anim;

typedef struct {
    uint8_t *_Nullable data;
    size_t size;
    int frames;       // 1 = statisch
    int duration_ms;  // 0 bei statisch
    int quality;      // verwendete Qualität, nur zur Anzeige
} wk_result;

typedef struct {
    int width;
    int height;
    int frames;
    int min_frame_ms;
    int duration_ms;
} wk_info;

enum {
    WK_OK = 0,
    WK_ERR_INVALID = 1,
    WK_ERR_MEMORY = 2,
    WK_ERR_ENCODE = 3,
    WK_ERR_TOO_BIG = 4
};

// Reserviert Speicher für eine Bildfolge. Danach rgba und durations_ms füllen.
int wk_anim_alloc(wk_anim *_Nonnull anim, int width, int height, int frame_count);
void wk_anim_free(wk_anim *_Nonnull anim);

// Wandelt vormultipliziertes RGBA (so liefert es CoreGraphics) in normales RGBA um.
void wk_unpremultiply(uint8_t *_Nonnull rgba, size_t pixel_count);

// Liest WebP (statisch oder animiert), höchstens max_frames Bilder.
int wk_decode_webp(const uint8_t *_Nonnull data, size_t size, int max_frames,
                   wk_anim *_Nonnull out);

int wk_webp_info(const uint8_t *_Nonnull data, size_t size, wk_info *_Nonnull out);

// Schreibt einen Sticker mit side x side Pixeln. Das Motiv wird eingepasst, der Rest ist durchsichtig.
// static_limit und animated_limit sind Obergrenzen in Byte, max_duration_ms kürzt lange Animationen.
int wk_encode_sticker(const wk_anim *_Nonnull anim, int side, size_t static_limit,
                      size_t animated_limit, int max_duration_ms, wk_result *_Nonnull out);
void wk_result_free(wk_result *_Nonnull result);

#ifdef __cplusplus
}
#endif

#endif
