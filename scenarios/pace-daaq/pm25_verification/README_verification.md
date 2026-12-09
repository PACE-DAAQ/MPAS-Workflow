# Independent surface PM2.5 data for verifying r6 (21 Jul – 15 Sep 2024)

Prepared 2026-12-03. Working files: `/glade/derecho/scratch/syha/pm25_verif/` (scripts `inv_openaq.py`, `overlap.py`, `temp.py`, `final.py`; downloaded public data in `raw/`, 3.1 GB).

## 1. What the assimilated OpenAQ files contain

- Files: `/glade/campaign/ncar/nmmm0081/input/obs/openaq_sfcpm/YYYYMMDDHH/openaq_sfcpm_obs_*.h5`, written by `openaq2ioda.py` (`/glade/work/swei/projects/PrepIODAobs/converters/`) from the public OpenAQ S3 archive (`openaq-data-archive`). The files carry no provider field; `stationIdentification` is the OpenAQ `location_id`, and the station list is `/glade/work/swei/data/RawOBS/OpenAQ/20260528.openaq.locations.csv` (name, id, lat, lon, sensor id only).
- The files are **global, not North American**. For 21 Jul – 15 Sep: 5,632 PM2.5 sites, 29,000 PM2.5 records per 6-h cycle on average (23,000–34,900), 99 % with PreQC = 0. Only **1,419 sites** are in North America; the rest are mainly in East Asia (~1,800), Europe (~1,650) and South America.
- **North American provider = AirNow.** Of the 1,419 sites, 1,362 lie within 1 km of an AirNow PM2.5 monitor (1,353 within 100 m), and 1,276 match the AirNow site name (names are truncated to 20 characters, as in AirNow). By AirNow country: US 1,143, Canada 202 (provincial networks via AirNow), Mexico 16. The remaining 57 are mostly Mexican SINAICA stations and French Caribbean stations, plus a few new US sites.
- **No low-cost sensors.** The station list contains no PurpleAir, Clarity, AirGradient or QuantAQ locations.
- Consequence: AQS continuous FEM data and the Canadian provincial/NAPS continuous data are the same instruments that OpenAQ repackages, and cannot be used as independent data. Permanent AirNow monitors are essentially all in the files (13 of 1,019 AirNow PM2.5 sites sampled on four hours were >5 km from an OpenAQ site, 2 of them west of 100°W).

## 2. Candidate independent sources

Overlap is measured as the distance from each candidate site to the nearest OpenAQ site that reported PM2.5 in the window. "Independent" below means >5 km from any assimilated site.

| Source | Resolution | Sites in window (N. Am.) | Independent (>5 km) | of which W of 100°W | Access / cost | Notes |
|---|---|---|---|---|---|---|
| **IMPROVE** (AQS 88502, Module A gravimetric) | 24 h, every 3rd day (19 dates) | 147 | **112** | **82** | Free (AQS AirData files, or FED at CIRA) | 1,499 independent western samples, ~80 sites per sample date. Mostly rural/remote; median 3.9, 99th percentile 42 µg m⁻³. 30 IMPROVE sites are colocated (<1 km) with OpenAQ sites and should be excluded. |
| **USFS AirFire temporary monitors** (AIRSIS, WRCC EBAMs) | 1 h | 135 deployments with ≥24 h of data | **125** | **125** | Free (AirFire S3 exports / AirMonitor) | Deployed at active fires: CA 59, CO 30, ID 16, OR 12, MT 7, WA 5, NM 4. Half carry an AirNow tag, yet they are not in the OpenAQ files. Median record 792 h (AIRSIS) and 199 h (WRCC). Fire-adjacent siting gives large representativeness error at model grid scale. |
| **AQS FRM/non-FRM filter** (88101/88502, 24 h) | 24 h, 1-in-1 to 1-in-6 | 402 sites | **76** | 11 | Free (AQS AirData) | 296 of the 399 88101 filter sites are within 1 km of an OpenAQ site. Those are an independent instrument but not independent in space. |
| **AQS continuous not in AirNow/OpenAQ** | 1 h | 1,092 sites | **46** | 21 | Free (AQS AirData) | Mostly a few sites per state (CA 7, CO 4). |
| **CSN** (speciation) | 24 h, 1-in-3/1-in-6 | 13 in AQS mass files | 0 | 0 | Free | Urban sites: 12 of 13 within 1 km of an OpenAQ site, none >5 km. Useful for species composition, not as independent PM2.5 mass. |
| **PurpleAir** (EPA/Barkjohn correction) | 2 min to 1 h | Thousands (dense in the West) | All (not in OpenAQ files) | Thousands | **Paid** API (points per row and field; historical queries one sensor at a time) | The only dense independent hourly source. Needs the smoke-regime correction (Barkjohn et al. 2021, extended correction for >~300 µg m⁻³) plus sensor QC. Cost not quantified here. |
| **NAPS integrated filters** (Canada) | 24 h, typically 1-in-3 or 1-in-6 | Not checked | Unknown | Unknown | Free (ECCC Data Mart) | NAPS continuous data are in OpenAQ via AirNow. I could not confirm whether the 2024 integrated data are released, because the Data Mart directory listing is rendered by JavaScript. |
| State low-cost networks | varies | Not surveyed | — | — | varies | Most western states use PurpleAir or Clarity, so this is covered by the PurpleAir row. |

The combined list of 359 independent sites (239 west of 100°W) is in `/glade/derecho/scratch/syha/pm25_verif/independent_pm25_sites_0721_0915.csv`.

