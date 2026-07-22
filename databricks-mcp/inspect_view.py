#!/usr/bin/env python
"""
Inspect people_catalog.core.people_membership_metric_view before deploying functions,
to confirm the exact measure and dimension names used by MEASURE()/GROUP BY.

Reads DATABRICKS_HOST / DATABRICKS_TOKEN (+ optional DATABRICKS_WAREHOUSE_NAME/ID)
from ../.env. Run:  python inspect_view.py
"""
import os
from dotenv import load_dotenv
from databricks.sdk import WorkspaceClient

HERE = os.path.dirname(os.path.abspath(__file__))
load_dotenv(os.path.join(HERE, "..", ".env"), override=True)

VIEW = "people_catalog.core.people_membership_metric_view"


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
    r = w.statement_execution.execute_statement(
        warehouse_id=warehouse_id, statement=sql, wait_timeout="50s"
    )
    if r.status.state.value != "SUCCEEDED":
        return None, getattr(r.status.error, "message", r.status.state)
    cols = [c.name for c in (r.manifest.schema.columns or [])]
    rows = r.result.data_array if r.result else []
    return (cols, rows), None


def main():
    w = WorkspaceClient()
    warehouse_id = wid(w)
    print(f"Warehouse: {warehouse_id}\n")

    for title, sql in [
        ("DESCRIBE EXTENDED (columns / dimensions)", f"DESCRIBE EXTENDED {VIEW}"),
        ("Sample: metrics by region", (
            f"SELECT region, MEASURE(active_person_count) AS active_people, "
            f"MEASURE(fte_from_allocations) AS fte, "
            f"MEASURE(average_allocation_pct) AS avg_alloc "
            f"FROM {VIEW} GROUP BY region ORDER BY 2 DESC")),
    ]:
        print(f"=== {title} ===")
        out, err = run(w, warehouse_id, sql)
        if err:
            print(f"  ERROR: {err}\n")
            continue
        cols, rows = out
        print("  " + " | ".join(cols))
        for row in rows[:25]:
            print("  " + " | ".join("" if v is None else str(v) for v in row))
        print()


if __name__ == "__main__":
    main()
