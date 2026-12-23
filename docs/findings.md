# Findings

Results from the corrected run (DuckDB pipeline, December 23, 2026). Raw query outputs are in [results/](results/). Each section names the query in `sql/duckdb/06_findings_queries.sql` (Q1 to Q11) that produced it. Data limitations are listed at the end and should be read with the numbers.

## Headline
**About 400,000 rural Americans live more than 30 miles (straight line) from the nearest emergency department.** That is 0.9% of the 46 million people in rural counties, but the burden is very uneven: in Alaska it is 29% of rural residents, in Nevada about 10% and in Arizona about 7%. (Q2, Q3)

The count is an estimate. It depends on the cutoff (Q10):

| Cutoff | Rural residents beyond it |
|---|---:|
| 28 miles | 541,571 |
| **30 miles** | **403,362** |
| 32 miles | 330,870 |

## What changed in the December 23 correction

| Number | First version | Corrected |
|---|---:|---:|
| Rural residents more than 30 miles from an ED | 1.32 million (2.9%) | **about 400,000 (0.9%)** |
| Care desert counties | 127 in 27 states | **105 in 23 states** |
| Population of care desert counties | 1.29 million | **1.02 million** |
| Miles to nearest ED, remote rural / metro | 11.4 / 6.9 | **8.0 / 4.3** |
| Alaska, share of rural residents beyond 30 miles | 63% | **29%** |

1. **People were counted by whole county.** If the center of a county was more than 30 miles from an ED, everyone in the county was counted, even people living next to a hospital. People are now counted by Census block group, a neighborhood of roughly 1,400 people. This is the larger effect.
2. **The hospital list was missing working ERs.** The CMS list marks 165 hospitals as having no emergency services although they have an ER, and it leaves out ERs that share another hospital's license. Example: Orangeburg County, SC (83,531 people) was called a care desert, but its hospital has a 24-hour ER.
3. **136 hospitals had no location and were skipped.** Hospitals are now placed by street address where possible.

## 1. Rural residents live farther from emergency care (Q1)
Average straight-line distance from where residents live to the nearest emergency department:

| County type | Counties | Population | Miles to nearest ED | Uninsured | Age 65+ |
|---|---:|---:|---:|---:|---:|
| Remote rural | 913 | 14.8 M | **8.0** | 9.6% | 20.1% |
| Metro-adjacent rural | 1,057 | 31.3 M | **7.6** | 9.2% | 20.1% |
| Metro | 1,252 | 289.6 M | **4.3** | 8.4% | 16.2% |

Residents of remote rural counties live **almost twice as far** from an ED as metro residents, and these counties are also older and more often uninsured. The average hides a long tail: the centers of five Alaska census areas and boroughs are more than 150 miles from any ED.

## 2. Distance is a Western and frontier problem (Q3)
Share of rural residents more than 30 miles from an ED, top 10 states:

| State | Rural residents | 30+ miles from ED | Share |
|---|---:|---:|---:|
| Alaska | 238,670 | 68,746 | **28.8%** |
| Nevada | 232,333 | 22,075 | 9.5% |
| Arizona | 340,160 | 22,415 | 6.6% |
| Montana | 494,182 | 20,692 | 4.2% |
| Wyoming | 399,365 | 16,212 | 4.1% |
| North Dakota | 306,252 | 12,377 | 4.0% |
| New Mexico | 698,183 | 26,364 | 3.8% |
| Utah | 401,587 | 12,931 | 3.2% |
| Florida | 662,029 | 19,017 | 2.9% |
| Texas | 2,916,759 | 59,859 | 2.1% |

Alaska (about 69,000) and Texas (about 60,000) have the most rural residents beyond 30 miles.

**A note on Alaska.** Alaska's boroughs and census areas dominate the top of the national Access Gap ranking (for example Hoonah-Angoon, Prince of Wales-Hyder and Bethel census areas). This is partly real: many Alaska communities have no road connection to a hospital. It is also partly a method effect: these areas are enormous, the score measures distance from a single point per county, and small tribal and village clinics that provide emergency care may not appear in the CMS hospital file. Read Alaska results as "very remote" rather than as precise mileage; lower-48 counties are more comparable with each other.

## 3. 105 rural counties are care deserts (Q5, Q6, Q11)
A care desert here is a rural county with no ED within 30 miles of its center that also has a primary care shortage designation. **105 counties in 23 states meet this definition. About 1.02 million people live in them.** Not all of those people are far from care: about 254,000 live more than 30 miles from an ED.

