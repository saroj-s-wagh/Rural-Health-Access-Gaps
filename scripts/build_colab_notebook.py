"""
Builds notebooks/colab_duckdb_pipeline_v10.ipynb from sql/duckdb/*.sql and
scripts/duckdb_pipeline.py, so the notebook is one self-contained file
(nothing to upload but the notebook) and never drifts from the repo.

    python scripts/build_colab_notebook.py
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "notebooks" / "colab_duckdb_pipeline_v10.ipynb"
WORK = "/content/rural-health-pipeline"


def md(text):
    return {"cell_type": "markdown", "metadata": {}, "source": text.strip("\n").splitlines(keepends=True)}


def code(text, hidden=False, title=None):
    # title: hides the code in Colab (form view) so only the title and the OUTPUT show
    if title:
        text = f"# @title {title}\n" + text.strip("\n")
        hidden = True
    meta = {"cellView": "form"} if hidden else {}
    return {"cell_type": "code", "metadata": meta, "execution_count": None, "outputs": [],
            "source": text.strip("\n").splitlines(keepends=True)}


def writefile(target, path):
    return code(f"%%writefile {target}\n" + path.read_text(encoding="utf-8"))


def mkdirs():
    # %%writefile does not create folders, so every writefile group is preceded by this cell
    return code(f"""
import os
for d in ['{WORK}', '{WORK}/scripts', '{WORK}/sql', '{WORK}/sql/duckdb',
          '{WORK}/data/raw', '{WORK}/data/staging', '{WORK}/data/reference', '/content/staging']:
    os.makedirs(d, exist_ok=True)
print('Folders ready under {WORK}')
""")


cells = [
    md("""
# Rural Healthcare Access Gaps: full SQL pipeline in Google Colab (DuckDB)

Runs the whole warehouse inside Colab with **DuckDB**, an in-process SQL database. No server, no login, no firewall. Works from an iPad.

**Before you start:** have a Google Drive folder `MyDrive/rural-health-data/`. Staging CSVs from `scripts/download_data.py` go in its `staging/` folder
(`county_gazetteer, zcta_gazetteer, rucc, hospital_general, hpsa, acs_county, closures, block_group` `.csv`). Any that are missing are downloaded in step 3.

**How to run:** tap **Runtime > Run all** and allow Google Drive access when asked. Normal times: step 2 under 1 min; step 3 about 3 to 8 min the first time (acs_county downloads about 1 GB of Census files and prints MB as it goes), 0 s after that; step 3b waits for you if it shows **Choose Files**; step 6 (the SQL pipeline) 1 to 2 min.
A step with no new output for 5 minutes is stuck: tap **Runtime > Interrupt execution** and send a screenshot.

**What you get in Drive, in `MyDrive/rural-health-data/powerbi_export/`:**
- 7 CSVs for Power BI (one per table in `powerbi/report_spec.md`)
- `qa/` with the data quality results and the 11 findings queries
- `rural_health.duckdb`, the whole database, to reopen later
"""),
    md("## 1. Settings\nChange `DEEP_DIVE_STATE` to run the deep dive for another state."),
    code("""
DRIVE_FOLDER    = '/content/drive/MyDrive/rural-health-data'   # where your staging folder lives
DEEP_DIVE_STATE = 'TX'                                         # two-letter state code for findings Q8 and Q9
CENSUS_API_KEY  = ''      # optional. Leave blank: ACS then comes from the Census Summary File (no key, slower)
"""),
    mkdirs(),
    md("""## 2. Install DuckDB, connect Google Drive, and see which staging files you have
**On iPad:** a Google sign-in window opens to allow Drive access. If this cell sits with no output after the "Connecting Google Drive" line,
Safari probably blocked that window: turn off **Settings > Apps > Safari > Block Pop-ups**, reload Colab, and Run all again.
"""),
    code(title="Step 2: install, connect Drive, list your files", text=rf"""
print('Installing DuckDB (about 20 s)...', flush=True)
!pip install -q -U duckdb
import os, re, shutil
from pathlib import Path
from google.colab import drive
print('Connecting Google Drive. A "Permit this notebook to access your Google Drive files?" box should appear:')
print('tap Connect to Google Drive, pick your account, then Allow. If nothing appears within 30 s,')
print('see the note above this cell.', flush=True)
drive.mount('/content/drive')
print('Drive connected.', flush=True)

