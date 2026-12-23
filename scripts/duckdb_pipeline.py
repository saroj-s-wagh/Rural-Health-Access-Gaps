"""
Run the DuckDB version of the warehouse: staging -> star schema -> rpt views ->
data quality checks -> findings -> CSV export for Power BI.

Used two ways:
  * Colab: notebooks/colab_duckdb_pipeline_v10.ipynb embeds this file and calls run_all().
  * Any computer:  pip install duckdb pandas
                   python scripts/duckdb_pipeline.py --staging data/staging --out output
"""
from __future__ import annotations

import argparse
import re
import time
from pathlib import Path

import duckdb
import pandas as pd

SQL_FILES = [
    "01_schemas_and_staging.sql",
    "02_star_schema.sql",
    "03_transform_load.sql",
    "04_analysis_views.sql",
    "05_data_quality_checks.sql",
    "06_findings_queries.sql",
]

# Tables Power BI imports (see powerbi/report_spec.md). Name in CSV -> source.
EXPORTS = {
    "county_access_profile": "rpt.vw_county_access_profile",
    "county_access_tier": "rpt.vw_county_access_tier",
    "state_summary": "rpt.vw_state_summary",
    "closure_trend": "rpt.vw_closure_trend",
    "hospitals": "rpt.vw_hospitals",
    "rural_urban_comparison": "rpt.vw_rural_urban_comparison",
    "dim_year": "dw.dim_year",
}


def _show(df: pd.DataFrame, title: str | None = None) -> None:
    try:  # nice tables in a notebook, plain text elsewhere
        from IPython.display import display, Markdown
        if title:
            display(Markdown(f"**{title}**"))
        display(df)
    except ImportError:
        if title:
            print(f"\n== {title}")
        print(df.to_string(index=False))


def split_statements(sql: str) -> list[tuple[str | None, str]]:
    """Split a script on ';' at line end. Returns (title, statement) pairs, where
    title is the last '-- ' comment line above the statement (used as a heading)."""
    out = []
    for chunk in re.split(r";[ \t]*(?:\n|$)", sql):
        if not _strip_comments(chunk).strip():
            continue
        comments = re.findall(r"^\s*--\s?(.*)$", chunk, flags=re.M)
        title = next((c.strip() for c in reversed(comments) if c.strip() and not c.startswith("@")), None)
        out.append((title, chunk.strip()))
    return out


def _scalar(con: duckdb.DuckDBPyConnection, sql: str, params: list | None = None):
    """Run a statement and read its single value. fetchall() drains the result,
    which newer DuckDB versions require before the next statement."""
    rows = con.execute(sql, params or []).fetchall()
    return rows[0][0] if rows else None


def _run(con: duckdb.DuckDBPyConnection, sql: str, params: list | None = None) -> list:
    return con.execute(sql, params or []).fetchall()


def _strip_comments(sql: str) -> str:
    return re.sub(r"--[^\n]*|/\*.*?\*/", "", sql, flags=re.S)


def run_script(con: duckdb.DuckDBPyConnection, path: Path, params: dict | None = None,
               show: bool = True) -> list[tuple[str | None, pd.DataFrame]]:
    """Run every statement in a .sql file; show and return the ones that return rows.
    params: {"STAGING": "/path"} replaces {STAGING}; {"deep_dive_state": "NM"}
    replaces the value in a 'SET VARIABLE deep_dive_state = ...' line."""
    sql = path.read_text(encoding="utf-8")
    for key, value in (params or {}).items():
        sql = sql.replace("{" + key + "}", str(value))
        sql = re.sub(rf"(SET VARIABLE {key}\s*=\s*)'[^']*'", rf"\g<1>'{value}'", sql)
    results = []
    for title, stmt in split_statements(sql):
        returns_rows = re.match(r"\s*(SELECT|WITH|FROM)\b", _strip_comments(stmt), re.I)
        try:
            if returns_rows:
                df = con.execute(stmt).df()
            else:
                _run(con, stmt)
        except duckdb.Error as e:
            raise RuntimeError(f"{path.name} failed on:\n{stmt[:500]}\n\n{e}") from e
        if returns_rows:
            results.append((title, df))
            if show:
                _show(df, title)
    return results


