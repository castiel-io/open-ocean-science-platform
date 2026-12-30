/* Compile against the verified GSW-C source, independently of MoonBit. */
#include "gswteos-10.h"

int main(void) {
    double sp, t, p, lon, lat;
    int read;
    while ((read = scanf("%lf%lf%lf%lf%lf", &sp, &t, &p, &lon, &lat)) == 5) {
        const double sa = gsw_sa_from_sp(sp, p, lon < 0 ? lon + 360 : lon, lat);
        const double ct = gsw_ct_from_t(sa, t, p);
        if (!gsw_infunnel(sa, ct, p)) return 2;
        printf("%.17g %.17g %.17g %.17g %.17g\n", sa, ct, gsw_rho(sa, ct, p),
               gsw_sound_speed(sa, ct, p), -gsw_z_from_p(p, lat, 0, 0));
    }
    return read == EOF && !ferror(stdin) ? 0 : 1;
}
