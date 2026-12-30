/* Numeric stdin/stdout bridge compiled alongside verified GSW-C sources.
 * The process computes one profile, one set of isobar depths, or one
 * PCHIP sensitivity comparison. No data files are opened by this code. */
#include <math.h>
#include <stdio.h>
#include <string.h>
#include "gswteos-10.h"

#define CAPACITY 1024
static double p[CAPACITY], sa[CAPACITY], ct[CAPACITY], lat[CAPACITY];
static double n2[CAPACITY], mid[CAPACITY], phi[CAPACITY];

static int profile(void) {
    int n;
    double x, y, sp, t;
    if (scanf("%d%lf%lf", &n, &x, &y) != 3 || n < 2 || n > CAPACITY ||
        !(fabs(x) <= 180 && fabs(y) <= 90)) return 1;
    for (int i = 0; i < n; i++) {
        if (scanf("%lf%lf%lf", &p[i], &sp, &t) != 3 || !isfinite(p[i]+sp+t) ||
            (i && !(p[i] > p[i-1]))) return 2;
        lat[i] = y;
        sa[i] = gsw_sa_from_sp(sp, p[i], x < 0 ? x + 360.0 : x, y);
        ct[i] = gsw_ct_from_t(sa[i], t, p[i]);
        if (!gsw_infunnel(sa[i], ct[i], p[i])) return 3;
    }
    gsw_nsquared(sa, ct, p, lat, n, n2, mid);
    for (int i = 0; i < n; i++) {
        printf("%.17g %.17g %.17g %.17g %.17g %.17g %.17g %.17g\n",
               -gsw_z_from_p(p[i], y, 0, 0), ct[i], sa[i],
               gsw_rho(sa[i], ct[i], p[i]), gsw_sigma0(sa[i], ct[i]),
               gsw_sound_speed(sa[i], ct[i], p[i]),
               gsw_specvol_anom_standard(sa[i], ct[i], p[i]), n2[i]);
    }
    return 0;
}

static int height(void) {
    int n;
    double ref;
    if (scanf("%d%lf", &n, &ref) != 2 || n < 2 || n > CAPACITY) return 4;
    for (int i = 0; i < n; i++) {
        if (scanf("%lf%lf%lf", &p[i], &sa[i], &ct[i]) != 3 ||
            !isfinite(p[i]+sa[i]+ct[i]) || (i && p[i] <= p[i-1])) return 5;
    }
    if (gsw_geo_strf_dyn_height_1(sa, ct, p, ref, n, phi, 1.0, 2)) return 6;
    for (int i = 0; i < n; i++) printf("%.17g\n", phi[i]);
    return 0;
}

int main(int argc, char **argv) {
    if (argc != 2) return 7;
    if (!strcmp(argv[1], "profile")) return profile();
    if (!strcmp(argv[1], "height")) return height();
    if (strcmp(argv[1], "depth")) return 8;
    double y, pressure;
    int status;
    while ((status = scanf("%lf%lf", &y, &pressure)) == 2) {
        if (!(fabs(y) <= 90 && pressure >= 0 && pressure <= 10000)) return 9;
        printf("%.17g\n", -gsw_z_from_p(pressure, y, 0, 0));
    }
    return status == EOF && !ferror(stdin) && !ferror(stdout) ? 0 : 10;
}
