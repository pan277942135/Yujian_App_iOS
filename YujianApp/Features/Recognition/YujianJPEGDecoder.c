#include "YujianJPEGDecoder.h"

#include <stdio.h>
#include <jpeglib.h>
#include <limits.h>
#include <setjmp.h>
#include <stdlib.h>
#include <string.h>

enum {
    YUJIAN_JPEG_OK = 0,
    YUJIAN_JPEG_INVALID = 1,
    YUJIAN_JPEG_HAS_ICC_PROFILE = 2,
    YUJIAN_JPEG_TOO_LARGE = 3,
};

typedef struct {
    struct jpeg_error_mgr base;
    jmp_buf jump;
} YujianJPEGErrorManager;

typedef struct {
    struct jpeg_decompress_struct info;
    YujianJPEGErrorManager error;
    uint8_t *pixels;
    int created;
} YujianJPEGDecodeState;

static void yujian_jpeg_error_exit(j_common_ptr common) {
    YujianJPEGErrorManager *error = (YujianJPEGErrorManager *)common->err;
    longjmp(error->jump, 1);
}

static int yujian_has_icc_profile(jpeg_saved_marker_ptr marker) {
    static const JOCTET signature[] = "ICC_PROFILE\0";
    for (; marker != NULL; marker = marker->next) {
        if (marker->marker == JPEG_APP0 + 2
            && marker->data_length >= sizeof(signature) - 1
            && memcmp(marker->data, signature, sizeof(signature) - 1) == 0) {
            return 1;
        }
    }
    return 0;
}

static void yujian_cleanup(YujianJPEGDecodeState *state) {
    if (state->created) {
        jpeg_destroy_decompress(&state->info);
    }
    free(state->pixels);
    free(state);
}

int YujianJPEGDecodeRGB(
    const uint8_t *encoded,
    size_t encoded_length,
    size_t maximum_dimension,
    size_t maximum_pixels,
    uint8_t **pixels_out,
    size_t *width_out,
    size_t *height_out
) {
    if (encoded == NULL || encoded_length < 4 || encoded_length > ULONG_MAX
        || maximum_dimension == 0 || maximum_pixels == 0
        || pixels_out == NULL || width_out == NULL || height_out == NULL) {
        return YUJIAN_JPEG_INVALID;
    }

    *pixels_out = NULL;
    *width_out = 0;
    *height_out = 0;

    YujianJPEGDecodeState *state = calloc(1, sizeof(*state));
    if (state == NULL) {
        return YUJIAN_JPEG_INVALID;
    }

    state->info.err = jpeg_std_error(&state->error.base);
    state->error.base.error_exit = yujian_jpeg_error_exit;
    if (setjmp(state->error.jump) != 0) {
        yujian_cleanup(state);
        return YUJIAN_JPEG_INVALID;
    }

    jpeg_create_decompress(&state->info);
    state->created = 1;
    jpeg_save_markers(&state->info, JPEG_APP0 + 2, 0xFFFF);
    jpeg_mem_src(&state->info, encoded, (unsigned long)encoded_length);
    if (jpeg_read_header(&state->info, TRUE) != JPEG_HEADER_OK) {
        yujian_cleanup(state);
        return YUJIAN_JPEG_INVALID;
    }
    if (yujian_has_icc_profile(state->info.marker_list)) {
        yujian_cleanup(state);
        return YUJIAN_JPEG_HAS_ICC_PROFILE;
    }

    size_t maximum_source_dimension = state->info.image_width > state->info.image_height
        ? state->info.image_width
        : state->info.image_height;
    unsigned int scale_denominator = 1;
    while (maximum_source_dimension / scale_denominator > maximum_dimension
        && scale_denominator <= 4) {
        scale_denominator *= 2;
    }
    if (maximum_source_dimension / scale_denominator > maximum_dimension) {
        yujian_cleanup(state);
        return YUJIAN_JPEG_TOO_LARGE;
    }

    state->info.scale_num = 1;
    state->info.scale_denom = scale_denominator;
    state->info.out_color_space = JCS_RGB;
    state->info.dct_method = JDCT_ISLOW;
    jpeg_calc_output_dimensions(&state->info);
    size_t width = state->info.output_width;
    size_t height = state->info.output_height;
    if (width == 0 || height == 0 || width > maximum_pixels / height
        || width * height > maximum_pixels
        || width > SIZE_MAX / 3 || height > SIZE_MAX / (width * 3)) {
        yujian_cleanup(state);
        return YUJIAN_JPEG_TOO_LARGE;
    }

    size_t row_bytes = width * 3;
    state->pixels = malloc(row_bytes * height);
    if (state->pixels == NULL) {
        yujian_cleanup(state);
        return YUJIAN_JPEG_INVALID;
    }

    if (!jpeg_start_decompress(&state->info)) {
        yujian_cleanup(state);
        return YUJIAN_JPEG_INVALID;
    }
    while (state->info.output_scanline < state->info.output_height) {
        JSAMPROW row = state->pixels + (size_t)state->info.output_scanline * row_bytes;
        if (jpeg_read_scanlines(&state->info, &row, 1) != 1) {
            yujian_cleanup(state);
            return YUJIAN_JPEG_INVALID;
        }
    }
    if (!jpeg_finish_decompress(&state->info)) {
        yujian_cleanup(state);
        return YUJIAN_JPEG_INVALID;
    }

    *pixels_out = state->pixels;
    *width_out = width;
    *height_out = height;
    state->pixels = NULL;
    yujian_cleanup(state);
    return YUJIAN_JPEG_OK;
}

void YujianJPEGFree(void *pixels) {
    free(pixels);
}
