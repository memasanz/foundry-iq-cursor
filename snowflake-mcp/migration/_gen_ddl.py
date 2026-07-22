import json, os, re

HERE = os.path.dirname(os.path.abspath(__file__))

# ---- 01_tables.sql ---------------------------------------------------------
with open(os.path.join(HERE, "_tables_ddl.json"), encoding="utf-8") as fh:
    tddl = json.load(fh)

tbl = []
tbl.append("-- =============================================================")
tbl.append("-- 01_tables.sql  (auto-generated from the source account)")
tbl.append("-- Base-table structures ONLY. The inline ROW ACCESS POLICY clause has")
tbl.append("-- been removed on purpose: the policy is created and attached later by")
tbl.append("-- rls-setup.sql (which must run after the tables + data exist).")
tbl.append("-- =============================================================")
tbl.append("USE ROLE ACCOUNTADMIN;")
tbl.append("USE WAREHOUSE CONTOSO_WH;")
tbl.append("USE DATABASE FINANCE_DB;")
tbl.append("USE SCHEMA CORE;")
tbl.append("")

policy_re = re.compile(r"\s*WITH ROW ACCESS POLICY [^\n]+ ON \([^)]*\)", re.IGNORECASE)
for row in tddl:
    ddl = row["DDL"]
    ddl = policy_re.sub("", ddl)          # drop the policy clause
    ddl = ddl.rstrip().rstrip(";").rstrip() + ";"
    tbl.append(f"-- {row['OBJ']}")
    tbl.append(ddl)
    tbl.append("")

with open(os.path.join(HERE, "01_tables.sql"), "w", encoding="utf-8") as fh:
    fh.write("\n".join(tbl) + "\n")

# ---- 03_views.sql ----------------------------------------------------------
with open(os.path.join(HERE, "_views_ddl.json"), encoding="utf-8") as fh:
    vddl = json.load(fh)
with open(os.path.join(HERE, "_semantic_view_ddl.json"), encoding="utf-8") as fh:
    svddl = json.load(fh)

vw = []
vw.append("-- =============================================================")
vw.append("-- 03_views.sql  (auto-generated from the source account)")
vw.append("-- Regular views + the semantic view. Run AFTER 01_tables.sql +")
vw.append("-- 02_load_data.sql. Grants to region roles are handled by rls-setup.sql.")
vw.append("-- =============================================================")
vw.append("USE ROLE ACCOUNTADMIN;")
vw.append("USE WAREHOUSE CONTOSO_WH;")
vw.append("USE DATABASE FINANCE_DB;")
vw.append("USE SCHEMA CORE;")
vw.append("")
for row in vddl:
    ddl = row["DDL"].rstrip().rstrip(";").rstrip() + ";"
    vw.append(f"-- {row['OBJ']}")
    vw.append(ddl)
    vw.append("")
# semantic view last (depends on the 3 base tables)
sv = svddl[0]["DDL"].rstrip().rstrip(";").rstrip() + ";"
vw.append("-- FINANCE_PERFORMANCE_SEMANTIC_VIEW (backs the MCP Query_Semantic_Model tool)")
vw.append(sv)
vw.append("")

with open(os.path.join(HERE, "03_views.sql"), "w", encoding="utf-8") as fh:
    fh.write("\n".join(vw) + "\n")

print("wrote 01_tables.sql and 03_views.sql")
