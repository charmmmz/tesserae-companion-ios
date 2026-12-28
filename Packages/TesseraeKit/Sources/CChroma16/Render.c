// PicPak Chroma 16. Native port of dbs.py by Janos P Toth and varanu5.
// MIT. See ThirdPartyNotices/Chroma16.txt.
#include "ChromaInternal.h"
#include "Tables.h"
#include <stdlib.h>

static const simd_double3 d65 = {0.95047, 1, 1.08883};
static const simd_double3 rgbToXYZ[3] = {
    {0.4124, 0.3576, 0.1805}, {0.2126, 0.7152, 0.0722}, {0.0193, 0.1192, 0.9505}
};
static const simd_double3 xyzToRGB[3] = {
    {3.2404542, -1.5371385, -0.4985314},
    {-0.9692660, 1.8760108, 0.0415560},
    {0.0556434, -0.2040259, 1.0572252}
};

static simd_double3 multiply(const simd_double3 matrix[3], simd_double3 v) {
    return (simd_double3){simd_dot(matrix[0], v), simd_dot(matrix[1], v), simd_dot(matrix[2], v)};
}

// Preserve the two float32 rounding steps in the reference signal path.
static simd_double3 roundedLight(simd_double3 v) {
    return (simd_double3){(float)v.x, (float)v.y, (float)v.z};
}

static double lightness(simd_double3 rgb) {
    return 116 * labCurve(fmax(0, simd_dot(rgbToXYZ[1], rgb))) - 16;
}

static Lab tone(const uint8_t *rgba, const Calibration *cal, double lift, double darkest) {
    // This is the inverse of xyzToRGB, distinct from the rounded matrix
    // used for estimating luminance and slopes.
    static const simd_double3 inverse[3] = {
        {0.41245643226823603, 0.35757607628002747, 0.18043748029445011},
        {0.21267284631836197, 0.715152167154881, 0.07217499957321262},
        {0.019333904103299018, 0.11919202824322098, 0.9503040736774041}
    };
    simd_double3 rgb;
    int alpha = rgba[3];
    for (int c = 0; c < 3; ++c) {
        int component = (rgba[c] * alpha + 127) / 255 + (255 - alpha);
        rgb[c] = linearRGB[component];
    }
    simd_double3 out = cal->white * (lift + (1 - lift) * rgb);
    double fade = clamp(1 - (lightness(out) - darkest) / (cal->shadowEnd - darkest), 0, 1);
    out += (cal->black - lift * cal->white) * (fade * fade);
    simd_double3 n = multiply(inverse, roundedLight(out)) / d65;
    double x = labCurve(n.x), y = labCurve(n.y), z = labCurve(n.z);
    return (Lab){116 * y - 16, 500 * (x - y), 200 * (y - z)};
}

// Profile tables are sorted by shade ID. Each ladder runs from light to dark.
typedef struct { int count; int shades[7]; } Ladder;
static const Ladder gray = {7, {0, 1, 2, 3, 4, 5, 6}};
static const Ladder yellow = {4, {11, 12, 13, 14}};
static const Ladder red = {5, {10, 9, 8, 7, 15}};

static simd_double2 colorAt(const Lab *lab, const Ladder *ladder, double light) {
    int i = 0;
    while (i + 2 < ladder->count && lab[ladder->shades[i + 1]].l > light) ++i;
    Lab a = lab[ladder->shades[i]], b = lab[ladder->shades[i + 1]];
    double t = clamp((light - a.l) / (b.l - a.l), 0, 1);
    return (simd_double2){a.a + t * (b.a - a.a), a.b + t * (b.b - a.b)};
}

