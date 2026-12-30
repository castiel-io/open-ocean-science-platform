/* Convert measured SP, t90 to SA, CT (mode 0), or evaluate a target
 * already interpolated in SA, CT (mode 1). Positive depth down.
 * The caller checks all source files before building and running this tool. */
#include "gswteos-10.h"

int main(void) {
    int mode, count;
    double u, v, p, lon, lat;
    while ((count = scanf("%d%lf%lf%lf%lf%lf", &mode, &u, &v, &p, &lon, &lat)) == 6) {
        if (mode < 0 || mode > 2) return 2;
        const double sa = mode == 1 ? u : gsw_sa_from_sp(u, p, lon, lat);
        const double ct = mode == 1 ? v : gsw_ct_from_t(sa, v, p);
        if (!gsw_infunnel(sa, ct, p)) {
            puts("outside");
            continue;
        }
        printf("%.17g %.17g %.17g %.17g %.17g %.17g %.17g %.17g %.17g",
               sa, ct, -gsw_z_from_p(p, lat, 0, 0), gsw_t_from_ct(sa, ct, p),
               gsw_rho(sa, ct, p), gsw_sigma0(sa, ct), gsw_sound_speed(sa, ct, p),
               gsw_alpha(sa, ct, p), gsw_beta(sa, ct, p));
        if (mode == 2) {
            /* Separately quantify the 75-term approximation on measured inputs. */
            printf(" %.17g %.17g", gsw_rho_t_exact(sa, v, p), gsw_sound_speed_t_exact(sa, v, p));
        }
        putchar('\n');
    }
    return count == EOF && !ferror(stdin) ? 0 : 1;
}
