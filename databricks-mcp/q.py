#!/usr/bin/env python
"""Ad-hoc query helper: python q.py "SELECT ...". Prints columns + rows."""
import os, sys
from dotenv import load_dotenv
from databricks.sdk import WorkspaceClient

HERE = os.path.dirname(os.path.abspath(__file__))
load_dotenv(os.path.join(HERE, "..", ".env"), override=True)


def wid(w):
    v = os.getenv("DATABRICKS_WAREHOUSE_ID")
    if v:
        return v
    want = os.getenv("DATABRICKS_WAREHOUSE_NAME", "MMX-SQL-Warehouse")
    for wh in w.warehouses.list():
        if wh.name == want:
            return wh.id
    raise SystemExit(f"Warehouse '{want}' not found.")


def main():
    sql = sys.argv[1]
    w = WorkspaceClient()
    r = w.statement_execution.execute_statement(
        warehouse_id=wid(w), statement=sql, wait_timeout="50s"
    )
    if r.status.state.value != "SUCCEEDED":
        raise SystemExit("ERROR: " + str(getattr(r.status.error, "message", r.status.state)))
    cols = [c.name for c in (r.manifest.schema.columns or [])]
    rows = r.result.data_array if r.result else []
    print(" | ".join(cols))
    for row in rows[:100]:
        print(" | ".join("" if v is None else str(v) for v in row))


if __name__ == "__main__":
    main()
