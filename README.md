# FP&A Budget vs. Actuals Variance Dashboard (SQLite + Power BI)

End-to-end Financial Planning & Analysis (FP&A) data pipeline and executive variance dashboard built in **100% self-contained SQLite SQL** and **Power BI Desktop (DAX)**.

> **Note:** All data is **synthetic** (fictional multi-region retailer, FY2025, seed `2025`), created for portfolio demonstration — not real company data.
> **Non-technical reader?** Open the plain-English walkthrough with embedded screenshots: [docs/FPA_Executive_Project_Walkthrough.docx](docs/FPA_Executive_Project_Walkthrough.docx).

---

## Business Question
> *Why did departmental spending and regional operating margins miss or beat the quarterly FY2025 budget?*

---

## Dashboard Previews (Power BI Desktop)

### 1. Executive P&L & Operating Profit Variance Bridge
![Executive P&L Dashboard](powerbi/screenshots/01_exec_pnl.png)

### 2. Departmental Spend Drill-Down & Top 10 Unfavourable Drivers
![Departmental Spend Drill-Down](powerbi/screenshots/02_dept_drilldown.png)

### 3. Regional Operating Margin & SQL Control-Total Reconciliation Audit
![Regional Operating Margin and SQL Audit](powerbi/screenshots/03_region_margin.png)

---

## Key FY2025 Findings
| Metric | Actual | Budget | Variance ($) | Variance (%) | Status |
| :--- | ---: | ---: | ---: | ---: | :---: |
| **Total Revenue** | $79.09M | $78.72M | +$0.37M | +0.5% | Fav |
| **Gross Profit** | $45.24M | $45.56M | -$0.32M | -0.7% | Unfav |
| **Operating Profit** | $11.00M | $11.76M | -$0.77M | -6.5% | Unfav |
| **Operating Margin** | 13.9% | 14.9% | -1.0 pts | — | Unfav |
| **Unbudgeted Spend Flagged** | $231.8K | $0 | -$231.8K | n/a | Unfav |

- **Quarterly OP Variance Trajectory:** Q1 `+$179K` → Q2 `-$97K` → Q3 `-$388K` → Q4 `-$461K` (Q1 beat budget on cost control; cost inflation eroded margins from Q2 onward).
- **Top Adverse Drivers:** Materials (`-$550K`), Software & IT (`-$369K`), Professional Fees (`-$272K`), Marketing & Advertising (`-$191K`).
- **Top Favourable Offsets:** Travel & Entertainment (`+$571K`), Service Revenue (`+$380K`).
- **Regional Performance:** West (`17.3%`, `0.0 pts`) and East (`16.6%`, `-0.5 pts`) held up best; South (`7.8%`, `-2.7 pts`) missed sharply on Q2–Q3 Product Revenue, and North (`11.5%`, `-1.8 pts`) trailed budget.
- **Data Quality Caught & Reconciled:** 45 duplicate GL postings removed via `ROW_NUMBER()`, 392 blank/`Misc` category labels resolved via GL account-code fallback, 6 suspense postings (`9999`) isolated as `Uncategorised`, and `$231.8K` of unbudgeted spend (Q2–Q3 IT consulting + suspense) captured via a `UNION`-of-keys reconciliation join. All control totals reconcile to `$0.00` (`PASS`).

---

## Architecture & Techniques Demonstrated

### 1. SQL Layer (`sql/` — Pure SQLite 3.25+, zero Python required)
- **Self-Contained Seeding (`01_create_and_seed_data.sql`):** DDL + batched `INSERT`s for all 6,407 raw GL rows and 960 budget rows (runs directly in DB Browser for SQLite or `sqlite3` CLI).
- **De-duplication & Cleaning (`02_clean_and_reconcile.sql`):** `ROW_NUMBER() OVER (PARTITION BY entry_id ORDER BY rowid)` dedupe; `CASE WHEN` / `LIKE` label standardisation with GL `account_code` fallback.
- **Full Reconciliation without `FULL OUTER JOIN`:** `UNION` of actual & budget keys + `LEFT JOIN` into indexed `fact_monthly` (SQLite-compatible pattern preserving both unbudgeted spend and zero-actual budget lines).
- **Window Analytics & Executive Views (`03` & `04`):** `RANK() OVER (PARTITION BY quarter ...)` for regional rankings; `SUM() OVER (ORDER BY ...)` for cumulative YTD variance, monthly department trends, and waterfall bridges; automated `PASS`/`FAIL` control-total auditing.