static uint16_t candidates(const Lab *lab, const Ladder *ladder, Lab target) {
    double best = INFINITY;
    int pick = 0;
    for (int i = 0; i + 1 < ladder->count; ++i) {
        Lab a = lab[ladder->shades[i]], b = lab[ladder->shades[i + 1]];
        double outside = fmax(0, fmax(b.l - target.l, target.l - a.l));
        double t = clamp((target.l - a.l) / (b.l - a.l), 0, 1);
        double da = target.a - (a.a + t * (b.a - a.a));
        double db = target.b - (a.b + t * (b.b - a.b));
        double distance = 1000 * outside + sqrt(da * da + db * db);
        if (distance < best) { pick = i; best = distance; }
    }
    uint16_t mask = 0;
    for (int i = pick; i < pick + 3 && i < ladder->count; ++i)
        mask |= 1 << ladder->shades[i];
    return mask;
}

static double cross2(simd_double2 u, simd_double2 v) {
    return u.x * v.y - u.y * v.x;
}

static void prepare(Workspace *work, const Calibration *cal, const uint8_t *rgba) {
    const simd_double3 luma = {0.299, 0.587, 0.114};
    double lift = simd_dot(cal->black, luma) / simd_dot(cal->white, luma);
    double darkest = lightness(lift * cal->white);
    const Lab *lab = cal->lab;
    for (int p = 0; p < ChromaPixels; ++p) {
        Lab target = tone(rgba + 4 * p, cal, lift, darkest);
        work->wanted[p] = target;
        // Stagger the ladder boundaries to avoid visible contours.
        double phase = 0.06711056 * (p % ChromaWidth) + 0.00583715 * (p / ChromaWidth);
        double scatter = 52.9829189 * (phase - floor(phase));
        Lab offered = target;
        offered.l += 1.5 * (2 * (scatter - floor(scatter)) - 1);
        work->allowed[p] = candidates(lab, &gray, offered) | candidates(lab, &yellow, offered)
                         | candidates(lab, &red, offered);

        simd_double2 g = colorAt(lab, &gray, target.l);
        simd_double2 y = colorAt(lab, &yellow, target.l) - g;
        simd_double2 r = colorAt(lab, &red, target.l) - g;
        simd_double2 tint = (simd_double2){target.a, target.b} - g;
        double det = cross2(y, r);
        if (fabs(det) < 1e-6) det = 1e-6;
        double wy = cross2(tint, r) / det, wr = cross2(y, tint) / det;
        bool noYellow = wy < 0, noRed = wr < 0;
        if (noYellow) wy = 0;
        else if (noRed) wy = fmax(0, simd_dot(tint, y) / simd_dot(y, y));
        if (noRed) wr = 0;
        else if (noYellow) wr = fmax(0, simd_dot(tint, r) / simd_dot(r, r));
        work->plane[p] = wy + wr;
        simd_double2 colored = wy * y + wr * r;
        work->last[p] = colored.x;
        work->total[p] = colored.y;
    }

    // Suppress isolated coloured specks, then cap excess yellow in dark reds.
    chroma16_blur(work->plane, work->scratch, ChromaWidth, ChromaHeight, 2, 6, false);
    for (int p = 0; p < ChromaPixels; ++p) {
        Lab *target = &work->wanted[p];
        double keep = clamp((work->plane[p] - 0.08) / 0.12, 0, 1);
        target->a -= (1 - keep) * work->last[p];
        target->b -= (1 - keep) * work->total[p];
        simd_double2 y = colorAt(lab, &yellow, target->l);
        simd_double2 r = colorAt(lab, &red, target->l);
        double w = clamp((target->a - y.x) / fmax(r.x - y.x, 0.001), 0, 1);
        target->b = fmin(target->b, (1 - w) * y.y + w * r.y);
    }
}

static void initializeDots(const Workspace *work, const Calibration *cal, uint8_t *dots) {
    for (int p = 0; p < ChromaPixels; ++p) {
        Lab start = work->wanted[p];
        start.l += work->noise[p];
        double best = INFINITY;
        for (int i = 0; i < ChromaShades; ++i) {
            if (!(work->allowed[p] & (1 << i))) continue;
            Lab color = cal->lab[i];
            double dl = start.l - color.l, da = start.a - color.a, db = start.b - color.b;
            double distance = dl * dl + da * da + db * db;
            if (distance < best) { best = distance; dots[p] = i; }
        }
    }
}

