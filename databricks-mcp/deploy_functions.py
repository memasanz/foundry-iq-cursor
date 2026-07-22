#!/usr/bin/env python
"""
Deploy the People Analytics Unity Catalog functions (uc-functions.sql) to Databricks.

The functions become tools on the managed UC-Functions MCP server:
    https://<workspace>/api/2.0/mcp/functions/people_catalog/core

Auth (read from ../.env or the environment, in this order):
    DATABRICKS_HOST   e.g. https://adb-7405606829785771.11.azuredatabricks.net
    DATABRICKS_TOKEN  a workspace Personal Access Token (Settings > Developer > Access tokens)
Optional:
    DATABRICKS_WAREHOUSE_NAME  (default: MMX-SQL-Warehouse)
    DATABRICKS_WAREHOUSE_ID    (skip name lookup)

Usage:
    python deploy_functions.py                 # deploy all functions in uc-functions.sql
    python deploy_functions.py --file x.sql    # deploy a different file
"""
import os
import re
import sys
import argparse

from dotenv import load_dotenv
from databricks.sdk import WorkspaceClient
from databricks.sdk.service.sql import StatementState

HERE = os.path.dirname(os.path.abspath(__file__))
load_dotenv(os.path.join(HERE, "..", ".env"), override=True)


def split_statements(sql: str):
    """Split a .sql file into individual statements on semicolons.

    Our functions have no embedded semicolons (single-statement RETURN bodies),
    so a simple split is safe. Comments and blank lines are stripped.
    """
    no_comments = "\n".join(
        line for line in sql.splitlines() if not line.strip().startswith("--")
    )
    return [s.strip() for s in no_comments.split(";") if s.strip()]


def resolve_warehouse_id(w: WorkspaceClient) -> str:
    wid = os.getenv("DATABRICKS_WAREHOUSE_ID")
    if wid:
        return wid
    want = os.getenv("DATABRICKS_WAREHOUSE_NAME", "MMX-SQL-Warehouse")
    for wh in w.warehouses.list():
        if wh.name == want:
            return wh.id
    names = [wh.name for wh in w.warehouses.list()]
    raise SystemExit(f"Warehouse '{want}' not found. Available: {names}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--file", default=os.path.join(HERE, "uc-functions.sql"))
    args = ap.parse_args()

    if not os.getenv("DATABRICKS_HOST") or not os.getenv("DATABRICKS_TOKEN"):
        raise SystemExit(
            "Set DATABRICKS_HOST and DATABRICKS_TOKEN in ../.env first.\n"
            "  DATABRICKS_HOST=https://adb-7405606829785771.11.azuredatabricks.net\n"
            "  DATABRICKS_TOKEN=<your PAT>"
        )

    w = WorkspaceClient()
    warehouse_id = resolve_warehouse_id(w)
    print(f"Workspace : {os.getenv('DATABRICKS_HOST')}")
    print(f"Warehouse : {warehouse_id}")

    with open(args.file, "r", encoding="utf-8") as f:
        statements = split_statements(f.read())
    print(f"Statements: {len(statements)} from {os.path.basename(args.file)}\n")

    for i, stmt in enumerate(statements, 1):
        label = re.sub(r"\s+", " ", stmt)[:80]
        res = w.statement_execution.execute_statement(
            warehouse_id=warehouse_id, statement=stmt, wait_timeout="50s",
            catalog="people_catalog", schema="core",
        )
        state = res.status.state
        if state == StatementState.SUCCEEDED:
            print(f"  [{i:2}] OK    {label}")
        else:
            msg = getattr(res.status.error, "message", state)
            print(f"  [{i:2}] FAIL  {label}\n        -> {msg}")
            sys.exit(1)

    print("\nAll functions deployed. They now appear on the managed MCP server:")
    host = os.getenv("DATABRICKS_HOST").rstrip("/")
    print(f"  {host}/api/2.0/mcp/functions/people_catalog/core")


if __name__ == "__main__":
    main()
