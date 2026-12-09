-- =====================================================================
-- 02_clean_and_reconcile.sql | GL Cleaning, Typing & Budget Reconciliation
-- Dialect: SQLite 3.25+ (Postgres notes inline)
-- Inputs : gl_entries_raw, budget
-- Outputs: v_gl_dedup, v_gl_clean, v_gl_typed,
--          actuals_monthly, budget_typed, fact_monthly
-- =====================================================================

-- STEP 1. De-duplicate GL postings (same entry_id loaded twice) ----------
DROP VIEW IF EXISTS v_gl_dedup;
CREATE VIEW v_gl_dedup AS
SELECT entry_id, post_date, region, cost_center, account_code, category_raw, amount, description
FROM (
    SELECT g.*, ROW_NUMBER() OVER (PARTITION BY entry_id ORDER BY rowid) AS rn  -- Postgres: ORDER BY ctid
    FROM gl_entries_raw g
) d
WHERE rn = 1;

-- STEP 2. Clean region / cost-centre / category labels with CASE WHEN -----
--   Category: free-text label first, GL account code as fallback, else 'Uncategorised'
DROP VIEW IF EXISTS v_gl_clean;
CREATE VIEW v_gl_clean AS
SELECT
    entry_id, post_date,
    substr(post_date, 1, 7)                                              AS fiscal_month,
    'Q' || ((CAST(substr(post_date, 6, 2) AS INTEGER) + 2) / 3)          AS quarter,
    CASE UPPER(TRIM(region))
        WHEN 'NORTH' THEN 'North' WHEN 'N' THEN 'North'
        WHEN 'SOUTH' THEN 'South' WHEN 'S' THEN 'South'
        WHEN 'EAST'  THEN 'East'  WHEN 'E' THEN 'East'
        WHEN 'WEST'  THEN 'West'  WHEN 'W' THEN 'West'
        ELSE 'Unknown' END                                               AS region,
    CASE UPPER(REPLACE(TRIM(cost_center), '.', ''))
        WHEN 'SALES' THEN 'Sales'           WHEN 'SALES DEPT' THEN 'Sales'
        WHEN 'MARKETING' THEN 'Marketing'   WHEN 'MKTG' THEN 'Marketing'
        WHEN 'OPERATIONS' THEN 'Operations' WHEN 'OPS' THEN 'Operations'
        WHEN 'IT' THEN 'IT'
        WHEN 'HR' THEN 'HR'                 WHEN 'HUMAN RESOURCES' THEN 'HR'
        WHEN 'FINANCE' THEN 'Finance'       WHEN 'FIN' THEN 'Finance'
        ELSE 'Unknown' END                                               AS cost_center,
    CASE
        WHEN lbl LIKE 'prod%'                                                     THEN 'Product Revenue'
        WHEN lbl LIKE 'serv%' OR lbl LIKE 'svc%'                                  THEN 'Service Revenue'
        WHEN lbl LIKE '%material%' OR lbl LIKE 'mat.%'                            THEN 'Materials'
        WHEN lbl LIKE 'fulfil%' OR lbl LIKE 'ship%' OR lbl = 'freight' OR lbl LIKE 'logist%' THEN 'Fulfilment & Logistics'
        WHEN lbl LIKE 'salar%' OR lbl LIKE 'payroll%' OR lbl LIKE 'staff%'        THEN 'Salaries & Benefits'
        WHEN lbl LIKE 'mktg%' OR lbl LIKE 'market%' OR lbl LIKE 'ads%' OR lbl LIKE 'advert%' THEN 'Marketing & Advertising'
        WHEN lbl LIKE 'software%' OR lbl = 'saas' OR lbl LIKE 'it software%' OR lbl LIKE 'cloud%' THEN 'Software & IT'
        WHEN lbl LIKE 'trav%' OR lbl = 'trvl' OR lbl = 't&e'                      THEN 'Travel & Entertainment'
        WHEN lbl LIKE 'rent%' OR lbl LIKE 'office rent%' OR lbl LIKE 'facilit%' OR lbl LIKE 'utilit%' THEN 'Facilities & Rent'
        WHEN lbl LIKE 'prof%' OR lbl LIKE 'legal%' OR lbl LIKE 'consult%' OR lbl LIKE 'audit%' THEN 'Professional Fees'
        WHEN account_code = 4000 THEN 'Product Revenue'
        WHEN account_code = 4100 THEN 'Service Revenue'
        WHEN account_code = 5000 THEN 'Materials'
        WHEN account_code = 5100 THEN 'Fulfilment & Logistics'
        WHEN account_code = 6000 THEN 'Salaries & Benefits'
        WHEN account_code = 6100 THEN 'Marketing & Advertising'
        WHEN account_code = 6200 THEN 'Software & IT'
        WHEN account_code = 6300 THEN 'Travel & Entertainment'
        WHEN account_code = 6400 THEN 'Facilities & Rent'
        WHEN account_code = 6500 THEN 'Professional Fees'
        ELSE 'Uncategorised' END                                              AS category,
    CASE WHEN lbl LIKE 'prod%' OR lbl LIKE 'serv%' OR lbl LIKE 'svc%' OR lbl LIKE '%material%' OR lbl LIKE 'mat.%'
              OR lbl LIKE 'fulfil%' OR lbl LIKE 'ship%' OR lbl = 'freight' OR lbl LIKE 'logist%'
              OR lbl LIKE 'salar%' OR lbl LIKE 'payroll%' OR lbl LIKE 'staff%' OR lbl LIKE 'mktg%' OR lbl LIKE 'market%'
              OR lbl LIKE 'ads%' OR lbl LIKE 'advert%' OR lbl LIKE 'software%' OR lbl = 'saas' OR lbl LIKE 'it software%'
              OR lbl LIKE 'cloud%' OR lbl LIKE 'trav%' OR lbl = 'trvl' OR lbl = 't&e' OR lbl LIKE 'rent%'
              OR lbl LIKE 'office rent%' OR lbl LIKE 'facilit%' OR lbl LIKE 'utilit%' OR lbl LIKE 'prof%'
              OR lbl LIKE 'legal%' OR lbl LIKE 'consult%' OR lbl LIKE 'audit%'
         THEN 0 ELSE 1 END                                                    AS label_unmapped,
    amount
