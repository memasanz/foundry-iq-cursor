-- =============================================================
-- 03_views.sql  (auto-generated from the source account)
-- Regular views + the semantic view. Run AFTER 01_tables.sql +
-- 02_load_data.sql. Grants to region roles are handled by rls-setup.sql.
-- =============================================================
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE CONTOSO_WH;
USE DATABASE FINANCE_DB;
USE SCHEMA CORE;

-- FINANCE_PERFORMANCE_VW
create or replace view FINANCE_PERFORMANCE_VW(
	CELL_ID,
	CELL_NAME,
	CELL_TYPE,
	REGION,
	INDUSTRY,
	SENIOR_PARTNER_ID,
	FISCAL_PERIOD,
	REVENUE_USD,
	COST_USD,
	MARGIN_USD,
	MARGIN_PCT,
	SALES_PIPELINE_USD,
	BOOKINGS_USD,
	FORECAST_REVENUE_USD,
	TARGET_REVENUE_USD,
	TARGET_MARGIN_PCT,
	FINANCIAL_HEALTH_SCORE,
	GROWTH_SCORE,
	PROFITABILITY_SCORE,
	PIPELINE_SCORE,
	OVERALL_PERFORMANCE_SCORE,
	PERFORMANCE_BAND,
	SCORE_EXPLANATION
) as
SELECT
    c.cell_id, c.cell_name, c.cell_type, c.region, c.industry, c.senior_partner_id,
    f.fiscal_period,
    f.revenue_usd, f.cost_usd, f.margin_usd, f.margin_pct,
    f.sales_pipeline_usd, f.bookings_usd, f.forecast_revenue_usd,
    f.target_revenue_usd, f.target_margin_pct,
    p.financial_health_score, p.growth_score, p.profitability_score, p.pipeline_score,
    p.overall_performance_score, p.performance_band, p.score_explanation
FROM FINANCE_DB.CORE.DIM_CELL c
JOIN FINANCE_DB.CORE.FACT_CELL_FINANCIALS f
    ON f.cell_id = c.cell_id
JOIN FINANCE_DB.CORE.FACT_CELL_PERFORMANCE_SCORE p
    ON p.cell_id = c.cell_id AND p.fiscal_period = f.fiscal_period;

-- KG_EDGES
create or replace view KG_EDGES(
	SRC_TYPE,
	SRC_ID,
	RELATIONSHIP,
	DST_TYPE,
	DST_ID
) as
SELECT 'Cell' AS src_type, cell_id AS src_id,
       'HAS_FINANCIALS' AS relationship,
       'FinancialMetric' AS dst_type, financial_id AS dst_id
FROM FINANCE_DB.CORE.FACT_CELL_FINANCIALS
UNION ALL
SELECT 'Cell', cell_id, 'HAS_PERFORMANCE_SCORE', 'PerformanceScore', performance_score_id
FROM FINANCE_DB.CORE.FACT_CELL_PERFORMANCE_SCORE
UNION ALL
SELECT 'PerformanceScore', performance_score_id, 'MEASURED_IN', 'FiscalPeriod', fiscal_period
FROM FINANCE_DB.CORE.FACT_CELL_PERFORMANCE_SCORE
UNION ALL
SELECT 'BusinessDefinition', definition_id,
       'DEFINES', 'BusinessTerm', business_term
FROM FINANCE_DB.CORE.DIM_PERFORMANCE_DEFINITION
WHERE business_term IN ('performance', 'cell');

-- KG_NODE_BUSINESS_DEFINITION
create or replace view KG_NODE_BUSINESS_DEFINITION(
	NODE_ID,
	NODE_TYPE,
	LABEL,
	PROPERTIES
) as
SELECT definition_id AS node_id, 'BusinessDefinition' AS node_type,
       business_term AS label,
       OBJECT_CONSTRUCT('definition_text', definition_text,
                        'calculation_logic', calculation_logic,
                        'owner_domain', owner_domain) AS properties
FROM FINANCE_DB.CORE.DIM_PERFORMANCE_DEFINITION;

-- KG_NODE_CELL
create or replace view KG_NODE_CELL(
	NODE_ID,
	NODE_TYPE,
	LABEL,
	PROPERTIES
) as
SELECT cell_id AS node_id, 'Cell' AS node_type, cell_name AS label,
       OBJECT_CONSTRUCT('region', region, 'industry', industry,
                        'senior_partner_id', senior_partner_id) AS properties
FROM FINANCE_DB.CORE.DIM_CELL;

-- KG_NODE_FINANCIAL_METRIC
create or replace view KG_NODE_FINANCIAL_METRIC(
	NODE_ID,
	NODE_TYPE,
	LABEL,
	PROPERTIES
) as
SELECT financial_id AS node_id, 'FinancialMetric' AS node_type,
       cell_id || ' ' || fiscal_period AS label,
       OBJECT_CONSTRUCT('cell_id', cell_id, 'fiscal_period', fiscal_period,
                        'revenue_usd', revenue_usd, 'margin_pct', margin_pct) AS properties