BASE = Path(DRIVE_FOLDER)
assert BASE.exists(), f'Folder not found: {{BASE}}. Check DRIVE_FOLDER in step 1.'
DRIVE_STAGING = BASE / 'staging'
DRIVE_RAW = BASE / 'raw'            # put files you download by hand here
DRIVE_STAGING.mkdir(exist_ok=True)
DRIVE_RAW.mkdir(exist_ok=True)
NEEDED = ['county_gazetteer', 'zcta_gazetteer', 'rucc', 'hospital_general', 'hpsa', 'acs_county', 'closures', 'block_group']
WORK = Path('{WORK}')
(WORK / 'sql').mkdir(parents=True, exist_ok=True)

def clean_name(p):
    # 'RUCC (1).csv' -> 'rucc', 'Hospital General.csv' -> 'hospital_general'
    stem = re.sub(r'\s*\(\d+\)$', '', p.stem.strip()).lower()
    return re.sub(r'[\s\-]+', '_', stem)

def find_staging(show=True):
    # Finds each needed CSV anywhere under the Drive folder (except raw/ and powerbi_export/)
    csvs = [p for p in BASE.rglob('*') if p.suffix.lower() == '.csv'
            and not {{'powerbi_export', 'raw'}} & set(p.relative_to(BASE).parts)]
    found = {{}}
    for n in NEEDED:
        matches = [p for p in csvs if clean_name(p) == n]
        if matches:
            found[n] = max(matches, key=lambda p: p.stat().st_mtime)   # newest copy wins
    if show:
        print('Staging files:')
        for n in NEEDED:
            status = 'OK      ' if n in found else ('optional' if n == 'closures' else 'MISSING ')
            print(f'  {{status}}  {{n}}.csv'
                  + (f'   <- {{found[n].relative_to(BASE)}}' if n in found else ''))
    return found

found = find_staging()
missing = [n for n in NEEDED if n not in found and n != 'closures']
print('\nNext: run step 3 to download the missing files.' if missing else '\nAll data files are here. Step 3 will skip itself.')
"""),
    md("""
## 3. Download any missing staging files
Runs the repo's `download_data.py` only for the files marked MISSING above and saves the CSVs to `rural-health-data/staging/`.
If a government site blocks Colab, the cell prints the page to open on your iPad and the file to save in `rural-health-data/raw/`. Then run this cell again.
"""),
    mkdirs(),
    writefile(f"{WORK}/scripts/download_data.py", ROOT / "scripts" / "download_data.py"),
    code(title="Step 3: download any missing files", text=r"""
import subprocess, sys, time
HOSP_TRIED_IN_STEP3 = False

# staging name -> (download_data.py step, raw files it can use, page to open, what to tap there)
SOURCES = {
    'county_gazetteer': ('county', [], 'https://www.census.gov/geographies/reference-files/time-series/geo/gazetteer-files.html',
                         'Counties, national file (zip)'),
    'zcta_gazetteer':   ('zcta', [], 'https://www.census.gov/geographies/reference-files/time-series/geo/gazetteer-files.html',
                         'ZIP Code Tabulation Areas, national file (zip)'),
    'rucc':             ('rucc', [('Ruralurbancontinuumcodes2023.csv', ['rural-urban-continuum', 'ruralurbancontinuum', 'rural_urban_continuum'])],
                         'https://www.ers.usda.gov/data-products/rural-urban-continuum-codes',
                         '"2023 Rural-Urban Continuum Codes" > Download (CSV). File: 2023-rural-urban-continuum-codes.csv'),
    'hospital_general': ('hospitals', [('Hospital_General_Information.csv', ['hospital_general_information', 'hospital general information'])],
                         'https://data.cms.gov/provider-data/dataset/xubh-q36u',
                         'Download (CSV). File: Hospital_General_Information.csv'),
    'hpsa':             ('hpsa', [('BCD_HPSA_FCT_DET_PC.csv', ['hpsa_fct_det_pc']),
                                  ('BCD_HPSA_FCT_DET_MH.csv', ['hpsa_fct_det_mh'])],
                         'https://data.hrsa.gov/data/download',
                         'Shortage Areas > HPSA Primary Care and HPSA Mental Health (CSV)'),
    'block_group':      ('blockgroups', [], 'https://www.census.gov/geographies/reference-files/time-series/geo/centers-population.html',
                         '2020 Centers of Population by Block Group, whole United States'),
    'acs_county':       ('acs', [], 'https://api.census.gov/data/key_signup.html',
                         'Not a file. Re-run this cell first. If it still fails, get a free Census API key on this page (sent by email), '
                         'paste it into CENSUS_API_KEY in step 1, and Run all again.'),
}
os.environ['CENSUS_API_KEY'] = CENSUS_API_KEY.strip()