// Linearize the perceived Lab error around each target, with greater weight
// on lightness. Each pass has a new optical gain because the dots have moved.
static void buildObjective(Workspace *work) {
    const double lightnessWeight = 2.8265187927205364;
    for (int p = 0; p < ChromaPixels; ++p) {
        simd_double3 light = roundedLight(multiply(xyzToRGB, relativeXYZ(work->wanted[p]) * d65));
        simd_double3 n = multiply(rgbToXYZ, light) / d65;
        simd_double3 d;
        for (int c = 0; c < 3; ++c)
            d[c] = (n[c] > 0.008856 ? pow(n[c], -2.0 / 3) / 3 : 7.787) / d65[c];
        simd_double3 slope[3] = {
            116 * lightnessWeight * d.y * rgbToXYZ[1],
            500 * d.x * rgbToXYZ[0] - 500 * d.y * rgbToXYZ[1],
            200 * d.y * rgbToXYZ[1] - 200 * d.z * rgbToXYZ[2]
        };
        double *matrix = work->matrix + 9 * p;
        simd_double3 gain = {matrix[0], matrix[1], matrix[2]};
        for (int c = 0; c < 3; ++c) {
            work->goal[3 * p + c] = simd_dot(slope[c], light);
            for (int k = 0; k < 3; ++k) {
                double sum = 0;
                for (int j = 0; j < 3; ++j)
                    sum += slope[c][j] * (xyzToRGB[j][k] * d65[k]) * gain[k];
                matrix[3 * c + k] = sum;
            }
        }
    }
}

static int render(Workspace *work, const Calibration *cal, const uint8_t *rgba,
                  uint8_t *dots, bool (*cancelled)(void)) {
    for (int i = 0; i < ChromaShades; ++i) {
        simd_double3 n = relativeXYZ(cal->lab[i]);
        for (int c = 0; c < 3; ++c) {
            work->shade[3 * i + c] = n[c] / (cal->surface * (1 - cal->scatter) + cal->scatter * n[c]);
            for (int j = 0; j < ChromaShades; ++j)
                work->pair[3 * (ChromaShades * i + j) + c] = cal->pair[i][j][c] / 100000.0;
        }
    }
    chroma16_schedule(work->order, work->noise);
    prepare(work, cal, rgba);
    for (int placement = 0; placement < 2; ++placement) {
        if (cancelled()) return ChromaCancelled;
        if (placement == 1) chroma16_correct_red(work, cal, dots);
        initializeDots(work, cal, dots);
        for (int iteration = 0; iteration < 3; ++iteration) {
            int result = chroma16_glass(work, cal, dots, cancelled);
            if (result != ChromaOK) return result;
            buildObjective(work);
            result = chroma16_search(work, dots, eyeLight, eyeColor, cancelled);
            if (result != ChromaOK) return result;
        }
    }
    for (int p = 0; p < ChromaPixels; ++p) dots[p] = wireIndex[dots[p]];
    return ChromaOK;
}

int tesserae_chroma16_render(const uint8_t *rgba, long rgbaBytes, uint8_t profile,
                             uint8_t *indices, long count, bool (*cancelled)(void)) {
    if (!rgba || !indices || !cancelled || rgbaBytes != 4 * ChromaPixels || count != ChromaPixels ||
        profile < 'A' || profile > 'C') return ChromaInvalidInput;
    if (cancelled()) return ChromaCancelled;
    Workspace *work = malloc(sizeof(*work));
    if (!work) return ChromaNoMemory;
    int result = render(work, &profiles[profile - 'A'], rgba, indices, cancelled);
    free(work);
    return result;
}
