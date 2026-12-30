# January in the subtropical North Atlantic

[简体中文](regional.zh-CN.md) · [Argo sample](regional.json) · [January climatology](woa-january.json) · [Calculation](../src/regional-stats.js)

How did January temperatures in the sampled water column differ between 2005–2014 and 2015–2024? At **100 dbar**, the mean temperature anomaly rose from **−0.285 °C** to **+0.499 °C**. The comparison uses 20 Januaries, 157 profiles from 106 Argo floats and the same four geographic cells each year. Each cell contributes only one or two profiles per January. The difference describes these samples.

## Reading the comparison

An anomaly is the in situ temperature at a profile minus the January temperature expected at that location and depth from NOAA's World Ocean Atlas 2023 (WOA23), using its 1991–2020 normal. A positive anomaly means warmer than this local reference. The last column gives the later period minus the earlier period, calculated before rounding.

| Sea pressure (dbar) | Valid profiles, both periods | 2005–2014 anomaly (°C) | 2015–2024 anomaly (°C) | Difference (°C) |
|---:|---:|---:|---:|---:|
| 10 | 147 | −0.151 | +0.405 | +0.556 |
| 50 | 152 | −0.128 | +0.436 | +0.564 |
| 100 | 156 | −0.285 | +0.499 | +0.784 |
| 200 | 155 | −0.118 | +0.294 | +0.412 |
| 500 | 153 | −0.030 | +0.115 | +0.145 |
| 1,000 | 146 | −0.039 | +0.073 | +0.112 |

**Why check both temperature and anomaly?** At 500 dbar, the in situ temperature difference is −0.020 °C, while the anomaly difference is +0.145 °C. The floats sampled different locations within each cell. Even with a fixed atlas, the reference temperatures sampled in the two periods can differ. Here their weighted mean was about 0.165 °C lower in the later period.

## How the profiles were selected

The study area spans 70°W to 50°W and 20°N to 30°N. Lines at 60°W and 25°N divide it into four cells. IDs 0–3 run southwest, southeast, northwest and northeast. Each cell includes its western and southern boundaries and excludes its eastern and northern boundaries. We chose the area and month for consistent float coverage across years, before examining temperatures.

