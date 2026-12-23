# Methodology

## Rural definition
A county is **rural** when its 2023 USDA Rural-Urban Continuum Code is 4 to 9 (nonmetro). Nonmetro counties are split into **metro-adjacent** (4, 6, 8) and **remote** (5, 7, 9).

## Which ERs count
Only general acute care hospitals, Critical Access Hospitals and Rural Emergency Hospitals count, plus the ERs added below. Psychiatric, children's, VA and DoD hospitals are excluded. "ED" starts from CMS `Emergency Services = Yes`, with corrections in [er_corrections.csv](../data/reference/er_corrections.csv). Each row gives the reason and the evidence:

| Correction | ERs | Why |
|---|---:|---|
| Marked "no emergency services", but reports 1,000+ ER visits a year | 150 | CMS measure OP_22 |
| Critical Access Hospital marked "no emergency services" | 13 | These hospitals must provide 24-hour emergency care (42 CFR 485.618) |
| Indian Health Service hospital marked "no emergency services" | 2 | IHS lists a 24-hour ER |
| Open ER missing from the list | 50 | It shares another hospital's license or stands alone. 40 are in North Carolina and 7 just across its borders, because only that state was checked in full |

## Distance to care
- Hospital location = street address from the Census geocoder where it matched, otherwise the center of the town or ZIP code ([hospital_locations.csv](../data/reference/hospital_locations.csv)).
- Distance = straight-line (great-circle) miles to the nearest hospital, across state lines. The DuckDB build uses the haversine formula (`etl.miles_between`); the SQL Server build uses `geography::STDistance`. They differ by well under 1%.

## Counting people more than 30 miles from an ED
1. Take every Census block group (about 242,000 neighborhoods of roughly 1,400 people) and its 2020 center of population.
2. Measure the distance from that point to every ER and keep the nearest (`dw.fact_block_group_access`).
3. Scale the 2020 populations so each county adds up to its 2019-2023 ACS total.
4. Add up the people in rural counties whose block group is more than 30 miles from its nearest ER.

Average miles to an ED is worked out the same way. Everyone in a block group is treated as living at its center, so the result is an estimate: 403,362 at 30 miles, 541,571 at 28 and 330,870 at 32.

**County-level measures.** `nearest_ed_miles`, the care desert flag and the Access Gap Score use one point per county, the Census internal point. They describe the county, not each resident.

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
Rural county **and** nearest ED more than 30 miles from the county center **and** inside a geographic or population primary care HPSA.

## Limitations
- Straight-line distance understates real drive time, most in mountain and frontier areas.
- County-level measures hide variation inside large counties (for example in Texas and the West).
- Town and ZIP code centers can be several miles off in large rural areas.
- The CMS file lists hospitals by Medicare license, so ERs that share a license can be missing. This was checked in full only in North Carolina.
- HPSA designations reflect what states applied for, so they can understate real shortages. At the same time, a county is flagged when any part of it or any population group in it is designated, so the share of people in shortage areas is overstated.
- Alaska boroughs and census areas are very large and rank at the top largely because of distance; read their mileage as approximate.
