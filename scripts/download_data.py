"""
Download public source files and write clean, fixed-header CSVs for the SQL staging layer.

Python only does EXTRACT: download, pick the needed columns, rename them.
All type conversion, cleaning, matching and business logic happens in SQL (see sql/duckdb and sql/).

Usage:
    pip install -r scripts/requirements.txt
    python scripts/download_data.py              # all sources
    python scripts/download_data.py --only acs   # one source

Output:
    data/raw/       original downloads (git-ignored)
    data/staging/   CSVs loaded by sql/duckdb/01_schemas_and_staging.sql or sql/02_load_staging.sql (git-ignored)

NOTE: Public download URLs change from time to time. Every URL below was correct
to the best of our knowledge in Dec 2026; if one fails, download the file by hand
from the landing page in docs/data_sources.md and save it under data/raw/ with the
file name shown in SOURCES.
"""
from __future__ import annotations

import argparse
import io
import os
import sys
import zipfile
from pathlib import Path

import pandas as pd
import requests

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "data" / "raw"
STAGING = ROOT / "data" / "staging"
REFERENCE = ROOT / "data" / "reference"

BLOCK_GROUP_YEAR = 2020  # decennial census centers of population
ACS_YEAR = 2023  # ACS 5-year 2019-2023
GAZ_YEAR = 2024

SOURCES = {
    "county_gazetteer": {
        "url": f"https://www2.census.gov/geo/docs/maps-data/data/gazetteer/{GAZ_YEAR}_Gazetteer/{GAZ_YEAR}_Gaz_counties_national.zip",
        "raw_file": f"{GAZ_YEAR}_Gaz_counties_national.zip",
    },
    "zcta_gazetteer": {
        "url": f"https://www2.census.gov/geo/docs/maps-data/data/gazetteer/{GAZ_YEAR}_Gazetteer/{GAZ_YEAR}_Gaz_zcta_national.zip",
        "raw_file": f"{GAZ_YEAR}_Gaz_zcta_national.zip",
    },
    "block_group": {
        "url": f"https://www2.census.gov/geo/docs/reference/cenpop{BLOCK_GROUP_YEAR}/blkgrp/CenPop{BLOCK_GROUP_YEAR}_Mean_BG.txt",
        "raw_file": f"CenPop{BLOCK_GROUP_YEAR}_Mean_BG.txt",
    },
    "rucc": {
        # Checked Dec 2026 on https://www.ers.usda.gov/data-products/rural-urban-continuum-codes
        "url": "https://www.ers.usda.gov/media/5768/2023-rural-urban-continuum-codes.csv",
        "raw_file": "Ruralurbancontinuumcodes2023.csv",
    },
    "hospital_general": {
        # CMS Provider Data Catalog, dataset xubh-q36u. The file URL changes with every
        # refresh, so fetch() looks it up in the catalog's metadata API first.
        "metastore": "https://data.cms.gov/provider-data/api/1/metastore/schemas/dataset/items/xubh-q36u",
        "url": "https://data.cms.gov/provider-data/api/1/datastore/query/xubh-q36u/0/download?format=csv",
        "raw_file": "Hospital_General_Information.csv",
    },
    "hpsa_pc": {
        # VERIFY: HRSA data download page https://data.hrsa.gov/data/download (Shortage Areas)
        "url": "https://data.hrsa.gov/DataDownload/DD_Files/BCD_HPSA_FCT_DET_PC.csv",
        "raw_file": "BCD_HPSA_FCT_DET_PC.csv",
    },
    "hpsa_mh": {
        "url": "https://data.hrsa.gov/DataDownload/DD_Files/BCD_HPSA_FCT_DET_MH.csv",
        "raw_file": "BCD_HPSA_FCT_DET_MH.csv",
    },
}

# ACS 5-year detailed-table variables (VERIFY labels: the script prints them).
ACS_VARS = {
    "B01003_001E": "total_population",
    "B19013_001E": "median_hh_income",
    "B17001_001E": "poverty_universe",
    "B17001_002E": "below_poverty",
    "B27010_001E": "insurance_universe",      # civilian noninstitutionalized
    "B27010_017E": "uninsured_under_19",
    "B27010_033E": "uninsured_19_34",
    "B27010_050E": "uninsured_35_64",
    "B27010_051E": "pop_65_plus",             # 65+ civilian noninstitutionalized
    "B27010_066E": "uninsured_65_plus",
    "B08201_001E": "households",
    "B08201_002E": "households_no_vehicle",
}


