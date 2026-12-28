#pragma once
#include <stdbool.h>
#include <stdint.h>

enum {
    ChromaWidth = 400,
    ChromaHeight = 300,
    ChromaOK = 0,
    ChromaCancelled = -1,
    ChromaNoMemory = -2,
    ChromaInvalidInput = -3
};

// Both buffers are top down. profile is the calibration letter, including C.
int tesserae_chroma16_render(const uint8_t *rgba, long rgbaBytes, uint8_t profile,
                             uint8_t *indices, long count, bool (*cancelled)(void));