FROM (SELECT *, LOWER(TRIM(COALESCE(category_raw, ''))) AS lbl FROM v_gl_dedup) x;

DROP VIEW IF EXISTS v_gl_typed;
CREATE VIEW v_gl_typed AS
SELECT *,
       CASE WHEN category IN ('Product Revenue', 'Service Revenue') THEN 'Revenue'
            WHEN category IN ('Materials', 'Fulfilment & Logistics') THEN 'COGS'
            ELSE 'Opex' END AS account_type
FROM v_gl_clean;

-- STEP 3. Aggregate actuals & budget by cost centre, month, account type --
DROP TABLE IF EXISTS actuals_monthly;
CREATE TABLE actuals_monthly AS
SELECT fiscal_month, quarter, region, cost_center, account_type, category,
       ROUND(SUM(amount), 2) AS actual,
       COUNT(*)              AS n_entries
FROM v_gl_typed
GROUP BY fiscal_month, quarter, region, cost_center, account_type, category;

DROP TABLE IF EXISTS budget_typed;
CREATE TABLE budget_typed AS
SELECT fiscal_month,
       'Q' || ((CAST(substr(fiscal_month, 6, 2) AS INTEGER) + 2) / 3) AS quarter,
       region, cost_center,
       CASE WHEN category IN ('Product Revenue', 'Service Revenue') THEN 'Revenue'
            WHEN category IN ('Materials', 'Fulfilment & Logistics') THEN 'COGS'
            ELSE 'Opex' END AS account_type,
       category,
       ROUND(SUM(budget_amount), 2) AS budget
FROM budget
GROUP BY fiscal_month, region, cost_center, category;

-- STEP 4. Reconcile GL to budget (UNION-of-keys catches unbudgeted spend
--         and budget lines with no actuals; avoids FULL JOIN for SQLite compat)
DROP TABLE IF EXISTS fact_monthly;
CREATE TABLE fact_monthly AS
WITH keys AS (
    SELECT fiscal_month, quarter, region, cost_center, account_type, category FROM actuals_monthly
    UNION
    SELECT fiscal_month, quarter, region, cost_center, account_type, category FROM budget_typed
)
SELECT k.fiscal_month, k.quarter, k.region, k.cost_center, k.account_type, k.category,
       COALESCE(a.actual, 0) AS actual,
       COALESCE(b.budget, 0) AS budget,
       -- Sign convention (favourable-positive):
       --   Revenue = Actual - Budget ; Costs (COGS / Opex) = Budget - Actual
       ROUND(CASE WHEN k.account_type = 'Revenue' THEN COALESCE(a.actual, 0) - COALESCE(b.budget, 0)
                  ELSE COALESCE(b.budget, 0) - COALESCE(a.actual, 0) END, 2) AS variance_fav
FROM keys k
LEFT JOIN actuals_monthly a
       ON a.fiscal_month = k.fiscal_month
      AND a.region       = k.region
      AND a.cost_center  = k.cost_center
      AND a.category     = k.category
LEFT JOIN budget_typed b
       ON b.fiscal_month = k.fiscal_month
      AND b.region       = k.region
      AND b.cost_center  = k.cost_center
      AND b.category     = k.category;

CREATE INDEX idx_fact_monthly_grain ON fact_monthly (fiscal_month, region, cost_center, account_type, category);
CREATE INDEX idx_fact_monthly_qtr   ON fact_monthly (quarter, region, account_type);