def fetch(name: str) -> Path:
    """Download a source into data/raw unless it is already there."""
    src = SOURCES[name]
    target = RAW / src["raw_file"]
    if target.exists():
        print(f"[skip] {target.name} already downloaded")
        return target
    url = src["url"]
    if "metastore" in src:
        try:
            meta = requests.get(src["metastore"], timeout=(10, 30)).json()
            url = next(d["downloadURL"] for d in meta["distribution"] if d.get("mediaType") == "text/csv")
        except Exception as e:  # fall back to the fixed URL
            print(f"[warn] catalog lookup failed ({e}); trying {url}")
    print(f"[get ] {url}")
    resp = requests.get(url, timeout=(10, 60), headers={"User-Agent": "rural-access-portfolio/1.0"})
    resp.raise_for_status()
    if resp.content[:200].lstrip().lower().startswith((b"<!doctype", b"<html")):
        sys.exit(f"{url} returned a web page, not a data file (the file has probably moved). "
                 f"Download it by hand and save it as data/raw/{src['raw_file']}")
    target.write_bytes(resp.content)
    return target


def pick(df: pd.DataFrame, mapping: dict[str, list[str]], source: str) -> pd.DataFrame:
    """Select and rename columns; each target accepts several candidate source names."""
    def norm(c: str) -> str:   # 'Facility ID', 'facility_id' and '\ufeffFacility ID' all -> 'facilityid'
        return "".join(ch for ch in str(c).lower() if ch.isalnum())
    cols = {norm(c): c for c in df.columns}
    out = {}
    for target, candidates in mapping.items():
        found = next((cols[norm(c)] for c in candidates if norm(c) in cols), None)
        if found is None:
            sys.exit(f"{source}: none of {candidates} found. Columns are:\n{list(df.columns)}")
        out[target] = df[found]
    return pd.DataFrame(out)


def write_staging(df: pd.DataFrame, name: str) -> None:
    path = STAGING / f"{name}.csv"
    df.to_csv(path, index=False, encoding="utf-8", lineterminator="\n")
    print(f"[ok  ] {path.relative_to(ROOT)}  rows={len(df):,}")


def read_zipped_tsv(path: Path) -> pd.DataFrame:
    with zipfile.ZipFile(path) as z:
        inner = next(n for n in z.namelist() if n.endswith(".txt"))
        df = pd.read_csv(z.open(inner), sep="\t", dtype=str)
    df.columns = [c.strip() for c in df.columns]
    return df


def county_gazetteer() -> None:
    df = read_zipped_tsv(fetch("county_gazetteer"))
    write_staging(df[["USPS", "GEOID", "NAME", "ALAND_SQMI", "INTPTLAT", "INTPTLONG"]], "county_gazetteer")


def zcta_gazetteer() -> None:
    df = read_zipped_tsv(fetch("zcta_gazetteer"))
    write_staging(df[["GEOID", "INTPTLAT", "INTPTLONG"]], "zcta_gazetteer")


def block_group() -> None:
    df = pd.read_csv(fetch("block_group"), dtype=str, encoding="utf-8-sig")
    write_staging(df[["STATEFP", "COUNTYFP", "TRACTCE", "BLKGRPCE", "POPULATION", "LATITUDE", "LONGITUDE"]], "block_group")


def rucc() -> None:
    path = fetch("rucc")
    try:
        df = pd.read_csv(path, dtype=str, encoding="utf-8-sig")
    except UnicodeDecodeError:
        df = pd.read_csv(path, dtype=str, encoding="latin-1")
    # File is long format: FIPS, State, County_Name, Attribute, Value. Pivot happens in SQL.
    df.columns = [c.strip().lstrip("\ufeff").replace("ï»¿", "") for c in df.columns]
    write_staging(pick(df, {
        "fips": ["FIPS", "FIPS_Code", "FIPS Code"], "state": ["State"], "county_name": ["County_Name", "County Name"],
        "attribute": ["Attribute"], "value": ["Value"],
    }, "rucc"), "rucc")


