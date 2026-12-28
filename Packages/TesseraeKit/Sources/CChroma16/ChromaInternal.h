#pragma once
#include "CChroma16.h"
#include <math.h>
#include <simd/simd.h>

enum {
    ChromaPixels = ChromaWidth * ChromaHeight, ChromaShades = 16, ChromaRadius = 8,
    Border = 24, PaddedWidth = ChromaWidth + 2 * Border, PaddedHeight = ChromaHeight + 2 * Border + 2,
    PaddedPixels = PaddedWidth * PaddedHeight
};

typedef struct { double l, a, b; } Lab;
typedef struct {
    simd_double3 black, white;
    double shadowEnd, surface, scatter, blur;
    Lab lab[ChromaShades];
    int16_t pair[ChromaShades][ChromaShades][3];
} Calibration;

// All mutable data belongs to one render. Work one glass channel at a time.
typedef struct {
    Lab wanted[ChromaPixels];
    uint16_t allowed[ChromaPixels];
    int order[ChromaPixels];
    double noise[ChromaPixels];
    double matrix[9 * ChromaPixels], goal[3 * ChromaPixels];
    double shade[3 * ChromaShades], pair[3 * ChromaShades * ChromaShades];
    // Filtering and search alternate. Reuse the same storage for all six searches.
    union {
        struct {
            double plane[PaddedPixels], scratch[PaddedPixels], reflection[PaddedPixels];
            double last[ChromaPixels], total[ChromaPixels];
        };
        struct {
            double error[3][ChromaPixels];
            int seen[ChromaPixels], touched[ChromaPixels];
        };
    };
} Workspace;

static inline double clamp(double value, double low, double high) {
    return value < low ? low : value > high ? high : value;
}

static inline double labCurve(double n) {
    return n > 216.0 / 24389 ? cbrt(n) : (24389.0 / 27 * n + 16) / 116;
}

static inline simd_double3 relativeXYZ(Lab lab) {
    double y = (lab.l + 16) / 116;
    simd_double3 f = {y + lab.a / 500, y, y - lab.b / 200};
    for (int c = 0; c < 3; ++c) {
        double t = f[c];
        f[c] = t > 6.0 / 29 ? t * t * t : 3.0 * (6.0 / 29) * (6.0 / 29) * (t - 4.0 / 29);
    }
    return f;
}

void chroma16_blur(double *plane, double *scratch, int width, int height,
                   double sigma, int radius, bool wrap);
int chroma16_glass(Workspace *work, const Calibration *cal, const uint8_t *dots,
                   bool (*cancelled)(void));
void chroma16_correct_red(Workspace *work, const Calibration *cal, const uint8_t *dots);

void chroma16_schedule(int *order, double *noise);

int chroma16_search(Workspace *work, uint8_t *dots, const double *eyeLight,
                    const double *eyeColor, bool (*cancelled)(void));