### 2. Power BI & DAX Layer (`powerbi/`)
- **Star-Schema Model:** `fact_monthly` linked to a dedicated `Dim_Date` table (marked as Date Table with chronological `MonthNum` sort) + disconnected `out_recon_pass_fail` audit table.
- **Explicit DAX Measures (`_Measures`):** Favourable-positive `SUMX` variance calculation, `CALCULATE`-based Revenue / Operating Profit / Unbudgeted Spend measures, `DIVIDE` margin metrics, `TOTALYTD` time-intelligence, and dynamic `RANKX(ALLSELECTED(...))` Top 10 unfavourable driver filtering.

### Sign Convention
All variances are **favourable-positive**:
- **Revenue & Profit:** `Actual - Budget`
- **Costs (COGS & Opex):** `Budget - Actual`
- Negative values are unfavourable everywhere.

---

## Repository Structure
```text
fpa-budget-vs-actuals-sql/
├── README.md
├── .gitignore
├── run_sqlite_cli.sql                          # One-shot SQLite CLI runner (executes 01-04 & exports CSVs)
├── data/
│   ├── gl_entries_raw.csv                      # Source CSV copy: 6,407 messy GL postings
│   └── budget.csv                              # Source CSV copy: 960 monthly budget lines
├── docs/
│   └── FPA_Executive_Project_Walkthrough.docx  # Non-technical executive walkthrough with embedded screenshots
├── sql/
│   ├── 01_create_and_seed_data.sql             # Self-contained DDL + INSERTs for all 7,367 rows
│   ├── 02_clean_and_reconcile.sql              # Dedupe, CASE WHEN cleaning, UNION-of-keys -> fact_monthly
│   ├── 03_analytics_views.sql                  # 5 core FP&A views (recon, region margin, dept var, top 10, YTD)
│   └── 04_executive_pnl_reports.sql            # Exec P&L (+margins), Waterfall, Dept, Region FY, Unbudgeted, PASS/FAIL
├── outputs/
│   ├── fpa.db                                  # Pre-built SQLite database (5 tables, 15 views)
│   └── out_*.csv                               # 13 exported CSV reports
└── powerbi/
    ├── FPA_Budget_vs_Actuals_Dashboard.pbix    # 3-page interactive Power BI Desktop dashboard
    └── screenshots/
        ├── 01_exec_pnl.png
        ├── 02_dept_drilldown.png
        └── 03_region_margin.png
```

---

## How to Run

### 1. SQLite (DB Browser for SQLite — GUI)
- **Instant browse:** Open `outputs/fpa.db` directly to inspect all 5 tables and 15 views.
- **Build from scratch:** Create a new database in DB Browser for SQLite and execute `sql/01_create_and_seed_data.sql` → `sql/02_clean_and_reconcile.sql` → `sql/03_analytics_views.sql` → `sql/04_executive_pnl_reports.sql` in order in the **Execute SQL** tab, then click **Write Changes**.

### 2. SQLite CLI (One Command)
From the repository root (requires SQLite 3.25+):
```bash
sqlite3 outputs/fpa.db ".read run_sqlite_cli.sql"
```
Rebuilds `outputs/fpa.db` from scratch, exports all 13 CSVs into `outputs/`, and prints the `PASS`/`FAIL` control-total checks.

### 3. Power BI Desktop
Open `powerbi/FPA_Budget_vs_Actuals_Dashboard.pbix` in **Power BI Desktop**. *(To refresh against newly exported CSVs, update the CSV file path in **Transform Data → Data source settings** to point to your local `outputs/` folder.)*
