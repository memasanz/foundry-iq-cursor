#!/usr/bin/env python
"""
Inspect Unity Catalog governance on people_catalog.core so we know what per-user OAuth
will enforce: grants, row filters, and column masks on the metric view + its tables.

Reads DATABRICKS_HOST / DATABRICKS_TOKEN (+ optional warehouse) from ../.env.
Run:  python inspect_governance.py
"""
import os
from dotenv import load_dotenv
from databricks.sdk import WorkspaceClient

HERE = os.path.dirname(os.path.abspath(__file__))
load_dotenv(os.path.join(HERE, "..", ".env"), override=True)

CATALOG, SCHEMA = "people_catalog", "core"


def wid(w):
    v = os.getenv("DATABRICKS_WAREHOUSE_ID")
    if v:
        return v
    want = os.getenv("DATABRICKS_WAREHOUSE_NAME", "MMX-SQL-Warehouse")
    for wh in w.warehouses.list():
        if wh.name == want:
            return wh.id
    raise SystemExit(f"Warehouse '{want}' not found.")


def run(w, warehouse_id, sql):
    try:
        r = w.statement_execution.execute_statement(
            warehouse_id=warehouse_id, statement=sql, wait_timeout="50s"
        )
        if r.status.state.value != "SUCCEEDED":
            return None, getattr(r.status.error, "message", r.status.state)
        cols = [c.name for c in (r.manifest.schema.columns or [])]
        rows = r.result.data_array if r.result else []
        return (cols, rows), None
    except Exception as e:  # noqa: BLE001
        return None, str(e)


def show(w, warehouse_id, title, sql, limit=50):
    print(f"=== {title} ===")
    out, err = run(w, warehouse_id, sql)
    if err:
        print(f"  (n/a) {err.splitlines()[0][:160]}\n")
        return []
    cols, rows = out
    if not rows:
        print("  (none)\n")
        return []
    print("  " + " | ".join(cols))
    for row in rows[:limit]:
        print("  " + " | ".join("" if v is None else str(v) for v in row))
    print()
    return rows


def main():
    w = WorkspaceClient()
    warehouse_id = wid(w)
    print(f"Workspace: {os.getenv('DATABRICKS_HOST')}\nWarehouse: {warehouse_id}\n")

    show(w, warehouse_id, "Grants on CATALOG people_catalog",
         f"SHOW GRANTS ON CATALOG {CATALOG}")
    show(w, warehouse_id, "Grants on SCHEMA people_catalog.core",
         f"SHOW GRANTS ON SCHEMA {CATALOG}.{SCHEMA}")

    tables = show(w, warehouse_id, "Tables / views in people_catalog.core",
                  f"SHOW TABLES IN {CATALOG}.{SCHEMA}")

    # Row filters + column masks (UC information_schema; may be empty / unavailable).
    show(w, warehouse_id, "Row filters (information_schema.row_filters)",
         f"SELECT * FROM {CATALOG}.information_schema.row_filters")
    show(w, warehouse_id, "Column masks (information_schema.column_masks)",
         f"SELECT * FROM {CATALOG}.information_schema.column_masks")

    # Per-object grants + DESCRIBE EXTENDED (row filter / mask show up in the describe).
    names = [row[1] for row in tables] if tables else ["people_membership_metric_view"]
    for t in names:
        fq = f"{CATALOG}.{SCHEMA}.{t}"
        show(w, warehouse_id, f"Grants on {fq}", f"SHOW GRANTS ON TABLE {fq}")
        out, err = run(w, warehouse_id, f"DESCRIBE EXTENDED {fq}")
        if out:
            cols, rows = out
            flagged = [r for r in rows if any(
                k in (str(r[0]).lower() if r and r[0] else "")
                for k in ("filter", "mask", "policy"))]
            print(f"--- {fq}: row-filter/mask lines ---")
            if flagged:
                for r in flagged:
                    print("  " + " | ".join("" if v is None else str(v) for v in r))
            else:
                print("  (no row filter / column mask found)")
            print()


if __name__ == "__main__":
    main()
