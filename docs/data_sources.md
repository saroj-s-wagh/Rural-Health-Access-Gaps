# Data sources

All sources are free, public and national. Links were checked in Dec 2026; agencies move files, so the landing page is listed too.

| Source | Publisher | What we use | Grain | Landing page |
|---|---|---|---|---|
| Health Professional Shortage Areas (Primary Care, Mental Health) | HRSA | HPSA ID, score, type, status, county FIPS, FTE short | HPSA x county component | https://data.hrsa.gov/data/download |
| Hospital General Information | CMS Provider Data Catalog (dataset `xubh-q36u`) | CCN, type, ZIP, county, emergency services, star rating | Hospital | https://data.cms.gov/provider-data/dataset/xubh-q36u |
| Rural Hospital Closures, 2005 to present | UNC Sheps Center, Cecil G. Sheps Center for Health Services Research | Hospital, city, state, year, complete vs converted | Closure event | https://www.shepscenter.unc.edu/programs-projects/rural-health/rural-hospital-closures/ |
| Rural-Urban Continuum Codes 2023 | USDA Economic Research Service | RUCC 1 to 9 | County | https://www.ers.usda.gov/data-products/rural-urban-continuum-codes |
| American Community Survey 5-year (2019-2023) | U.S. Census Bureau: Data API (needs a free key since 2026) or the table-based Summary File (no key; used by default) | Population, income, poverty, uninsured, 65+, households without a vehicle | County | https://www.census.gov/data/developers/data-sets/acs-5year.html |
| Centers of population by block group, 2020 | U.S. Census Bureau | 2020 population and its center point | Block group | https://www.census.gov/geographies/reference-files/time-series/geo/centers-population.html |
| Hospital coordinates | Census Geocoder, with town and ZIP code centers as fallback; saved in `data/reference/hospital_locations.csv` | Latitude and longitude | Hospital | https://geocoding.geo.census.gov/ |
| ER list corrections | This project, saved in `data/reference/er_corrections.csv` with the evidence for each | ERs the CMS list marks wrongly or leaves out | Hospital | CMS measure OP_22: https://data.cms.gov/provider-data/dataset/yv7e-xc69 |
| Gazetteer files (counties, ZCTAs) | U.S. Census Bureau | Land area and centroid lat/long | County, ZIP code area | https://www.census.gov/geographies/reference-files/time-series/geo/gazetteer-files.html |

## Year of each source

| Data | Year |
|---|---|
| ER list (CMS) | October 2026 release, downloaded December 2026 |
| Shortage areas (HRSA) | Downloaded December 2026 |
| Population, uninsured, poverty, age 65+ (ACS) | 2019-2023 combined |
| Where people live (block groups) | 2020 Census |
| Rural or metro (USDA) | 2023 |
| County and ZIP code points (Gazetteer) | 2024 |

## ACS variables

| Variable | Meaning | Used for |
|---|---|---|
| B01003_001E | Total population | Weights, density |
| B19013_001E | Median household income | Profile |
| B17001_002E / B17001_001E | Below poverty / poverty universe | % poverty |
| B27010_017E + 033E + 050E + 066E / B27010_001E | No health insurance by age group / civilian noninstitutionalized pop | % uninsured |
| B27010_051E / B27010_001E | Age 65+ / civilian noninstitutionalized pop | % 65+ |
| B08201_002E / B08201_001E | Households with no vehicle / households | % no vehicle |

The download script prints each variable's official label so a wrong code is caught before loading.

## Closures file (manual step)

The Sheps Center list is a web table with no stable file link. Copy it into `data/reference/rural_hospital_closures.csv` with these columns:

`hospital_name, city, state, county_name, closure_year, closure_type`

`closure_type` is `Complete` or `Converted` (converted = stopped inpatient care but still offers some outpatient or emergency services). Cite the Sheps Center in the README when you publish.
