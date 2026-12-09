-- =====================================================================
-- run_sqlite_cli.sql | End-to-End Pure SQLite Runner (Zero Python)
-- Usage (from repo root):
--   sqlite3 outputs/fpa.db ".read run_sqlite_cli.sql"
-- Note: sql/01 through sql/04 are 100% standard SQLite SQL and can also
--       be executed sequentially in DB Browser for SQLite without this file.
-- =====================================================================

.bail on
.echo off

-- 1. Execute all 4 self-contained SQL scripts in order
BEGIN TRANSACTION;
.read sql/01_create_and_seed_data.sql
COMMIT;
.read sql/02_clean_and_reconcile.sql
.read sql/03_analytics_views.sql
.read sql/04_executive_pnl_reports.sql

-- 2. Export all analytical tables/views to CSV in outputs/
.headers on
.mode csv

.once outputs/out_fact_monthly.csv
SELECT fiscal_month, quarter, region, cost_center, account_type, category, actual, budget
FROM fact_monthly
ORDER BY fiscal_month, region, account_type, cost_center, category;

.once outputs/out_recon_checks.csv
SELECT * FROM v_recon_checks;

.once outputs/out_recon_pass_fail.csv
SELECT * FROM v_recon_pass_fail;

.once outputs/out_q1_quarterly_region_margin.csv
SELECT * FROM v_q1_quarterly_region_margin;

.once outputs/out_q2_department_variance.csv
SELECT * FROM v_q2_department_variance;

.once outputs/out_q3_top_unfavourable_drivers.csv
SELECT * FROM v_q3_top_unfavourable_drivers;

.once outputs/out_q4_ytd_cumulative_variance.csv
SELECT * FROM v_q4_ytd_cumulative_variance;

.once outputs/out_exec_pnl_summary.csv
SELECT * FROM v_exec_pnl_summary;

.once outputs/out_op_waterfall.csv
SELECT * FROM v_op_waterfall;

.once outputs/out_dept_scorecard_fy.csv
SELECT * FROM v_dept_scorecard_fy;

.once outputs/out_dept_monthly_trend.csv
SELECT * FROM v_dept_monthly_trend;

.once outputs/out_region_margin_fy.csv
SELECT * FROM v_region_margin_fy;

.once outputs/out_unbudgeted_spend.csv
SELECT * FROM v_unbudgeted_spend;

-- 3. Print control-total verification summary to stdout
.mode column
.headers on
SELECT * FROM v_recon_pass_fail;