1. The [GDAC core profile index](https://data-argo.ifremer.fr/ar_index_global_prof.txt.gz) dated 2026-12-24 yielded **1,756** candidate files for January UTC in 2005–2024. We considered only ascending, delayed-mode core profiles. In `coverage`, `profiles` counts candidate files and `candidates` counts distinct float IDs per year and cell, before checking the files.
2. Within each year we processed cells with the fewest distinct floats first, breaking ties by cell ID. We ranked floats by ascending SHA-256 bytes of the UTF-8 string `year.cell.WMO` (e.g. `2005.0.4900589`). For each float we chose the profile nearest 16 January at 12:00 UTC, breaking ties by path. Once tried, a float was ineligible elsewhere that year, even if rejected.
3. We took up to two floats per cell and filled vacancies in successive rounds, following the same order. Of **227** files examined, 68 had no usable target level and two failed time or position checks. We retained profiles with partial coverage. The sample has seven profiles in each of 2007, 2011 and 2024 and eight in each other year.

For each retained profile, append `path` to the [GDAC data root](https://data-argo.ifremer.fr/dac/) to find the NetCDF file. Compare its bytes with `sha256` before reproducing a result. GDAC can revise files in place. The index snapshot used here had SHA-256 `583b7f49bb82a7141672314f09de5c7198a0781aa461ecff571d7ec007810897`.

## From observations to comparable levels

- **Quality control.** We used primary profile 0, requiring time and position QC 1. At each level the adjusted pressure, temperature and practical salinity had to be present together, each with QC 1 and a nonnegative reported error below 99999. We required increasing pressure, 0–10,000 dbar, −2.5 to 40 °C and practical salinity 2–41. We checked the GSW oceanographic validity range at source and target levels. The retained profiles contributed 55,732 usable source levels.
- **Standard pressures.** At each usable level, [GSW-C](https://github.com/TEOS-10/GSW-C/commit/585a98b) converts practical salinity and ITS-90 in situ temperature to Absolute Salinity and Conservative Temperature using measured pressure and position. We use an exact pressure match when available. Otherwise we interpolate these two quantities linearly in pressure only between consecutive original levels no more than 100 m apart, with both levels valid. We never extrapolate or bridge a rejected level.
- **Derived values.** At the target pressure GSW-C converts back to in situ temperature and computes seawater properties. Depth is positive downward, from pressure and latitude with zero dynamic height anomaly and sea surface geopotential. In `levels`, `source` holds zero-based NetCDF level indices. Of 942 slots, 487 match one source level and 422 use two adjacent levels. The remaining 33 are `null`.
- **Local reference.** The [NOAA January field](https://www.ncei.noaa.gov/data/oceans/woa/WOA23/DATA/temperature/ascii/decav91C0/1.00/woa23_decav91C0_t01an01.dat.gz) is the 1° objectively analyzed in situ temperature (`t_an`). The subset spans 47 standard depths from 0 to 1,000 m. We interpolate linearly along longitude, latitude and actual depth. A point outside the grid or a missing corner with positive weight leaves the reference and anomaly empty. All 909 valid levels here matched a reference.

For example, [float 4900589, cycle 4](https://data-argo.ifremer.fr/dac/aoml/4900589/profiles/D4900589_004.nc) on 16 January 2005 brackets 100 dbar with levels 15 and 16. The corresponding depth is 99.36 m. In situ temperature is 25.243 °C and the January reference is 24.818 °C, giving an anomaly of +0.425 °C. Conservative Temperature is 25.149 °C and is reported separately.

| Profile field | Meaning |
|---|---|
| `p`, `z` | Sea pressure (dbar), depth (m) |
| `t90`, `t`, `s` | In situ temperature (°C), Conservative Temperature (°C), Absolute Salinity (g/kg) |
| `rho`, `sigma`, `c` | In situ density (kg/m³), potential density anomaly at 0 dbar (kg/m³), sound speed (m/s) |
| `alpha`, `beta` | Thermal expansion coefficient (1/K), saline contraction coefficient (kg/g) |

## Regional averages and limits

For each pressure and variable, average the valid profiles equally within each cell and year. Combine all four cell means by spherical area, proportional to longitude span times the difference between the sines of the northern and southern latitudes. Each southern cell contributes about 25.51% and each northern cell 24.49%. A missing cell leaves that year's regional value empty. Average complete years equally within each period. A period with no complete years has no mean or difference. All six pressures here have full four-cell coverage for all 20 Januaries.

The regional averages depend on which floats were available, where they sampled and which levels passed quality control. Four floats appear in both decades. January samples cannot establish a full-year trend, statistical significance or cause. WOA23 overlaps the observation years and may incorporate related observations. We use it as a climatological reference. The following numerical checks cannot independently establish the accuracy of the observations.

- We checked nine GSW-C functions against 98 official reference cases each and reconstructed all 909 valid target values from the indexed source levels.
- We compared the WOA23 subset against NOAA's [CSV distribution](https://www.ncei.noaa.gov/data/oceans/woa/WOA23/DATA/temperature/csv/decav91C0/1.00/woa23_decav91C0_t01an01.csv.gz). All 94 missing cells agreed. The 12,314 valid grid values agreed within 0.00050 °C at the two formats' different decimal precision. A separate calculation checked reference matching and regional averages from the original ASCII field.

## Sources and acknowledgments

- The [International Argo Program](https://argo.ucsd.edu/data/acknowledging-argo/) and its national partners collected and freely provided the observations. Argo is part of the Global Ocean Observing System. Argo (2000), [Argo GDAC float data and metadata](https://doi.org/10.17882/42182), SEANOE.
- Reagan, J. R. et al. (2023), [World Ocean Atlas 2023](https://www.ncei.noaa.gov/products/world-ocean-atlas), NOAA NCEI. DOI `10.25921/va26-hv25`. January 1991–2020 temperature normal, 1° grid, 0–1,000 m, 19.5–30.5°N and 70.5–49.5°W including interpolation margins. Accessed 2026-12-25 UTC. [Temperature fields](https://www.ncei.noaa.gov/access/world-ocean-atlas-2023/bin/woa23.pl?parameterOption=t).
- McDougall, T. J. and P. M. Barker (2011), [Getting started with TEOS-10 and the Gibbs Seawater (GSW) Oceanographic Toolbox](https://www.teos-10.org/software.htm), SCOR/IAPSO WG127, ISBN 978-0-646-55621-5.
