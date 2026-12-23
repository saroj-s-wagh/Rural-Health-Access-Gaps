# Findings

Results from the first full run on real data (DuckDB pipeline, December 2026). Raw query outputs are in [results/](results/). Each section names the query in `sql/duckdb/06_findings_queries.sql` (Q1 to Q9) that produced it. Data limitations are listed at the end and should be read with the numbers.

## Headline
**About 1.3 million rural Americans live more than 30 miles (straight line) from the nearest emergency department.** That is 2.9% of the 46 million people in rural counties, but the burden is very uneven: in Alaska it is 63% of rural residents, and in Nevada, Utah and Arizona it is between one in five and one in four. (Q2, Q3)

## 1. Rural residents live farther from emergency care (Q1)
Population-weighted straight-line distance to the nearest emergency department:

| County type | Counties | Population | Miles to nearest ED | Uninsured | Age 65+ |
|---|---:|---:|---:|---:|---:|
| Remote rural | 913 | 14.8 M | **11.4** | 9.6% | 20.1% |
| Metro-adjacent rural | 1,057 | 31.3 M | **9.2** | 9.2% | 20.1% |
| Metro | 1,252 | 289.6 M | **6.9** | 8.4% | 16.2% |

Residents of remote rural counties are about **65% farther** from an ED than metro residents, and these counties are also older and more often uninsured. The average hides a long tail: a few counties are more than 150 miles from any ED.

## 2. Distance is a Western and frontier problem (Q3)
Share of rural residents more than 30 miles from an ED, top 10 states:

| State | Rural residents | 30+ miles from ED | Share |
|---|---:|---:|---:|
| Alaska | 238,670 | 151,355 | **63.4%** |
| Nevada | 232,333 | 66,026 | 28.4% |
| Utah | 401,587 | 102,884 | 25.6% |
| Arizona | 340,160 | 75,132 | 22.1% |
| California | 854,554 | 166,489 | 19.5% |
| New Mexico | 698,183 | 91,382 | 13.1% |
| South Carolina | 728,419 | 83,531 | 11.5% |
| Florida | 662,029 | 69,525 | 10.5% |
| Maine | 553,742 | 50,852 | 9.2% |
| Wyoming | 399,365 | 31,960 | 8.0% |

California has the most rural residents beyond 30 miles in absolute terms (166,000), slightly ahead of Alaska.

**A note on Alaska.** Alaska's boroughs and census areas dominate the top of the national Access Gap ranking (for example Hoonah-Angoon, Prince of Wales-Hyder and Bethel census areas). This is partly real: many Alaska communities have no road connection to a hospital. It is also partly a method effect: these areas are enormous, distance is measured from a single internal point, and small tribal and village clinics that provide emergency care may not appear in the CMS hospital file. Read Alaska results as "very remote" rather than as precise mileage; lower-48 counties are more comparable with each other.

## 3. 127 rural counties are care deserts (Q5, Q6)
A care desert here is a rural county with no ED within 30 miles that also has a primary care shortage designation. **127 counties in 27 states meet this definition, home to about 1.29 million people.**

- Texas has the most care desert counties (23), followed by Alaska (19), Nebraska (9), New Mexico (8) and South Dakota (8).
- By people affected, California (166,000), Alaska (151,000) and Texas (97,000) lead.

Compared with other rural counties, care deserts are **older and less insured**, but not poorer:

| Group | Counties | Uninsured | Age 65+ | Poverty | Median household income |
|---|---:|---:|---:|---:|---:|
| Care desert | 127 | **12.2%** | **23.2%** | 14.8% | $61,395 |
| Other rural | 1,843 | 9.7% | 20.9% | 15.6% | $59,680 |

That is 2.6 points more uninsured and 2.2 points more seniors, the two groups that depend most on nearby emergency and primary care. The poverty and income gap runs slightly the other way, so distance in these counties is not simply a stand-in for low income.

## 4. Shortage designations are nearly universal in rural counties (Q7)
**92% of remote rural counties and 90% of metro-adjacent rural counties have both a primary care and a mental health shortage designation, compared with 71% of metro counties.**

This counts a county when any geographic or population HPSA touches it, including designations that cover only part of the county or one population group (for example low-income residents). It shows how widespread shortage designations are, but it overstates the share of people who live inside a shortage area. See Limitations.

## 5. Texas deep dive: the South Texas border leads (Q8)
The 15 Texas counties with the highest Access Gap Scores are all in the national Severe tier (top fifth of all counties).

| Rank | County | Type | Population | Score |
|---:|---|---|---:|---:|
| 1 | Zapata | Rural, metro-adjacent | 13,855 | 80.3 |
| 2 | Brooks | Rural, remote | 6,987 | 77.0 |
| 3 | Duval | Rural, remote | 9,824 | 75.4 |
| 4 | Jim Hogg | Rural, metro-adjacent | 4,797 | 75.2 |
| 5 | Shelby | Rural, remote | 24,108 | 74.7 |
| 6 | Zavala | Rural, remote | 9,532 | 73.4 |
| 7 | Presidio | Rural, remote | 6,043 | 73.1 |
| 8 | Dimmit | Rural, remote | 8,507 | 69.8 |
| 9 | Pecos | Rural, remote | 14,983 | 69.0 |
| 10 | Robertson | Metro | 16,973 | 68.9 |

Seven of the top ten (Zapata, Brooks, Duval, Jim Hogg, Zavala, Dimmit, Presidio) are South Texas or border counties, where distance to care overlaps with high uninsured and poverty rates. Three metro counties (Robertson, Bowie, Maverick) also rank in the state's top 15, so a metro label does not guarantee access.

## 6. Hospital closures: not yet measured (Q4, Q9)
The UNC Sheps Center closure list has not been loaded yet, so closures count as zero for every county in this run. The closure trend and the Texas closure table will be added once the list is in `data/reference/rural_hospital_closures.csv`. Closures are one of the 8 score indicators, so adding them will move some county rankings.

## Policy relevance
The results point to where Rural Emergency Hospital conversions, telehealth for behavioral health, and workforce programs such as National Health Service Corps placements would reach the most people: the frontier West and Alaska for distance, and South Texas, where distance, lack of insurance and an older population overlap.

## Limitations of this run
- **Closures empty** (see section 6).
- **Hospital locations:** 136 hospitals had no ZIP coordinates and were left out of the distance calculation, 163 were placed in a county by nearest centroid instead of by name, and 30 had no county. Counties near those hospitals may look farther from care than they are.
- **Straight-line distance** from one point per county understates drive time and is least accurate in very large counties (Alaska, the West).
- **HPSA flags are county-level:** a county counts as a shortage county if any part of it, or any population group in it, is designated.
- The Access Gap Score is a project-built, equal-weight index, not an official measure.

![Overview](images/01_overview.png)