FROM FINANCE_DB.CORE.FACT_CELL_FINANCIALS;

-- KG_NODE_FISCAL_PERIOD
create or replace view KG_NODE_FISCAL_PERIOD(
	NODE_ID,
	NODE_TYPE,
	LABEL,
	PROPERTIES
) as
SELECT DISTINCT fiscal_period AS node_id, 'FiscalPeriod' AS node_type,
       fiscal_period AS label, OBJECT_CONSTRUCT('fiscal_period', fiscal_period) AS properties
FROM FINANCE_DB.CORE.FACT_CELL_PERFORMANCE_SCORE;

-- KG_NODE_PERFORMANCE_SCORE
create or replace view KG_NODE_PERFORMANCE_SCORE(
	NODE_ID,
	NODE_TYPE,
	LABEL,
	PROPERTIES
) as
SELECT performance_score_id AS node_id, 'PerformanceScore' AS node_type,
       cell_id || ' ' || fiscal_period AS label,
       OBJECT_CONSTRUCT('cell_id', cell_id, 'fiscal_period', fiscal_period,
                        'overall_performance_score', overall_performance_score,
                        'performance_band', performance_band) AS properties
FROM FINANCE_DB.CORE.FACT_CELL_PERFORMANCE_SCORE;

-- FINANCE_PERFORMANCE_SEMANTIC_VIEW (backs the MCP Query_Semantic_Model tool)
create or replace semantic view FINANCE_PERFORMANCE_SEMANTIC_VIEW
	tables (
		CELL as FINANCE_DB.CORE.DIM_CELL primary key (CELL_ID) with synonyms=('team','business cell','partner cell','unit') comment='Governed delivery unit for which finance performance is measured',
		FINANCIALS as FINANCE_DB.CORE.FACT_CELL_FINANCIALS primary key (FINANCIAL_ID) comment='Per-cell, per-period financials',
		PERF as FINANCE_DB.CORE.FACT_CELL_PERFORMANCE_SCORE primary key (PERFORMANCE_SCORE_ID) comment='Per-cell, per-period performance scores'
	)
	relationships (
		FINANCIALS_TO_CELL as FINANCIALS(CELL_ID) references CELL(CELL_ID),
		PERF_TO_CELL as PERF(CELL_ID) references CELL(CELL_ID)
	)
	facts (
		FINANCIALS.REVENUE as financials.revenue_usd,
		FINANCIALS.COST as financials.cost_usd,
		FINANCIALS.MARGIN as financials.margin_usd,
		FINANCIALS.MARGIN_PERCENT as financials.margin_pct,
		FINANCIALS.PIPELINE as financials.sales_pipeline_usd,
		FINANCIALS.BOOKINGS as financials.bookings_usd,
		FINANCIALS.TARGET_REVENUE as financials.target_revenue_usd,
		PERF.OVERALL_SCORE as perf.overall_performance_score
	)
	dimensions (
		CELL.CELL_NAME as cell.cell_name with synonyms=('cell','team','business cell','unit') comment='Cell display name',
		CELL.REGION as cell.region,
		CELL.INDUSTRY as cell.industry,
		FINANCIALS.FIN_FISCAL_PERIOD as financials.fiscal_period with synonyms=('quarter','period') comment='Finance fiscal period',
		PERF.PERF_FISCAL_PERIOD as perf.fiscal_period with synonyms=('quarter','period'),
		PERF.PERFORMANCE_BAND as perf.performance_band with synonyms=('band','health band','status')
	)
	metrics (
		FINANCIALS.TOTAL_REVENUE as SUM(financials.revenue_usd) with synonyms=('revenue','total revenue') comment='Total revenue across selected cells and periods',
		FINANCIALS.TOTAL_COST as SUM(financials.cost_usd),
		FINANCIALS.TOTAL_MARGIN as SUM(financials.margin_usd),
		FINANCIALS.AVERAGE_MARGIN_PCT as AVG(financials.margin_pct) with synonyms=('margin percentage','margin pct'),
		FINANCIALS.TOTAL_PIPELINE as SUM(financials.sales_pipeline_usd) with synonyms=('sales pipeline','opportunity pipeline','future revenue'),
		FINANCIALS.TOTAL_BOOKINGS as SUM(financials.bookings_usd),
		FINANCIALS.PIPELINE_COVERAGE_RATIO as SUM(financials.sales_pipeline_usd) / NULLIF(SUM(financials.target_revenue_usd), 0) with synonyms=('pipeline coverage'),
		PERF.AVERAGE_PERFORMANCE_SCORE as AVG(perf.overall_performance_score) with synonyms=('performance','health','score','cell performance','how is my cell doing')
	)
	comment='Finance performance semantics for a cell (performance, revenue, margin, pipeline)';