## 3. Recommendation

1. **Primary set, free and independent: IMPROVE plus the AirFire temporary monitors, restricted to sites >5 km from any OpenAQ site.** West of 100°W this gives 82 IMPROVE sites (about 1,500 daily samples through 15 Sep, 1,100 through 31 Aug) and 125 hourly fire-deployed monitors. The two are complementary. IMPROVE samples the regional, background-to-moderate smoke away from cities on a regular schedule. The temporary monitors sample the near-fire, high-concentration regime that IMPROVE rarely captures (only 25 IMPROVE samples exceed 35 µg m⁻³).
2. **Secondary, mainly eastern and urban:** the 76 AQS filter sites and 46 AQS continuous sites that are >5 km from OpenAQ.
3. **This is enough for daily-mean and regional statistics over western North America**, but it is thin for hourly, urban-scale verification away from fires. If hourly statistics over western cities are needed, the choices are PurpleAir (paid, dense) or withholding a subset of western OpenAQ sites from r6. With ~674 assimilated western sites, a 10 % withheld set (~65 sites, stratified by region) would cost little information. However, it changes the assimilated observation set, so it must be decided before r6 launches.

### Points for the verification design

- IMPROVE and FRM values are local-midnight 24-h means. Verify against daily means of hourly forecasts in local standard time.
- EBAM data from temporary monitors are not FEM. Apply the AirFire QC flags and screen values above ~1,000 µg m⁻³.
- Keep the 5 km exclusion (or use the model mesh spacing, if larger) so that the verification sites are not informed by an assimilated neighbour within one grid cell.
- AQS 88101 continuous and AirNow are the same instruments. The QA-validated AQS version is still not independent of what r6 assimilates.

Sources: [OpenAQ providers](https://docs.openaq.org/resources/providers), [EPA AQS AirData file formats](https://aqs.epa.gov/aqsweb/airdata/FileFormats.html), [PurpleAir API pricing](https://community.purpleair.com/t/api-pricing/4523), [PurpleAir research considerations](https://community.purpleair.com/t/research-considerations/9144), [NAPS open data](https://open.canada.ca/data/en/dataset/1b36a356-defd-4813-acea-47bc3abd859b).

## 4. Decision (SH, 2026-12-03) and the withheld set

SH chose IMPROVE plus the AirFire fire monitors, **and** a ~10 % spatially stratified withheld subset of the OpenAQ sites, fixed before launch and applied globally.

Independent ground data outside North America are thin. SPARTAN (~20–30 filter sites, CC BY 4.0) is partly connected to OpenAQ, and its 2024 release is not confirmed. EMEP PM2.5 sites in Europe largely report through EEA e-reporting, which OpenAQ ingests. Neither overlap was quantified here. The withheld set therefore provides the verification everywhere outside western North America, and it adds hourly urban coverage there.

**Method** (`/glade/derecho/scratch/syha/pm25_verif/withhold.py`):
- Sites within 1 km of each other are grouped and withheld together, so no withheld site has an assimilated twin at the same location.
- Only sites with at least half of the possible hourly records for 21 Jul – 15 Sep are eligible.
- Within each region, eligible groups are ordered along a serpentine path through 2° cells, and every k-th site is taken.

**Files** (`/glade/derecho/scratch/syha/pm25_verif/withheld/`):
- `openaq_pm25_withheld_r6.csv`: stationIdentification (OpenAQ location_id), lat, lon, region, name, record count, distance to the nearest assimilated site.
- `openaq_pm25_withheld_r6_filter.yaml`: a UFO `BlackList` filter on `MetaData/stationIdentification is_in [...]` for the `openaq_pm25_gocart` obs filters. String `is_in` is supported by the r5 bundle's UFO (`processWhere.cc`, `isInString`). H(x) is still computed for withheld sites, so OmB and OmA come out in the feedback files with rejected QC.
- `withheld_counts_by_region.csv`

| Region | Sites | Withheld | % | Median distance to nearest assimilated site (km) | Withheld with an assimilated site <5 km away (%) | 2° cells with a withheld site / all cells |
|---|---|---|---|---|---|---|
| N America west (<100°W) | 674 | 68 | 10.1 | 25.5 | 7 | 51/131 |
| N America east | 745 | 76 | 10.2 | 35.4 | 4 | 63/151 |
| C/S America and Caribbean | 150 | 19 | 12.7 | 5.8 | 37 | 11/31 |
| Europe | 1,861 | 224 | 12.0 | 10.9 | 36 | 91/187 |
| East Asia | 1,840 | 202 | 11.0 | 4.3 | 56 | 33/52 |
| South and Southeast Asia | 180 | 19 | 10.6 | 25.1 | 37 | 11/37 |
| Africa and Middle East | 73 | 10 | 13.7 | 663.7 | 20 | 9/27 |
| Oceania | 109 | 11 | 10.1 | 11.9 | 27 | 9/24 |
| **Total** | **5,632** | **629** | **11.2** | 9.4 | 35 | |

Notes:
- In East Asia and Europe, many withheld sites have an assimilated neighbour within 5 km. Their scores measure how well the analysis interpolates within dense urban networks. Use the subset with `nearest_assimilated_km > 5` for statistics that should be independent at grid scale.
- Africa, the Middle East and Oceania have only 10–11 withheld sites each. Treat them as case checks, not regional statistics.
- Scratch is purged after inactivity. Copy the list into the r6 configuration before launch.