local_raw = WORK / 'data' / 'raw'
local_staging = WORK / 'data' / 'staging'
(WORK / 'data' / 'reference').mkdir(parents=True, exist_ok=True)
local_raw.mkdir(parents=True, exist_ok=True)
local_staging.mkdir(parents=True, exist_ok=True)

def use_manual_raw_files(raw_specs):
    # Copies a file you saved by hand in Drive raw/ to the name the script expects
    for target, keys in raw_specs:
        for p in DRIVE_RAW.glob('*'):
            name = p.name.lower()
            if p.suffix.lower() == '.csv' and any(k in name for k in keys) and \
               not (target.startswith('BCD_HPSA') and 'hpsa' not in name):
                shutil.copy(p, local_raw / target)
                print(f'  using your file raw/{p.name} as {target}')
                break

found = find_staging(show=False)
todo = [n for n in SOURCES if n not in found]
if not todo:
    print('Nothing to download.')
failed = []
for n in todo:
    step, raw_specs, _, _ = SOURCES[n]
    print(f'\n=== {n}: downloading (step "{step}", can take a few minutes for acs_county) ===')
    use_manual_raw_files(raw_specs)
    t0 = time.time()
    limit = 900 if n == 'acs_county' else 180          # seconds
    proc = subprocess.Popen([sys.executable, '-u', str(WORK / 'scripts' / 'download_data.py'), '--only', step],
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    lines = []
    try:
        for line in proc.stdout:                       # show progress as it happens
            lines.append(line.rstrip())
            if line.startswith(('[', '==')) or line.strip().endswith('MB'):   # progress lines only; errors shown below
                print('   ', line.rstrip(), flush=True)
            if time.time() - t0 > limit:
                raise TimeoutError
        proc.wait(timeout=30)
    except (TimeoutError, subprocess.TimeoutExpired):
        proc.kill()
        lines.append(f'Stopped after {limit} s: the site did not answer in time (it may block Colab).')
    print(f'    ({time.time() - t0:.0f} s)')
    if n == 'hospital_general':
        HOSP_TRIED_IN_STEP3 = True
    class r:  # keeps the code below unchanged
        returncode = proc.returncode
        stderr = '\n'.join(lines)
    out = local_staging / f'{n}.csv'
    if r.returncode == 0 and out.exists():
        shutil.copy(out, DRIVE_STAGING / f'{n}.csv')
        print(f'  saved to staging/{n}.csv')
    else:
        err = (r.stderr or '').strip().splitlines()
        print('  FAILED. Real error:')
        print('   ', '\n    '.join(err[-4:] or ['(no error text, see output above)']))
        failed.append((n, raw_specs, *SOURCES[n][2:]))

if failed:
    print('\n\n================ DO THIS ON YOUR IPAD, then tap Run all again ================')
    for n, raw_specs, page, what in failed:
        print(f'\n{n}.csv')
        if n == 'hospital_general':
            print(f'  Download it on your iPad from {page} (Download (CSV)).')
            print('  Step 3b below will then show a Choose Files button to pick it. No need to move it to Drive.')
            continue
        print(f'  1. Open {page}')
        print(f'  2. {what}')
        if raw_specs:
            print('  3. In the Files app, move the downloaded file to Google Drive > rural-health-data > raw')
            print('     (keep the file name as it is)')
else:
    print('\nAll downloads done.')
"""),
    md("""
## 3b. Hospital list: extra fallbacks (skips itself if the file is already there)
Tries, in order, and prints the real error for each: (1) any CSV already in your Drive folder that has hospital columns, whatever its name,
(2) the CMS CSV file, (3) the CMS data API in pages, (4) **an Upload button**: pick `Hospital_General_Information.csv` straight from the iPad Files app.
"""),
    code(title="Step 3b: hospital file. If a Choose Files button shows below, tap it", text=r"""
import io, sys, importlib, traceback, requests
import pandas as pd
sys.path.insert(0, str(WORK / 'scripts'))
import download_data as dd
importlib.reload(dd)

HOSP_OUT = DRIVE_STAGING / 'hospital_general.csv'

def save_hospitals(df, how):
    out = dd.pick(df, dd.HOSPITAL_MAP, 'hospital_general')
    out = out[out['ccn'].fillna('').str.strip() != '']
    if len(out) < 1000:
        raise ValueError(f'only {len(out)} hospitals, expected about 5,000 (incomplete file?)')
    out.to_csv(HOSP_OUT, index=False, encoding='utf-8', lineterminator='\n')
    print(f'\nSUCCESS via {how}: {len(out):,} hospitals saved to staging/hospital_general.csv')

def read_any_csv(data):
    for enc in ('utf-8-sig', 'latin-1'):
        try:
            return pd.read_csv(io.BytesIO(data), dtype=str, encoding=enc)
        except UnicodeDecodeError:
            continue

def looks_like_hospitals(df):
    norm = {''.join(ch for ch in c.lower() if ch.isalnum()) for c in df.columns}
    return {'facilityid', 'facilityname', 'state'} <= norm

def try_method(name, fn):
    print(f'--- Method: {name}')
    try:
        fn()
        return True
    except Exception as e:
        print(f'    FAILED: {type(e).__name__}: {str(e)[:300]}')
        return False

def m_drive_files():
    other_tables = {f'{n}.csv' for n in NEEDED}
    for p in sorted(BASE.rglob('*')):
        if p.suffix.lower() != '.csv' or 'powerbi_export' in p.parts or p.name in other_tables:
            continue
        print(f'    checking {p.relative_to(BASE)}', flush=True)
        with open(p, 'rb') as f:                 # read only the header line first (fast)
            header = read_any_csv(f.readline())
        if header is None or not looks_like_hospitals(header):
            continue
        df = read_any_csv(p.read_bytes())
        if df is not None and looks_like_hospitals(df):
            print(f'    found hospital columns in {p.relative_to(BASE)}')
            return save_hospitals(df, f'your file {p.name}')
    raise FileNotFoundError('no CSV with Facility ID / Facility Name / State columns in your Drive folder')

HEADERS = {'User-Agent': 'Mozilla/5.0 (rural-access-portfolio)'}

def m_cms_csv():
    meta = requests.get('https://data.cms.gov/provider-data/api/1/metastore/schemas/dataset/items/xubh-q36u',
                        headers=HEADERS, timeout=(10, 30))
    print(f'    catalog lookup: HTTP {meta.status_code}')
    meta.raise_for_status()
    url = next(d['downloadURL'] for d in meta.json()['distribution'] if d.get('mediaType') == 'text/csv')
    r = requests.get(url, headers=HEADERS, timeout=(10, 60))
    print(f'    {url}: HTTP {r.status_code}, {len(r.content):,} bytes')
    r.raise_for_status()
    save_hospitals(read_any_csv(r.content), 'CMS CSV file')

def m_cms_api():
    url = 'https://data.cms.gov/provider-data/api/1/datastore/query/xubh-q36u/0'
    rows, offset, total = [], 0, None
    while total is None or offset < total:
        r = requests.get(url, params={'limit': 500, 'offset': offset, 'count': 'true', 'schema': 'false'},
                         headers=HEADERS, timeout=(10, 30))
        r.raise_for_status()
        j = r.json()
        total = int(j.get('count', 0))
        if not j['results']:
            break
        rows += j['results']
        offset += len(j['results'])
        print(f'    page ok: {offset:,} of {total:,}')
    save_hospitals(pd.DataFrame(rows, dtype=str), 'CMS data API')

def m_upload():
    from google.colab import files
    print('\n' + '#' * 70)
    print('#  WAITING FOR YOU: the notebook is paused here until you pick a file.')
    print('#  Tap "Choose Files" below, then pick Hospital_General_Information.csv')
    print('#' * 70)
    print('    (get it first at https://data.cms.gov/provider-data/dataset/xubh-q36u > Download (CSV))')
    up = files.upload()
    if not up:
        raise FileNotFoundError('no file was chosen')
    name, data = next(iter(up.items()))
    df = read_any_csv(data)
    if df is None or not looks_like_hospitals(df):
        raise ValueError(f'{name} does not have Facility ID / Facility Name / State columns. Columns: {list(df.columns)[:8] if df is not None else "unreadable"}')
    save_hospitals(df, f'upload of {name}')

if find_staging(show=False).get('hospital_general'):
    print('hospital_general.csv is already in staging. Nothing to do.')
else:
    methods = [('CSV already in your Drive folder', m_drive_files)]
    if globals().get('HOSP_TRIED_IN_STEP3'):
        print('(Step 3 already tried the CMS website and it failed, so going straight to your files.)')
    else:
        methods += [('CMS CSV file', m_cms_csv), ('CMS data API (pages)', m_cms_api)]
    methods += [('Upload from this iPad', m_upload)]
    for name, fn in methods:
        if try_method(name, fn):
            break
    else:
        print('\nAll methods failed. Send a screenshot of this whole output.')
"""),
    md("## 4. Check the staging files and copy them into Colab"),
    code(title="Step 4: check and copy the staging files", text=r"""
found = find_staging()
STAGING = Path('/content/staging')
STAGING.mkdir(parents=True, exist_ok=True)
for n, p in found.items():
    print(f'  copying {n}.csv from Drive ({p.stat().st_size / 1e6:.1f} MB)', flush=True)
    shutil.copy(p, STAGING / f'{n}.csv')
if 'closures' not in found:
    (STAGING / 'closures.csv').write_text('hospital_name,city,state,county_name,closure_year,closure_type\n')
    print('\nNOTE: no closures.csv, so an empty one is used. Closure numbers will be 0 until you add the list.')
missing = [n for n in NEEDED if n not in found and n != 'closures']
if missing:
    raise RuntimeError(f'Still missing: {", ".join(m + ".csv" for m in missing)}. See the instructions printed by step 3.')
print('\nAll staging files ready.')
"""),
    md("""
## 5. Pipeline code
The next cells write the repo's SQL scripts (`sql/duckdb/`) and the Python runner (`scripts/duckdb_pipeline.py`) into Colab. You do not need to change them.
"""),
]
cells.append(mkdirs())
for f in sorted((ROOT / "sql" / "duckdb").glob("*.sql")):
    cells.append(writefile(f"{WORK}/sql/{f.name}", f))
for name in ("hospital_locations", "er_corrections"):   # reference data always comes from the repo, not from Drive
    cells.append(writefile(f"/content/staging/{name}.csv", ROOT / "data" / "reference" / f"{name}.csv"))
cells.append(writefile(f"{WORK}/duckdb_pipeline.py", ROOT / "scripts" / "duckdb_pipeline.py"))

cells += [
    md("""
## 6. Run the pipeline
Staging, star schema, ETL (with a step log), reporting views, data quality checks, findings, and CSV export.
Check the **Data quality summary** table: `FAIL` rows need a look before you trust the numbers.
"""),
    code(title="Step 6: run the SQL pipeline", text="""
import sys, importlib
sys.path.insert(0, str(WORK))
import duckdb_pipeline
importlib.reload(duckdb_pipeline)

OUT = BASE / 'powerbi_export'
DB_LOCAL = Path('/content/rural_health.duckdb')   # built on local disk (faster), copied to Drive below
if DB_LOCAL.exists():
    DB_LOCAL.unlink()

con = duckdb_pipeline.run_all(STAGING, WORK / 'sql', OUT, DB_LOCAL, DEEP_DIVE_STATE)
"""),
    md("## 7. Save the database to Drive"),
    code("""
con.execute('CHECKPOINT')
con.close()
shutil.copy(DB_LOCAL, OUT / 'rural_health.duckdb')
print('Saved to', OUT)
print(sorted(p.name for p in OUT.iterdir()))
"""),
    md("""
## 8. Explore with your own SQL (optional)
Edit the query and run the cell. Tables: `dw.dim_county`, `dw.dim_hospital`, `dw.fact_*`; views: `rpt.vw_*`.
"""),
    code("""
import duckdb
con = duckdb.connect(str(DB_LOCAL), read_only=True)
con.sql('''
    SELECT state_abbr, county_name, rurality_group, total_population, nearest_ed_miles, is_care_desert
    FROM rpt.vw_county_access_profile
    WHERE is_rural
    ORDER BY nearest_ed_miles DESC
    LIMIT 20
''').df()
"""),
    md("""
## 9. Next: Power BI
Power BI Desktop needs a Windows PC. On any Windows computer: **Get data > Text/CSV**, load the 7 CSVs from `powerbi_export/`,
then follow `powerbi/report_spec.md` (the table names there map to these files).
No Windows PC? You can still upload the CSVs to Power BI in the browser (app.powerbi.com) for a basic report, or to Looker Studio,
but the full model and DAX measures in the spec are built in Desktop.
"""),
]

nb = {
    "cells": cells,
    "metadata": {
        "colab": {"provenance": [], "toc_visible": True},
        "kernelspec": {"display_name": "Python 3", "name": "python3"},
        "language_info": {"name": "python"},
    },
    "nbformat": 4,
    "nbformat_minor": 0,
}
OUT.write_text(json.dumps(nb, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
print(f"wrote {OUT.relative_to(ROOT)} ({len(cells)} cells)")