- Texas has the most care desert counties (20), followed by Alaska (18), Nebraska (10) and New Mexico (7).
- Alaska (68,000) and Texas (47,000) have the most care desert residents who live more than 30 miles from an ED.

| Group | Counties | Uninsured | Age 65+ | Poverty | Median household income |
|---|---:|---:|---:|---:|---:|
| Care desert | 105 | **12.1%** | 23.0% | 14.3% | $62,059 |
| Other rural | 1,865 | 9.7% | 21.0% | 15.6% | $59,664 |

Care desert counties are **less insured**, by 2.4 points. That gap holds when counties are weighted by population (12.1% vs 9.3%). The age gap does not: it is 2 points when every county counts equally, but nearly disappears by population (20.7% vs 20.1%), because it comes from very small counties. The poverty and income gap runs slightly the other way, so distance in these counties is not simply a stand-in for low income.

## 4. Shortage designations are nearly universal in rural counties (Q7)
**92% of remote rural counties and 90% of metro-adjacent rural counties have both a primary care and a mental health shortage designation, compared with 71% of metro counties.**

This counts a county when any geographic or population HPSA touches it, including designations that cover only part of the county or one population group (for example low-income residents). It shows how widespread shortage designations are, but it overstates the share of people who live inside a shortage area. See Limitations.

## 5. Texas deep dive: the South Texas border leads (Q8)
The 15 Texas counties with the highest Access Gap Scores are all in the national Severe tier (top fifth of all counties).

| Rank | County | Type | Population | Score |
|---:|---|---|---:|---:|
| 1 | Zapata | Rural, metro-adjacent | 13,855 | 80.3 |
| 2 | Brooks | Rural, remote | 6,987 | 77.1 |
| 3 | Duval | Rural, remote | 9,824 | 76.5 |
| 4 | Jim Hogg | Rural, metro-adjacent | 4,797 | 75.5 |
| 5 | Starr | Rural, metro-adjacent | 65,809 | 74.3 |
| 6 | Shelby | Rural, remote | 24,108 | 74.2 |
| 7 | Pecos | Rural, remote | 14,983 | 73.9 |
| 8 | Zavala | Rural, remote | 9,532 | 73.7 |
| 9 | Presidio | Rural, remote | 6,043 | 73.2 |
| 10 | Robertson | Metro | 16,973 | 69.0 |

Seven of the top ten (Zapata, Brooks, Duval, Jim Hogg, Starr, Zavala, Presidio) are South Texas or border counties, where distance to care overlaps with high uninsured and poverty rates. Three metro counties (Robertson, Bowie, Webb) also rank in the state's top 15, so a metro label does not guarantee access.

## 6. Hospital closures: not yet measured (Q4, Q9)
The UNC Sheps Center closure list has not been loaded yet, so closures count as zero for every county in this run. The closure trend and the Texas closure table will be added once the list is in `data/reference/rural_hospital_closures.csv`. Closures are one of the 8 score indicators, so adding them will move some county rankings.

## Policy relevance
The results point to where Rural Emergency Hospital conversions, telehealth for behavioral health, and workforce programs such as National Health Service Corps placements would reach the most people: the frontier West and Alaska for distance, and South Texas, where distance, lack of insurance and poverty overlap.

## Limitations of this run
- **Closures empty** (see section 6).
- **The ER list may still have gaps.** ERs that share another hospital's license were checked in full only in North Carolina, where adding 40 of them did not change the count of rural residents beyond 30 miles. Elsewhere, web searches covered some of the largest remaining gaps. One more missing ER would lower the 400,000 by about 18,000 at most.
- **Hospital locations:** 635 of the 4,428 ERs are placed at the center of their town or ZIP code instead of their street address. Three ERs, in Connecticut, Puerto Rico and the U.S. Virgin Islands, have no coordinates and are left out.
- **Straight-line distance** understates drive time.
- **Two ways of measuring.** Counts of people use block groups. The care desert flag, the map and the Access Gap Score still use one point per county, which is least accurate in very large counties (Alaska, the West).
- **Mixed years:** late 2026 ER list, 2020 Census locations, 2019-2023 population totals.
- **HPSA flags are county-level:** a county counts as a shortage county if any part of it, or any population group in it, is designated.
- The Access Gap Score is a project-built, equal-weight index, not an official measure.

![Overview](images/01_overview.png)
