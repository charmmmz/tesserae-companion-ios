// Reproduce the two fixed NumPy default_rng streams in the Chroma reference.
// A different visit order or initial lightness noise changes the DBS result.
// Generating them here avoids bundling 120,000 indices and 120,000 doubles.
#include "ChromaInternal.h"
#include <math.h>

typedef __uint128_t U128;
#define WORDS(high, low) (((U128)(high) << 64) | (low))

// PCG XSL RR 128/64. Each stream starts at PCG64(seed).state['state'].
typedef struct { U128 state, increment; } Stream;

static uint64_t next(Stream *stream) {
    const U128 multiplier = WORDS(0x2360ed051fc65da4ULL, 0x4385df649fccf645ULL);
    stream->state = stream->state * multiplier + stream->increment;
    uint64_t value = (uint64_t)(stream->state >> 64) ^ (uint64_t)stream->state;
    unsigned rotation = stream->state >> 122;
    return (value >> rotation) | (value << ((64 - rotation) & 63));
}

static double uniform(Stream *stream) {
    return (next(stream) >> 11) * 0x1p-53;
}

// 256 equal-area strips of the normal distribution (Ziggurat algorithm).
static void lightnessNoise(double *noise) {
    // Seed 1.
    Stream stream = {WORDS(0x9c5b484bfedb756cULL, 0x2a6e7d6f320fbc7eULL),
                     WORDS(0x922af2da2645f895ULL, 0xa19857b95740937bULL)};
    const double tail = 3.6541528853610088;
    const double area = tail * exp(-0.5 * tail * tail) + sqrt(M_PI_2) * erfc(tail / M_SQRT2);
    double width[256], density[256];
    width[255] = tail;
    density[255] = exp(-0.5 * tail * tail);
    width[0] = area / density[255];
    density[0] = 1;
    for (int i = 254; i > 0; --i) {
        density[i] = density[i + 1] + area / width[i + 1];
        width[i] = sqrt(-2 * log(density[i]));
    }

    for (int p = 0; p < ChromaPixels;) {
        uint64_t draw = next(&stream);
        int strip = draw & 255;
        uint64_t magnitude = (draw >> 9) & ((1ULL << 52) - 1);
        double x = magnitude * 0x1p-52 * width[strip];
        bool negative = (draw & 256) != 0;
        if (strip == 0 && x >= tail) {
            double excess;
            do {
                excess = -log1p(-uniform(&stream)) / tail;
            } while (-2 * log1p(-uniform(&stream)) <= excess * excess);
            x = tail + excess;
            negative = (magnitude & 256) != 0;
        } else if (strip > 0 && (strip == 1 || x >= width[strip - 1])) {
            double y = density[strip] + uniform(&stream) * (density[strip - 1] - density[strip]);
            if (y >= exp(-0.5 * x * x)) continue;
        }
        noise[p++] = negative ? -4 * x : 4 * x;
    }
}

void chroma16_schedule(int *order, double *noise) {
    // Seed 20260809. Fisher-Yates consumes the low 32 bits before the high half.
    Stream stream = {WORDS(0x756226eea21709aeULL, 0x236f0431973b19baULL),
                     WORDS(0x293eac8317b75da7ULL, 0x456ef74149584e97ULL)};
    for (int p = 0; p < ChromaPixels; ++p) order[p] = p;
    bool hasHigh = false;
    uint64_t draw = 0;
    for (unsigned p = ChromaPixels - 1; p > 0; --p) {
        unsigned mask = UINT32_MAX >> __builtin_clz(p);
        unsigned j;
        do {
            if (!hasHigh) draw = next(&stream);
            j = (hasHigh ? draw >> 32 : draw) & mask;
            hasHigh = !hasHigh;
        } while (j > p);
        int previous = order[p];
        order[p] = order[j];
        order[j] = previous;
    }
    lightnessNoise(noise);
}
