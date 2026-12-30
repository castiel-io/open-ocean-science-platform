/* Independent TEOS-10 reference. Build only with the pinned GSW-C inputs. */
#include <math.h>
#include <stdio.h>
#include "gswteos-10.h"

int main(void) {
    double p, lat, sp, t, lon;
    int water, fields;
    while ((fields = scanf("%d%lf%lf%lf%lf%lf", &water, &p, &lat, &sp, &t, &lon)) == 6) {
        const double depth = -gsw_z_from_p(p, lat, 0, 0);
        if (water == 0) {
            printf("%.17g\n", depth);
            continue;
        }
        if (water != 1) return 2;
        const double sa = gsw_sa_from_sp(sp, p, lon < 0 ? lon + 360 : lon, lat);
        const double ct = gsw_ct_from_t(sa, t, p);
        const double pt = gsw_pt0_from_t(sa, t, p);
        if (!gsw_infunnel(sa, ct, p)) return 3;
        printf("%.17g %.17g %.17g %.17g %.17g %.17g\n",
               depth, sa, ct, gsw_sigma0(sa, ct), gsw_rho(sa, ct, p),
               gsw_o2sol_sp_pt(sp, pt));
    }
    return fields == EOF && !ferror(stdin) ? 0 : 1;
}