def hospital_from_api() -> pd.DataFrame:
    """CMS datastore JSON API, read in pages. Used when the CSV download fails."""
    url = "https://data.cms.gov/provider-data/api/1/datastore/query/xubh-q36u/0"
    rows, offset = [], 0
    while True:
        resp = requests.get(url, params={"limit": 1500, "offset": offset, "count": "true", "schema": "false"},
                            timeout=(10, 30), headers={"User-Agent": "rural-access-portfolio/1.0"})
        resp.raise_for_status()
        data = resp.json()
        rows += data["results"]
        offset += len(data["results"])
        if not data["results"] or offset >= int(data.get("count", 0)):
            break
    print(f"[ok  ] CMS API rows={len(rows):,}")
    return pd.DataFrame(rows, dtype=str)


HOSPITAL_MAP = {
    "ccn": ["Facility ID"], "hospital_name": ["Facility Name"], "address": ["Address"],
    "city": ["City/Town", "City", "citytown"], "state": ["State"], "zip": ["ZIP Code"],
    "county_name": ["County/Parish", "County Name", "countyparish"], "hospital_type": ["Hospital Type"],
    "ownership": ["Hospital Ownership"], "emergency_services": ["Emergency Services"],
    "overall_rating": ["Hospital overall rating"],
}


def hospital_general() -> None:
    try:
        df = pick(pd.read_csv(fetch("hospital_general"), dtype=str, encoding="utf-8-sig"),
                  HOSPITAL_MAP, "hospital_general")
    except (Exception, SystemExit) as e:
        print(f"[warn] CSV route failed ({e}); trying the CMS API instead")
        df = pick(hospital_from_api(), HOSPITAL_MAP, "hospital_general (API)")
    write_staging(df, "hospital_general")


HPSA_MAP = {
    "hpsa_id": ["HPSA ID"],
    "hpsa_name": ["HPSA Name"],
    "discipline": ["HPSA Discipline Class"],
    "designation_type": ["Designation Type"],
    "hpsa_status": ["HPSA Status"],
    "hpsa_score": ["HPSA Score"],
    "designation_date": ["HPSA Designation Date"],
    "county_fips": ["Common State County FIPS Code", "State and County Federal Information Processing Standard Code"],
    "state_abbr": ["Common State Abbreviation", "Primary State Abbreviation"],
    "rural_status": ["Rural Status"],
    "fte_short": ["HPSA Shortage", "HPSA FTE"],
    "designation_population": ["HPSA Designation Population"],
}


def hpsa() -> None:
    frames = []
    for key in ("hpsa_pc", "hpsa_mh"):
        df = pd.read_csv(fetch(key), dtype=str, encoding="latin-1")
        frames.append(pick(df, HPSA_MAP, key))
    write_staging(pd.concat(frames, ignore_index=True), "hpsa")


STATE_NAMES = {
    "01": "Alabama", "02": "Alaska", "04": "Arizona", "05": "Arkansas", "06": "California", "08": "Colorado",
    "09": "Connecticut", "10": "Delaware", "11": "District of Columbia", "12": "Florida", "13": "Georgia",
    "15": "Hawaii", "16": "Idaho", "17": "Illinois", "18": "Indiana", "19": "Iowa", "20": "Kansas",
    "21": "Kentucky", "22": "Louisiana", "23": "Maine", "24": "Maryland", "25": "Massachusetts",
    "26": "Michigan", "27": "Minnesota", "28": "Mississippi", "29": "Missouri", "30": "Montana",
    "31": "Nebraska", "32": "Nevada", "33": "New Hampshire", "34": "New Jersey", "35": "New Mexico",
    "36": "New York", "37": "North Carolina", "38": "North Dakota", "39": "Ohio", "40": "Oklahoma",
    "41": "Oregon", "42": "Pennsylvania", "44": "Rhode Island", "45": "South Carolina", "46": "South Dakota",
    "47": "Tennessee", "48": "Texas", "49": "Utah", "50": "Vermont", "51": "Virginia", "53": "Washington",
    "54": "West Virginia", "55": "Wisconsin", "56": "Wyoming", "72": "Puerto Rico",
}


def acs_from_api(key: str) -> pd.DataFrame:
    """Census Data API. Since 2026 it needs a free key: https://api.census.gov/data/key_signup.html"""
    base = f"https://api.census.gov/data/{ACS_YEAR}/acs/acs5"
    params = {"get": "NAME," + ",".join(ACS_VARS), "for": "county:*", "key": key}
    resp = requests.get(base, params=params, timeout=(10, 120))
    if not resp.ok or not resp.text.lstrip().startswith("["):
        raise RuntimeError(f"Census API answered HTTP {resp.status_code}: {resp.text[:300]}")
    rows = resp.json()
    return pd.DataFrame(rows[1:], columns=rows[0]).rename(columns=ACS_VARS)


