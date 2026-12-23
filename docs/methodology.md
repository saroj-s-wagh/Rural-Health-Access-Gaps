# Methodology

## Rural definition
A county is **rural** when its 2023 USDA Rural-Urban Continuum Code is 4 to 9 (nonmetro). Nonmetro counties are split into **metro-adjacent** (4, 6, 8) and **remote** (5, 7, 9).

## Distance to care
- Hospital location = centroid of the hospital's ZIP code area (Census ZCTA). CMS does not publish coordinates.
- County location = Census county internal point.
- Distance = straight-line (great-circle) miles, nearest hospital across state lines. The DuckDB build uses the haversine formula (`etl.miles_between`); the SQL Server build uses `geography::STDistance`. They differ by well under 1%.
- Only general acute care hospitals, Critical Access Hospitals and Rural Emergency Hospitals count. Psychiatric, children's, VA and DoD hospitals are excluded.
- "ED" = CMS `Emergency Services = Yes`.

## Access Gap Score (0 to 100, higher = worse)
Equal-weight average of national percentile ranks for 8 indicators:

| Indicator | Direction |
|---|---|
| Miles to nearest ED | more = worse |
| Miles to nearest hospital | more = worse |
| Highest primary care HPSA score | higher = worse (0 if no HPSA) |
| Highest mental health HPSA score | higher = worse (0 if no HPSA) |
| Hospital closures since 2005 | more = worse |
| % uninsured | higher = worse |
| % in poverty | higher = worse |
| % households with no vehicle | higher = worse |

Counties are split into 5 tiers (quintiles) from Severe to Minimal gap. Weights are a transparent starting point, not an official index; change them in `rpt.vw_county_access_score`.

## Care desert
Rural county **and** nearest ED more than 30 miles away **and** inside a geographic or population primary care HPSA.

## Limitations
- Straight-line distance understates real drive time, most in mountain and frontier areas.
- County averages hide variation inside large counties (for example in Texas and the West).
- ZIP centroids can be several miles off for large rural ZIP codes.
- The CMS hospital file lists Medicare-enrolled hospitals shown on Care Compare; a few small facilities may be missing.
- HPSA designations reflect what states applied for, so they can understate real shortages. At the same time, a county is flagged when any part of it or any population group in it is designated, so the share of people in shortage areas is overstated.
- Alaska boroughs and census areas are very large and rank at the top largely because of distance; read their mileage as approximate.
