-- =====================================================================
-- 04_executive_pnl_reports.sql | Executive P&L, Waterfall, Dept & Region Reports
-- Pure-SQL equivalents of every analytical sheet in the FP&A dashboard:
--   - v_exec_pnl_summary    (Executive P&L + Gross/Operating Margin %)
--   - v_op_waterfall        (Operating-Profit bridge: Budget -> Actual)
--   - v_dept_scorecard_fy   (Full-year department spend scorecard)
--   - v_dept_monthly_trend  (12-month department spend & cumulative variance)
--   - v_region_margin_fy    (Full-year regional operating margin + Total)
--   - v_unbudgeted_spend    (Audit of actuals with zero budget line)
--   - v_recon_pass_fail     (Automated PASS/FAIL control-total checks)
-- =====================================================================

-- 1. Executive FY2025 P&L Summary (with Gross & Operating Margin %)
DROP VIEW IF EXISTS v_exec_pnl_summary;
CREATE VIEW v_exec_pnl_summary AS
WITH line_totals AS (
    SELECT account_type, category,
           ROUND(SUM(actual), 2)       AS actual,
           ROUND(SUM(budget), 2)       AS budget,
           ROUND(SUM(variance_fav), 2) AS variance_fav
    FROM fact_monthly
    GROUP BY account_type, category
),
agg AS (
    SELECT
        SUM(CASE WHEN account_type = 'Revenue' THEN actual ELSE 0 END) AS rev_a,
        SUM(CASE WHEN account_type = 'Revenue' THEN budget ELSE 0 END) AS rev_b,
        SUM(CASE WHEN account_type = 'COGS'    THEN actual ELSE 0 END) AS cogs_a,
        SUM(CASE WHEN account_type = 'COGS'    THEN budget ELSE 0 END) AS cogs_b,
        SUM(CASE WHEN account_type = 'Opex'    THEN actual ELSE 0 END) AS opex_a,
        SUM(CASE WHEN account_type = 'Opex'    THEN budget ELSE 0 END) AS opex_b
    FROM fact_monthly
),
pnl_rows AS (
    SELECT 10 AS sort_order, account_type AS section, category AS line_item, actual, budget, variance_fav,
           CASE WHEN budget = 0 THEN NULL ELSE ROUND(100.0 * variance_fav / ABS(budget), 1) END AS variance_pct
    FROM line_totals WHERE account_type = 'Revenue'
    UNION ALL
    SELECT 19, 'Subtotal', 'Total Revenue', ROUND(rev_a, 2), ROUND(rev_b, 2), ROUND(rev_a - rev_b, 2),
           ROUND(100.0 * (rev_a - rev_b) / rev_b, 1) FROM agg
    UNION ALL
    SELECT 20, account_type, category, actual, budget, variance_fav,
           CASE WHEN budget = 0 THEN NULL ELSE ROUND(100.0 * variance_fav / ABS(budget), 1) END
    FROM line_totals WHERE account_type = 'COGS'
    UNION ALL
    SELECT 29, 'Subtotal', 'Total COGS', ROUND(cogs_a, 2), ROUND(cogs_b, 2), ROUND(cogs_b - cogs_a, 2),
           ROUND(100.0 * (cogs_b - cogs_a) / cogs_b, 1) FROM agg
    UNION ALL
    SELECT 30, 'Profit', 'Gross Profit',
           ROUND(rev_a - cogs_a, 2), ROUND(rev_b - cogs_b, 2),
           ROUND((rev_a - cogs_a) - (rev_b - cogs_b), 2),
           ROUND(100.0 * ((rev_a - cogs_a) - (rev_b - cogs_b)) / (rev_b - cogs_b), 1) FROM agg
    UNION ALL
    SELECT 31, 'Margin %', 'Gross Margin %',
           ROUND(100.0 * (rev_a - cogs_a) / rev_a, 1),
           ROUND(100.0 * (rev_b - cogs_b) / rev_b, 1),
           ROUND(100.0 * ((rev_a - cogs_a) / rev_a - (rev_b - cogs_b) / rev_b), 1),
           NULL FROM agg
    UNION ALL
    SELECT 40, account_type, category, actual, budget, variance_fav,
           CASE WHEN budget = 0 THEN NULL ELSE ROUND(100.0 * variance_fav / ABS(budget), 1) END
    FROM line_totals WHERE account_type = 'Opex'
    UNION ALL
    SELECT 49, 'Subtotal', 'Total Opex', ROUND(opex_a, 2), ROUND(opex_b, 2), ROUND(opex_b - opex_a, 2),
           ROUND(100.0 * (opex_b - opex_a) / opex_b, 1) FROM agg
    UNION ALL
    SELECT 50, 'Profit', 'Operating Profit',
           ROUND(rev_a - cogs_a - opex_a, 2), ROUND(rev_b - cogs_b - opex_b, 2),
           ROUND((rev_a - cogs_a - opex_a) - (rev_b - cogs_b - opex_b), 2),
           ROUND(100.0 * ((rev_a - cogs_a - opex_a) - (rev_b - cogs_b - opex_b)) / (rev_b - cogs_b - opex_b), 1) FROM agg
    UNION ALL
    SELECT 51, 'Margin %', 'Operating Margin %',
           ROUND(100.0 * (rev_a - cogs_a - opex_a) / rev_a, 1),
           ROUND(100.0 * (rev_b - cogs_b - opex_b) / rev_b, 1),
           ROUND(100.0 * ((rev_a - cogs_a - opex_a) / rev_a - (rev_b - cogs_b - opex_b) / rev_b), 1),
           NULL FROM agg
)
SELECT section, line_item, actual, budget, variance_fav, variance_pct,
       CASE WHEN ABS(variance_fav) < 0.05 THEN '-'
            WHEN variance_fav > 0 THEN 'Fav'
            ELSE 'Unfav' END AS flag
