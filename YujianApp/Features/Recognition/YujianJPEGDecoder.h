#ifndef YUJIAN_JPEG_DECODER_H
#define YUJIAN_JPEG_DECODER_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Decodes unprofiled JPEG bytes to top-to-bottom RGB8 using the pinned
/// libjpeg-turbo implementation. Returns 2 when an embedded ICC profile is
/// present so the caller can use its color-managed fallback.
int YujianJPEGDecodeRGB(
    const uint8_t *encoded,
    size_t encoded_length,
    size_t maximum_dimension,
    size_t maximum_pixels,
    uint8_t **pixels_out,
    size_t *width_out,
    size_t *height_out
);

void YujianJPEGFree(void *pixels);

#ifdef __cplusplus
}
#endif

#endif
