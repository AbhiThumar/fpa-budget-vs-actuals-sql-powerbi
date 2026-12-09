-- =====================================================================
-- 03_analytics_views.sql | Core FP&A Variance & Margin Views
-- =====================================================================

-- 1. Control totals & data-quality reconciliation summary
DROP VIEW IF EXISTS v_recon_checks;
CREATE VIEW v_recon_checks AS
SELECT 'Raw GL rows' AS metric, COUNT(*) AS value FROM gl_entries_raw
UNION ALL SELECT 'Duplicate rows removed', (SELECT COUNT(*) FROM gl_entries_raw) - (SELECT COUNT(*) FROM v_gl_dedup)
UNION ALL SELECT 'Raw GL total ($)', ROUND(SUM(amount), 2) FROM gl_entries_raw
UNION ALL SELECT 'De-duplicated GL total ($)', ROUND(SUM(amount), 2) FROM v_gl_dedup
UNION ALL SELECT 'GL entries resolved via account code (label unmapped)', COUNT(*) FROM v_gl_clean WHERE label_unmapped = 1 AND category <> 'Uncategorised'
UNION ALL SELECT 'GL entries left Uncategorised', COUNT(*) FROM v_gl_clean WHERE category = 'Uncategorised'
UNION ALL SELECT 'Budget file total ($)', ROUND(SUM(budget_amount), 2) FROM budget;

-- 2. Q1: Regional operating margin vs budget by quarter (with RANK)
DROP VIEW IF EXISTS v_q1_quarterly_region_margin;
CREATE VIEW v_q1_quarterly_region_margin AS
WITH p AS (
    SELECT region, quarter,
           SUM(CASE WHEN account_type = 'Revenue' THEN actual ELSE 0 END)  AS rev_a,
           SUM(CASE WHEN account_type = 'Revenue' THEN budget ELSE 0 END)  AS rev_b,
           SUM(CASE WHEN account_type <> 'Revenue' THEN actual ELSE 0 END) AS cost_a,
           SUM(CASE WHEN account_type <> 'Revenue' THEN budget ELSE 0 END) AS cost_b
    FROM fact_monthly
    GROUP BY region, quarter
)
SELECT region, quarter,
       ROUND(rev_a, 0) AS revenue_actual,
       ROUND(rev_b, 0) AS revenue_budget,
       ROUND(rev_a - cost_a, 0) AS op_profit_actual,
       ROUND(rev_b - cost_b, 0) AS op_profit_budget,
       ROUND(100.0 * (rev_a - cost_a) / rev_a, 1) AS op_margin_actual_pct,
       ROUND(100.0 * (rev_b - cost_b) / rev_b, 1) AS op_margin_budget_pct,
       ROUND(100.0 * ((rev_a - cost_a) / rev_a - (rev_b - cost_b) / rev_b), 1) AS margin_var_pts,
       RANK() OVER (PARTITION BY quarter ORDER BY (rev_a - cost_a) / rev_a DESC) AS margin_rank_in_quarter
FROM p
ORDER BY quarter, margin_rank_in_quarter;

-- 3. Q2: Departmental spend (COGS + Opex) vs budget by quarter
DROP VIEW IF EXISTS v_q2_department_variance;
CREATE VIEW v_q2_department_variance AS
SELECT cost_center, quarter,
       ROUND(SUM(actual), 0) AS spend_actual,
       ROUND(SUM(budget), 0) AS spend_budget,
       ROUND(SUM(variance_fav), 0) AS variance_fav,
       ROUND(100.0 * SUM(variance_fav) / SUM(budget), 1) AS variance_pct,
       CASE WHEN SUM(variance_fav) >= 0 THEN 'Fav' ELSE 'Unfav' END AS flag
FROM fact_monthly
WHERE account_type <> 'Revenue'
GROUP BY cost_center, quarter
ORDER BY cost_center, quarter;

-- 4. Q3: Top 10 unfavourable variance drivers (quarter / region / dept / category)
DROP VIEW IF EXISTS v_q3_top_unfavourable_drivers;
CREATE VIEW v_q3_top_unfavourable_drivers AS
SELECT * FROM (
    SELECT quarter, region, cost_center, category,
           ROUND(SUM(actual), 0)       AS actual,
           ROUND(SUM(budget), 0)       AS budget,
           ROUND(SUM(variance_fav), 0) AS variance_fav,
           RANK() OVER (ORDER BY SUM(variance_fav) ASC) AS rnk
    FROM fact_monthly
    GROUP BY quarter, region, cost_center, category
)
WHERE rnk <= 10
ORDER BY rnk;

-- 5. Q4: Month-by-month operating-profit variance with running YTD total
DROP VIEW IF EXISTS v_q4_ytd_cumulative_variance;
CREATE VIEW v_q4_ytd_cumulative_variance AS
WITH m AS (
    SELECT fiscal_month,
           SUM(CASE WHEN account_type = 'Revenue' THEN actual - budget ELSE budget - actual END) AS op_var
    FROM fact_monthly
    GROUP BY fiscal_month
)
SELECT fiscal_month,
       ROUND(op_var, 0) AS op_profit_variance,
       ROUND(SUM(op_var) OVER (ORDER BY fiscal_month), 0) AS ytd_cumulative_variance
FROM m
ORDER BY fiscal_month;