FROM pnl_rows
ORDER BY sort_order, line_item;

-- 2. Operating-Profit Waterfall Bridge (Budget OP -> Category Variances -> Actual OP)
DROP VIEW IF EXISTS v_op_waterfall;
CREATE VIEW v_op_waterfall AS
WITH totals AS (
    SELECT
        ROUND(SUM(CASE WHEN account_type = 'Revenue' THEN budget ELSE -budget END), 2) AS op_budget,
        ROUND(SUM(CASE WHEN account_type = 'Revenue' THEN actual ELSE -actual END), 2) AS op_actual
    FROM fact_monthly
),
cat_vars AS (
    SELECT
        ROW_NUMBER() OVER (ORDER BY
            CASE account_type WHEN 'Revenue' THEN 1 WHEN 'COGS' THEN 2 ELSE 3 END,
            SUM(variance_fav) DESC
        ) AS step_no,
        category AS step_label,
        account_type,
        ROUND(SUM(variance_fav), 2) AS amount
    FROM fact_monthly
    GROUP BY account_type, category
),
bridge AS (
    SELECT 0 AS step_no, 'Budget Operating Profit' AS step_label, 'Start' AS step_type, op_budget AS amount FROM totals
    UNION ALL
    SELECT step_no, step_label, account_type, amount FROM cat_vars
),
running AS (
    SELECT step_no, step_label, step_type, amount,
           ROUND(SUM(amount) OVER (ORDER BY step_no), 2) AS running_op,
           ROUND(COALESCE(SUM(amount) OVER (ORDER BY step_no ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0), 2) AS prev_op
    FROM bridge
)
SELECT step_no, step_label, step_type, amount, running_op,
       CASE WHEN step_type = 'Start' THEN 0
            ELSE MIN(prev_op, running_op) END AS base_hidden,
       CASE WHEN step_type <> 'Start' AND amount > 0 THEN amount ELSE 0 END AS favourable,
       CASE WHEN step_type <> 'Start' AND amount < 0 THEN ABS(amount) ELSE 0 END AS unfavourable
FROM running
UNION ALL
SELECT 99, 'Actual Operating Profit', 'End', op_actual, op_actual, 0, 0, 0 FROM totals
ORDER BY step_no;

-- 3. Full-Year Department Spend Scorecard (COGS + Opex)
DROP VIEW IF EXISTS v_dept_scorecard_fy;
CREATE VIEW v_dept_scorecard_fy AS
SELECT cost_center,
       ROUND(SUM(actual), 2)       AS spend_actual,
       ROUND(SUM(budget), 2)       AS spend_budget,
       ROUND(SUM(variance_fav), 2) AS variance_fav,
       ROUND(100.0 * SUM(variance_fav) / ABS(SUM(budget)), 1) AS variance_pct,
       CASE WHEN SUM(variance_fav) >= 0 THEN 'Fav' ELSE 'Unfav' END AS flag
FROM fact_monthly
WHERE account_type <> 'Revenue'
GROUP BY cost_center
ORDER BY variance_fav ASC;

-- 4. 12-Month Department Spend Trend with Cumulative Variance
DROP VIEW IF EXISTS v_dept_monthly_trend;
CREATE VIEW v_dept_monthly_trend AS
WITH m AS (
    SELECT cost_center, fiscal_month,
           ROUND(SUM(actual), 2)       AS spend_actual,
           ROUND(SUM(budget), 2)       AS spend_budget,
           ROUND(SUM(variance_fav), 2) AS variance_fav
    FROM fact_monthly
    WHERE account_type <> 'Revenue'
    GROUP BY cost_center, fiscal_month
)
SELECT cost_center, fiscal_month, spend_actual, spend_budget, variance_fav,
       ROUND(SUM(variance_fav) OVER (PARTITION BY cost_center ORDER BY fiscal_month), 2) AS cumulative_var
FROM m
ORDER BY cost_center, fiscal_month;

-- 5. Full-Year Regional Operating Margin Summary (with Total row)
DROP VIEW IF EXISTS v_region_margin_fy;
CREATE VIEW v_region_margin_fy AS
WITH r AS (
    SELECT region,
           SUM(CASE WHEN account_type = 'Revenue' THEN actual ELSE 0 END)  AS rev_a,
           SUM(CASE WHEN account_type = 'Revenue' THEN budget ELSE 0 END)  AS rev_b,
           SUM(CASE WHEN account_type <> 'Revenue' THEN actual ELSE 0 END) AS cost_a,
           SUM(CASE WHEN account_type <> 'Revenue' THEN budget ELSE 0 END) AS cost_b
    FROM fact_monthly
    GROUP BY region
),
all_r AS (
    SELECT 1 AS sort_ord, region, rev_a, rev_b, cost_a, cost_b FROM r
    UNION ALL
    SELECT 2, 'Total', SUM(rev_a), SUM(rev_b), SUM(cost_a), SUM(cost_b) FROM r
)
SELECT region,
       ROUND(rev_a, 2) AS revenue_actual,
       ROUND(rev_b, 2) AS revenue_budget,
       ROUND(rev_a - cost_a, 2) AS op_profit_actual,
       ROUND(rev_b - cost_b, 2) AS op_profit_budget,
       ROUND(100.0 * (rev_a - cost_a) / rev_a, 1) AS op_margin_actual_pct,
       ROUND(100.0 * (rev_b - cost_b) / rev_b, 1) AS op_margin_budget_pct,
       ROUND(100.0 * ((rev_a - cost_a) / rev_a - (rev_b - cost_b) / rev_b), 1) AS margin_var_pts,
       ROUND((rev_a - cost_a) - (rev_b - cost_b), 2) AS op_profit_var
FROM all_r
ORDER BY sort_ord, op_margin_actual_pct DESC;

-- 6. Unbudgeted Spend Audit (lines with Actual > 0 and Budget = 0)
DROP VIEW IF EXISTS v_unbudgeted_spend;
CREATE VIEW v_unbudgeted_spend AS
SELECT fiscal_month, quarter, region, cost_center, category,
       ROUND(actual, 2) AS actual_unbudgeted
FROM fact_monthly
WHERE budget = 0 AND actual <> 0 AND account_type <> 'Revenue'
ORDER BY fiscal_month, region, cost_center, category;

-- 7. Automated Control-Total Reconciliation Checks (PASS / FAIL)
DROP VIEW IF EXISTS v_recon_pass_fail;
CREATE VIEW v_recon_pass_fail AS
SELECT 'Actuals reconciled to de-duplicated GL (cent exact)' AS check_name,
       ROUND((SELECT SUM(actual) FROM fact_monthly), 2)     AS fact_total,
       ROUND((SELECT SUM(amount) FROM v_gl_dedup), 2)       AS source_total,
       ROUND((SELECT SUM(actual) FROM fact_monthly) - (SELECT SUM(amount) FROM v_gl_dedup), 4) AS diff,
       CASE WHEN ABS((SELECT SUM(actual) FROM fact_monthly) - (SELECT SUM(amount) FROM v_gl_dedup)) < 0.01
            THEN 'PASS' ELSE 'FAIL' END AS status
UNION ALL
SELECT 'Budget reconciled to source budget file (cent exact)',
       ROUND((SELECT SUM(budget) FROM fact_monthly), 2),
       ROUND((SELECT SUM(budget_amount) FROM budget), 2),
       ROUND((SELECT SUM(budget) FROM fact_monthly) - (SELECT SUM(budget_amount) FROM budget), 4),
       CASE WHEN ABS((SELECT SUM(budget) FROM fact_monthly) - (SELECT SUM(budget_amount) FROM budget)) < 0.01
            THEN 'PASS' ELSE 'FAIL' END
UNION ALL
SELECT 'Waterfall bridge reconciles to Actual Operating Profit',
       (SELECT running_op FROM v_op_waterfall WHERE step_no = 11),
       (SELECT amount     FROM v_op_waterfall WHERE step_no = 99),
       ROUND((SELECT running_op FROM v_op_waterfall WHERE step_no = 11) - (SELECT amount FROM v_op_waterfall WHERE step_no = 99), 4),
       CASE WHEN ABS((SELECT running_op FROM v_op_waterfall WHERE step_no = 11) - (SELECT amount FROM v_op_waterfall WHERE step_no = 99)) < 0.01
            THEN 'PASS' ELSE 'FAIL' END
UNION ALL
SELECT 'Budget lines with zero actual (count)',
       (SELECT COUNT(*) FROM fact_monthly WHERE actual = 0 AND budget > 0),
       0,
       (SELECT COUNT(*) FROM fact_monthly WHERE actual = 0 AND budget > 0),
       'INFO';
