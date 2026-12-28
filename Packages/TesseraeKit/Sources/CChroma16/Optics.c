// PicPak Chroma 16, adapted from dbs.py (MIT, Janos P Toth and varanu5).
#include "ChromaInternal.h"
#include <Accelerate/Accelerate.h>
#include <string.h>

// The reference uses a periodic Fourier Gaussian on an edge-padded frame.
// For sigma >= 4 a separable Gaussian out to 9 sigma has the same response
// to double precision. The small tint filter instead extends the edge pixels.
enum { MaxRadius = 41 };

static void blurRows(double *plane, int width, int height, const double *kernel,
                     int radius, bool wrap) {
    double line[PaddedWidth + 2 * MaxRadius];
    for (int y = 0; y < height; ++y) {
        double *row = plane + y * width;
        memcpy(line + radius, row, width * sizeof(double));
        for (int i = 0; i < radius; ++i) {
            line[i] = row[wrap ? width - radius + i : 0];
            line[radius + width + i] = row[wrap ? i : width - 1];
        }
        vDSP_convD(line, 1, kernel, 1, row, 1, width, 2 * radius + 1);
    }
}

void chroma16_blur(double *plane, double *scratch, int width, int height,
                   double sigma, int radius, bool wrap) {
    double kernel[2 * MaxRadius + 1], sum = 0;
    for (int i = -radius; i <= radius; ++i) {
        kernel[i + radius] = exp(-0.5 * i * i / (sigma * sigma));
        sum += kernel[i + radius];
    }
    for (int i = 0; i <= 2 * radius; ++i) kernel[i] /= sum;
    blurRows(plane, width, height, kernel, radius, wrap);
    vDSP_mtransD(plane, 1, scratch, 1, width, height);
    blurRows(scratch, height, width, kernel, radius, wrap);
    vDSP_mtransD(scratch, 1, plane, 1, height, width);
}

static int padded(int p) {
    return (p / ChromaWidth + Border) * PaddedWidth + p % ChromaWidth + Border;
}

static void extendEdges(double *plane) {
    for (int y = Border; y < Border + ChromaHeight; ++y) {
        double *row = plane + y * PaddedWidth;
        for (int x = 0; x < Border; ++x) {
            row[x] = row[Border];
            row[PaddedWidth - x - 1] = row[PaddedWidth - Border - 1];
        }
    }
    for (int y = 0; y < PaddedHeight; ++y) {
        if (y >= Border && y < Border + ChromaHeight) continue;
        int source = y < Border ? Border : Border + ChromaHeight - 1;
        memcpy(plane + y * PaddedWidth, plane + source * PaddedWidth, PaddedWidth * sizeof(double));
    }
}

// Light reflected by each dot includes measured interactions with its four
// neighbours. At the outer edge the glass model repeats the nearest dot.
static void reflect(Workspace *work, const uint8_t *dots, int channel) {
    for (int p = 0; p < ChromaPixels; ++p) {
        int x = p % ChromaWidth;
        const double *pair = work->pair + 3 * ChromaShades * dots[p] + channel;
        double shift = pair[3 * dots[p < ChromaWidth ? p : p - ChromaWidth]]
                     + pair[3 * dots[p >= ChromaPixels - ChromaWidth ? p : p + ChromaWidth]]
                     + pair[3 * dots[x == 0 ? p : p - 1]]
                     + pair[3 * dots[x == ChromaWidth - 1 ? p : p + 1]];
        work->reflection[padded(p)] = clamp(work->shade[3 * dots[p] + channel] + shift, 1e-4, 1);
    }
    extendEdges(work->reflection);
}

int chroma16_glass(Workspace *work, const Calibration *cal, const uint8_t *dots,
                   bool (*cancelled)(void)) {
    for (int c = 0; c < 3; ++c) {
        reflect(work, dots, c);
        memcpy(work->plane, work->reflection, sizeof(work->plane));
        for (int p = 0; p < ChromaPixels; ++p) work->total[p] = work->plane[padded(p)];
        for (int bounce = 0; bounce < 3; ++bounce) {
            if (cancelled()) return ChromaCancelled;
            if (bounce == 2) {
                for (int p = 0; p < ChromaPixels; ++p) work->last[p] = work->plane[padded(p)];
            }
            chroma16_blur(work->plane, work->scratch, PaddedWidth, PaddedHeight,
                          cal->blur, MaxRadius, true);
            for (int k = 0; k < PaddedPixels; ++k)
                work->plane[k] *= work->reflection[k] * cal->scatter;
            for (int p = 0; p < ChromaPixels; ++p) work->total[p] += work->plane[padded(p)];
        }
        // Sum the remaining bounces as a geometric series. Save the three
        // gains at the start of each matrix until the colour transform runs.
        for (int p = 0; p < ChromaPixels; ++p) {
            int k = padded(p);
            double q = clamp(work->plane[k] / fmax(work->last[p], 1e-12), 0, 0.95);
            double total = work->total[p] + work->plane[k] * q / (1 - q);
            work->matrix[9 * p + c] = cal->surface * (1 - cal->scatter) * total / work->reflection[k];
        }
    }
    return ChromaOK;
}

// Compare the first render with the requested red-green component (Lab a*).
// Only X and Y contribute to a*, so the third plane need not be filtered.
void chroma16_correct_red(Workspace *work, const Calibration *cal, const uint8_t *dots) {
    for (int c = 0; c < 2; ++c) {
        reflect(work, dots, c);
        for (int p = 0; p < ChromaPixels; ++p)
            work->plane[padded(p)] = relativeXYZ(work->wanted[p])[c];
        extendEdges(work->plane);
        chroma16_blur(work->reflection, work->scratch, PaddedWidth, PaddedHeight, 4, 36, true);
        chroma16_blur(work->plane, work->scratch, PaddedWidth, PaddedHeight, 4, 36, true);
        for (int p = 0; p < ChromaPixels; ++p) {
            int k = padded(p);
            double r = work->reflection[k];
            double shown = cal->surface * (1 - cal->scatter) * r / (1 - cal->scatter * r);
            double diff = labCurve(work->plane[k]) - labCurve(shown);
            if (c == 0) work->last[p] = diff;
            else work->wanted[p].a += clamp(500 * (work->last[p] - diff), 0, 12);
        }
    }
}