def run_etl(con: duckdb.DuckDBPyConnection, path: Path) -> pd.DataFrame:
    """Run 03_transform_load.sql step by step. Each '-- @step name' block runs in its
    own transaction and is logged in etl.load_log (like etl.usp_run_step in T-SQL)."""
    blocks = re.split(r"^--\s*@(setup|step)[ \t]*(\S*)[ \t]*$", path.read_text(encoding="utf-8"), flags=re.M)
    # blocks = [header, kind, name, body, kind, name, body, ...]
    first_log_id = _scalar(con, "SELECT COALESCE(MAX(log_id), 0) FROM etl.load_log")
    for kind, name, body in zip(blocks[1::3], blocks[2::3], blocks[3::3]):
        statements = [s for _, s in split_statements(body)]
        if kind == "setup":
            for s in statements:
                _run(con, s)
            continue
        print(f"   ETL step {name} ...", flush=True)
        log_id = _scalar(con, "INSERT INTO etl.load_log (step_name) VALUES (?) RETURNING log_id", [name])
        rows = 0
        try:
            con.begin()
            for s in statements:
                result = _run(con, s)
                if re.match(r"\s*INSERT\b", _strip_comments(s), re.I) and result:
                    rows += result[0][0]
            con.commit()
        except duckdb.Error as e:
            con.rollback()
            _run(con, "UPDATE etl.load_log SET finished_at = current_timestamp, status = 'FAILED', "
                        "error_message = ? WHERE log_id = ?", [str(e), log_id])
            raise RuntimeError(f"ETL step {name} failed: {e}") from e
        _run(con, "UPDATE etl.load_log SET finished_at = current_timestamp, rows_affected = ?, "
                    "status = 'OK' WHERE log_id = ?", [rows, log_id])
    return con.execute(
        "SELECT step_name, status, rows_affected, "
        "round(epoch(finished_at) - epoch(started_at), 1) AS seconds "
        "FROM etl.load_log WHERE log_id > ? ORDER BY log_id", [first_log_id]).df()


def export_csv(con: duckdb.DuckDBPyConnection, out_dir: Path) -> pd.DataFrame:
    out_dir.mkdir(parents=True, exist_ok=True)
    rows = []
    for name, source in EXPORTS.items():
        target = out_dir / f"{name}.csv"
        _run(con, f"COPY (SELECT * FROM {source}) TO '{target.as_posix()}' (HEADER, DELIMITER ',')")
        rows.append((target.name, _scalar(con, f"SELECT COUNT(*) FROM {source}")))
    return pd.DataFrame(rows, columns=["file", "rows"])


def run_all(staging: Path, sql_dir: Path, out_dir: Path, db_path: Path | str = ":memory:",
            deep_dive_state: str = "TX") -> duckdb.DuckDBPyConnection:
    staging, sql_dir, out_dir = Path(staging), Path(sql_dir), Path(out_dir)
    missing = [f for f in ["county_gazetteer", "zcta_gazetteer", "rucc", "hospital_general",
                           "hpsa", "acs_county", "closures", "block_group",
                           "hospital_locations", "er_corrections"] if not (staging / f"{f}.csv").exists()]
    if missing:
        raise FileNotFoundError(f"Missing in {staging}: {', '.join(m + '.csv' for m in missing)}")
    con = duckdb.connect(str(db_path))
    t0 = time.time()

    print("1/6 Load staging CSVs", flush=True)
    run_script(con, sql_dir / SQL_FILES[0], {"STAGING": staging.as_posix()})
    print("2/6 Create star schema", flush=True)
    run_script(con, sql_dir / SQL_FILES[1])
    print("3/6 Transform and load (ETL log below)", flush=True)
    _show(run_etl(con, sql_dir / SQL_FILES[2]), "ETL log")
    print("4/6 Create reporting views", flush=True)
    run_script(con, sql_dir / SQL_FILES[3])
    print("5/6 Data quality checks", flush=True)
    dq = run_script(con, sql_dir / SQL_FILES[4])
    print("6/6 Findings queries", flush=True)
    findings = run_script(con, sql_dir / SQL_FILES[5], {"deep_dive_state": deep_dive_state})

    print(f"\nExporting Power BI tables to {out_dir}")
    _show(export_csv(con, out_dir), "Exported CSVs")
    qa_dir = out_dir / "qa"
    qa_dir.mkdir(exist_ok=True)
    dq[0][1].to_csv(qa_dir / "data_quality_checks.csv", index=False)
    for i, (title, df) in enumerate(findings, 1):
        df.to_csv(qa_dir / f"finding_Q{i}.csv", index=False)
    print(f"Done in {time.time() - t0:.0f} s. Data quality and findings results are in {qa_dir}")
    return con


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1]
    ap = argparse.ArgumentParser()
    ap.add_argument("--staging", default=root / "data" / "staging", type=Path)
    ap.add_argument("--sql", default=root / "sql" / "duckdb", type=Path)
    ap.add_argument("--out", default=root / "output", type=Path)
    ap.add_argument("--db", default=root / "output" / "rural_health.duckdb", type=Path)
    ap.add_argument("--state", default="TX")
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    if a.db.exists():
        a.db.unlink()
    run_all(a.staging, a.sql, a.out, a.db, a.state).close()
