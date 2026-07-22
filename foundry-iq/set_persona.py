#!/usr/bin/env python
"""
Demo persona switch — flips per-user Row-Level Security in Snowflake + Databricks and
the Entra job title, so the SAME signed-in identity sees a different slice of the data
in Cursor (and the Foundry agent).

    python set_persona.py apac      # regional lead: sees ONLY APAC
    python set_persona.py global    # COO: sees ALL regions

What it changes (all keyed to the one demo identity admin@MngEnvMCAP272547.onmicrosoft.com):

  1. Snowflake  RLS keys on CURRENT_ROLE(). We set FOUNDRY_ADMIN.DEFAULT_ROLE
                (the OBO session assumes the user's default role).
                  apac   -> FINANCE_APAC_RO  (only APAC cells)
                  global -> FINANCE_BRAIN_RO (hard-coded full access = all regions)
                Requires the one-time setup in ../snowflake-mcp/create-persona-svc-user.sql
                (run once in Snowsight). After that this is HEADLESS via the key-pair
                `persona_svc` connection — no MFA, no passcode. Skip with --skip-snowflake.

  2. Databricks UC row filter reads people_catalog.security.region_access_map
                (principal -> region, '*' = all). We rewrite the single row for the
                demo principal. Headless via the Databricks SDK (DATABRICKS_TOKEN).
                  apac   -> 'APAC'
                  global -> '*'

  3. Entra      Sets the user's jobTitle so Work IQ / the agent frame the answer through
                that lens. Headless via `az rest` (needs a role that can write users,
                e.g. User Administrator; skip with --skip-entra).
                  apac   -> 'Managing Partner, APAC'
                  global -> 'Chief Operating Officer'

After switching, ask in Cursor e.g. "revenue and headcount by region" — the APAC persona
sees one region, the Global persona sees all five. (Entra title changes take a few minutes
to propagate into Work IQ.)
"""
import os
import sys
import json
import shutil
import argparse
import subprocess

from dotenv import load_dotenv

HERE = os.path.dirname(os.path.abspath(__file__))
load_dotenv(os.path.join(HERE, "..", ".env"), override=True)

# The single demo identity. Snowflake FOUNDRY_ADMIN.LOGIN_NAME == this upn;
# Databricks current_user() == this upn; Entra user == this upn.
UPN = "admin@MngEnvMCAP272547.onmicrosoft.com"
DBX_PRINCIPAL = UPN.lower()          # region_access_map stores lower-case
SNOW_USER = "FOUNDRY_ADMIN"
SNOW_CONN = os.getenv("SNOW_ADMIN_CONNECTION", "persona_svc")  # key-pair service user (headless)

PERSONAS = {
    "apac": {
        "label": "Regional Managing Partner — APAC (sees only APAC)",
        "snow_role": "FINANCE_APAC_RO",
        "dbx_region": "APAC",
        "title": "Managing Partner, APAC",
    },
    "global": {
        "label": "Chief Operating Officer — Global (sees all regions)",
        "snow_role": "FINANCE_BRAIN_RO",
        "dbx_region": "*",
        "title": "Chief Operating Officer",
    },
}

_AZ = shutil.which("az") or ("az.cmd" if os.name == "nt" else "az")
_SNOW = shutil.which("snow") or ("snow.exe" if os.name == "nt" else "snow")


def _run(cmd, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, shell=False, **kw)


def set_snowflake(role: str, passcode: str = "") -> None:
    print(f"[1/3] Snowflake  -> FOUNDRY_ADMIN DEFAULT_ROLE = {role}")
    stmt = (
        f"USE ROLE PERSONA_SWITCHER; "
        f"GRANT ROLE {role} TO USER {SNOW_USER}; "
        f"ALTER USER {SNOW_USER} SET DEFAULT_ROLE = {role};"
    )
    cmd = [_SNOW, "sql", "-c", SNOW_CONN, "-q", stmt]
    if passcode:
        cmd += ["--mfa-passcode", passcode]
    r = _run(cmd)
    if r.returncode != 0:
        raise RuntimeError(f"snow failed:\n{r.stdout}\n{r.stderr}")
    print(f"       OK (role set; RLS now scopes CURRENT_ROLE()={role})")


