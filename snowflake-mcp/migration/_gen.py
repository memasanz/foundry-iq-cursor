import json, os

HERE = os.path.dirname(os.path.abspath(__file__))
TABLES = ["DIM_CELL", "DIM_PERFORMANCE_DEFINITION",
          "FACT_CELL_FINANCIALS", "FACT_CELL_PERFORMANCE_SCORE"]
FQ = "FINANCE_DB.CORE."


def fmt(val, typ):
    if val is None:
        return "NULL"
    t = typ.lower()
    if t in ("text", "char", "string", "variant", "object", "array"):
        return "'" + str(val).replace("'", "''") + "'"
    if t in ("fixed", "real", "float", "number", "double"):
        return str(val)
    if t == "boolean":
        return "TRUE" if str(val).lower() in ("true", "1") else "FALSE"
    if t == "date":
        # SQL API returns DATE as epoch-day integer
        return f"DATEADD(day, {int(val)}, DATE '1970-01-01')"
    if t.startswith("timestamp"):
        # SQL API returns epoch seconds (with fractional nanos)
        return f"TO_TIMESTAMP_NTZ({val})"
    # fallback: quote
    return "'" + str(val).replace("'", "''") + "'"


out = []
out.append("-- =============================================================")
out.append("-- 02_load_data.sql  (auto-generated from the source account)")
out.append("-- Loads all base-table rows. Run AFTER 01_tables.sql, BEFORE rls-setup.sql.")
out.append("-- CELL_ACCESS_MAP is intentionally NOT loaded: rls-setup.sql rebuilds it")
out.append("-- from DIM_CELL.REGION.")
out.append("-- =============================================================")
out.append("USE ROLE ACCOUNTADMIN;")
out.append("USE WAREHOUSE CONTOSO_WH;")
out.append("USE DATABASE FINANCE_DB;")
out.append("USE SCHEMA CORE;")
out.append("")

total = 0
for t in TABLES:
    with open(os.path.join(HERE, f"_api_{t}.json"), encoding="utf-8") as fh:
        j = json.load(fh)
    cols = [c["name"] for c in j["resultSetMetaData"]["rowType"]]
    types = [c["type"] for c in j["resultSetMetaData"]["rowType"]]
    rows = j["data"]
    total += len(rows)
    collist = ", ".join(f'"{c}"' for c in cols)
    out.append(f"-- {t}: {len(rows)} rows")
    out.append(f"INSERT INTO {FQ}{t} ({collist}) VALUES")
    vals = []
    for r in rows:
        vals.append("  (" + ", ".join(fmt(v, types[i]) for i, v in enumerate(r)) + ")")
    out.append(",\n".join(vals) + ";")
    out.append("")

out.append(f"-- Total rows loaded: {total}")
out.append("SELECT 'DIM_CELL' t, COUNT(*) n FROM FINANCE_DB.CORE.DIM_CELL")
out.append("UNION ALL SELECT 'DIM_PERFORMANCE_DEFINITION', COUNT(*) FROM FINANCE_DB.CORE.DIM_PERFORMANCE_DEFINITION")
out.append("UNION ALL SELECT 'FACT_CELL_FINANCIALS', COUNT(*) FROM FINANCE_DB.CORE.FACT_CELL_FINANCIALS")
out.append("UNION ALL SELECT 'FACT_CELL_PERFORMANCE_SCORE', COUNT(*) FROM FINANCE_DB.CORE.FACT_CELL_PERFORMANCE_SCORE;")

with open(os.path.join(HERE, "02_load_data.sql"), "w", encoding="utf-8") as fh:
    fh.write("\n".join(out) + "\n")

print(f"wrote 02_load_data.sql ({total} rows)")