def acs_from_summary_file() -> pd.DataFrame:
    """No key needed: the ACS table-based Summary File (one pipe-delimited file per table,
    every geography). Only county rows (GEO_ID 0500000US...) are kept."""
    base = f"https://www2.census.gov/programs-surveys/acs/summary_file/{ACS_YEAR}/table-based-SF/data/5YRData"
    tables: dict[str, dict[str, str]] = {}
    for var, name in ACS_VARS.items():           # B27010_017E -> table b27010, column B27010_E017
        t, num = var[:-1].split("_")
        tables.setdefault(t, {})[f"{t}_E{num}"] = name
    merged = None
    for t, cols in tables.items():
        url = f"{base}/acsdt5y{ACS_YEAR}-{t.lower()}.dat"
        print(f"[get ] {url}")
        resp = requests.get(url, timeout=(10, 120), stream=True)
        resp.raise_for_status()
        raw = RAW / f"acsdt5y{ACS_YEAR}-{t.lower()}.dat"
        size = int(resp.headers.get("Content-Length", 0))
        done, next_mark = 0, 0
        with open(raw, "wb") as f:
            for chunk in resp.iter_content(1 << 20):
                f.write(chunk)
                done += len(chunk)
                if done >= next_mark:
                    print(f"       {done / 1e6:6.0f} MB" + (f" of {size / 1e6:.0f} MB" if size else ""), flush=True)
                    next_mark += 50_000_000
        keep = []
        for part in pd.read_csv(raw, sep="|", dtype=str, chunksize=200_000):
            part.columns = [c.upper() for c in part.columns]
            keep.append(part[part["GEO_ID"].str.startswith("0500000US")][["GEO_ID", *cols]])
        df = pd.concat(keep).rename(columns=cols)
        merged = df if merged is None else merged.merge(df, on="GEO_ID", how="outer")
        raw.unlink()   # these files are large; keep only the county rows
    fips = merged["GEO_ID"].str[-5:]
    merged.insert(0, "state", fips.str[:2])
    merged.insert(1, "county", fips.str[2:])
    gaz = STAGING / "county_gazetteer.csv"
    names = pd.read_csv(gaz, dtype=str).set_index("GEOID")["NAME"] if gaz.exists() else pd.Series(dtype=str)
    merged["NAME"] = [f"{names.get(f, f)}, {STATE_NAMES.get(f[:2], f[:2])}" for f in fips]
    return merged.drop(columns="GEO_ID")[["NAME", *ACS_VARS.values(), "state", "county"]]


def acs() -> None:
    key = os.environ.get("CENSUS_API_KEY", "").strip()
    df = None
    if key:
        try:
            df = acs_from_api(key)
            print("[ok  ] Census API")
        except Exception as e:
            print(f"[warn] Census API failed ({e}); using the Summary File instead")
    if df is None:
        df = acs_from_summary_file()
    df.insert(0, "acs_year", ACS_YEAR)
    df.to_csv(RAW / f"acs5_{ACS_YEAR}_county.csv", index=False)
    write_staging(df, "acs_county")


def closures() -> None:
    """UNC Sheps Center list has no stable file URL: copy it into data/reference by hand."""
    path = REFERENCE / "rural_hospital_closures.csv"
    df = pd.read_csv(path, dtype=str)
    if df.empty:
        print("[warn] data/reference/rural_hospital_closures.csv is empty. "
              "Copy the list from https://www.shepscenter.unc.edu/programs-projects/rural-health/rural-hospital-closures/")
    write_staging(df, "closures")


def reference() -> None:
    """Hospital coordinates and ER list corrections are kept in the repo (data/reference)."""
    for name in ("hospital_locations", "er_corrections"):
        write_staging(pd.read_csv(REFERENCE / f"{name}.csv", dtype=str), name)


STEPS = {
    "county": county_gazetteer, "zcta": zcta_gazetteer, "rucc": rucc,
    "hospitals": hospital_general, "hpsa": hpsa, "acs": acs, "closures": closures,
    "blockgroups": block_group, "reference": reference,
}

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", choices=STEPS)
    args = ap.parse_args()
    RAW.mkdir(parents=True, exist_ok=True)
    STAGING.mkdir(parents=True, exist_ok=True)
    for name, step in STEPS.items():
        if args.only in (None, name):
            print(f"== {name}")
            step()
