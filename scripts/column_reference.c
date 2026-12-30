/* A line-oriented bridge to the pinned GSW-C release. Inputs are numeric.
 * Each line begins with its ordinal, echoed to detect drops or reordering. */
#include "gswteos-10.h"

static int point(void) {
    double sp, t, p, lon, lat;
    if (scanf("%lf%lf%lf%lf%lf", &sp, &t, &p, &lon, &lat) != 5) return 0;
    if (!isfinite(sp + t + p + lon + lat) || sp < 0.0 || p < 0.0 ||
        fabs(lat) > 90.0 || fabs(lon) > 180.0) return 0;
    double sa = gsw_sa_from_sp(sp, p, lon < 0.0 ? lon + 360.0 : lon, lat);
    double ct = gsw_ct_from_t(sa, t, p);
    if (!(fabs(sa) < GSW_ERROR_LIMIT && fabs(ct) < GSW_ERROR_LIMIT)) return 0;
    printf(" %.17g %.17g %.17g %.17g %.17g %.17g %d\n",
           sa, ct, gsw_rho(sa, ct, p), gsw_sound_speed(sa, ct, p),
           -gsw_z_from_p(p, lat, 0.0, 0.0), gsw_sigma0(sa, ct), gsw_infunnel(sa, ct, p));
    return 1;
}

static int pair(void) {
    double p[2], sa[2], ct[2], lat[2], n2, pm, v, alpha, beta;
    if (scanf("%lf%lf%lf%lf%lf%lf%lf", &lat[0], &p[0], &sa[0], &ct[0],
              &p[1], &sa[1], &ct[1]) != 7) return 0;
    if (!isfinite(lat[0] + p[0] + p[1] + sa[0] + sa[1] + ct[0] + ct[1]) ||
        fabs(lat[0]) > 90.0 || p[0] < 0.0 || p[1] <= p[0]) return 0;
    lat[1] = lat[0];
    gsw_nsquared(sa, ct, p, lat, 2, &n2, &pm);
    double s = (sa[0] + sa[1]) / 2.0, t = (ct[0] + ct[1]) / 2.0;
    gsw_specvol_alpha_beta(s, t, pm, &v, &alpha, &beta);
    printf(" %.17g %.17g %.17g %.17g %.17g %.17g %.17g %d\n", n2, pm,
           gsw_grav(lat[0], p[0]), gsw_grav(lat[1], p[1]),
           v, alpha, beta, gsw_infunnel(s, t, pm));
    return 1;
}

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    int points = strcmp(argv[1], "points") == 0;
    if (!points && strcmp(argv[1], "pairs") != 0) return 2;
    int index, expected = 0, status;
    while ((status = scanf("%d", &index)) == 1) {
        if (index != expected++) return 3;
        printf("%d", index);
        if (!(points ? point() : pair())) return 4;
    }
    return status == EOF && !ferror(stdin) && !ferror(stdout) && expected > 0 ? 0 : 5;
}