def set_databricks(region: str) -> None:
    print(f"[2/3] Databricks -> region_access_map[{DBX_PRINCIPAL}] = '{region}'")
    from databricks.sdk import WorkspaceClient
    from databricks.sdk.service.sql import StatementState

    w = WorkspaceClient()
    want = os.getenv("DATABRICKS_WAREHOUSE_NAME", "MMX-SQL-Warehouse")
    wid = os.getenv("DATABRICKS_WAREHOUSE_ID") or next(
        (x.id for x in w.warehouses.list() if x.name == want), None
    )
    if not wid:
        raise RuntimeError(f"Warehouse '{want}' not found.")

    # Rewrite to EXACTLY one row for this principal (a stray '*' row would win the filter).
    stmts = [
        f"DELETE FROM people_catalog.security.region_access_map "
        f"WHERE lower(principal) = lower('{DBX_PRINCIPAL}')",
        f"INSERT INTO people_catalog.security.region_access_map (principal, region) "
        f"VALUES ('{DBX_PRINCIPAL}', '{region}')",
    ]
    for s in stmts:
        res = w.statement_execution.execute_statement(
            warehouse_id=wid, statement=s, wait_timeout="50s",
            catalog="people_catalog", schema="security",
        )
        if res.status.state != StatementState.SUCCEEDED:
            msg = getattr(res.status.error, "message", res.status.state)
            raise RuntimeError(f"Databricks statement failed: {msg}")
    print(f"       OK (row filter now scopes current_user() to region='{region}')")


def set_entra_title(title: str) -> None:
    print(f"[3/3] Entra      -> jobTitle = '{title}'")
    body = json.dumps({"jobTitle": title})
    r = _run([
        _AZ, "rest", "--method", "PATCH",
        "--uri", f"https://graph.microsoft.com/v1.0/users/{UPN}",
        "--headers", "Content-Type=application/json",
        "--body", body,
    ])
    if r.returncode != 0:
        raise RuntimeError(f"az rest failed (need a user-write role like User Administrator):\n{r.stderr}")
    print("       OK (Work IQ picks this up after a few minutes)")


def main():
    ap = argparse.ArgumentParser(description="Switch the demo persona (RLS + title).")
    ap.add_argument("persona", choices=sorted(PERSONAS), help="which persona to activate")
    ap.add_argument("--skip-snowflake", action="store_true", help="don't touch Snowflake (avoids MFA prompt)")
    ap.add_argument("--skip-databricks", action="store_true")
    ap.add_argument("--skip-entra", action="store_true", help="don't change the Entra job title")
    ap.add_argument("--passcode", default="", help="Snowflake MFA TOTP passcode (6 digits) for this run")
    args = ap.parse_args()

    p = PERSONAS[args.persona]
    print(f"\n=== Activating persona: {args.persona.upper()} — {p['label']} ===\n")

    try:
        if not args.skip_snowflake:
            set_snowflake(p["snow_role"], args.passcode)
        else:
            print("[1/3] Snowflake  -> skipped")
        if not args.skip_databricks:
            set_databricks(p["dbx_region"])
        else:
            print("[2/3] Databricks -> skipped")
        if not args.skip_entra:
            set_entra_title(p["title"])
        else:
            print("[3/3] Entra      -> skipped")
    except Exception as e:  # noqa: BLE001
        print(f"\nFAILED: {e}", file=sys.stderr)
        sys.exit(1)

    print(
        f"\nDone. The '{args.persona}' persona is active for {UPN}.\n"
        f"Reload/re-query in Cursor: 'revenue and headcount by region'.\n"
        f"  APAC persona  -> one region only.\n"
        f"  Global persona-> all regions.\n"
    )


if __name__ == "__main__":
    main()
