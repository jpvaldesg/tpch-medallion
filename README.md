# Customer Value Analytics — Medallion architecture on Snowflake with dbt

End-to-end data product for a wholesale business that sells industrial parts from suppliers to customers worldwide.
It lands the order management system in Snowflake, cleans and conforms it, and delivers a dimensional model and a
**Customer 360** that marketing and key account managers use to decide **which customers to retain, which to
activate and where discounts erode margin**.

Built with **dbt Core** on **Snowflake**, following a **Medallion architecture** (Bronze → Silver → Gold),
with CI/CD on **GitHub Actions** and separate development, test and production environments.

---

## Contents

1. [Business use case](#1-business-use-case)
2. [Architecture](#2-architecture)
3. [Layers](#3-layers)
4. [Gold data model](#4-gold-data-model)
5. [Data quality and testing](#5-data-quality-and-testing)
6. [Environments and CI/CD](#6-environments-and-cicd)
7. [Project structure](#7-project-structure)
8. [Getting started](#8-getting-started)
9. [Development workflow](#9-development-workflow)
10. [Conventions](#10-conventions)
11. [Example queries](#11-example-queries)
12. [Further documentation](#12-further-documentation)

---

## 1. Business use case

| | |
|---|---|
| **Consumer** | Marketing, CRM and key account managers |
| **Main deliverable** | `marketing__customer_360`: one row per customer, ready to use without joins |
| **Reusable base** | A star schema at order line grain that any other area (finance, operations) can build on |

**Questions it answers**

- Which high value customers are at risk of churning, and should be contacted first?
- Which active customers are overdue compared with their own purchase rhythm?
- Which customers generate margin and which ones only generate revenue through discounts?
- What do customers prefer (product class, material, brand), historically and recently?
- How do late deliveries and returns affect each customer?
- Which customers never purchased and should be activated?

**Key decisions it supports**: retention campaigns (high value × at risk), discount policy review (high discount ×
low margin), activation of the customer base that never purchased.

---

## 2. Architecture

```mermaid
flowchart LR
    SRC[("Order management system<br/>SNOWFLAKE_SAMPLE_DATA.TPCH_SF1<br/>read-only share")]

    subgraph BRONZE["🥉 Bronze — raw copy"]
        BRZ["8 brz_* models<br/>as-is + audit columns"]
    end

    subgraph SILVER["🥈 Silver — cleansed & conformed"]
        SLV["7 slv_* models<br/>business names, types,<br/>decoded codes, line metrics"]
        SEED["4 seeds<br/>code mappings"]
    end

    subgraph GOLD["🥇 Gold — consumption"]
        CORE["core: star schema<br/>4 dimensions + fct_order_lines"]
        MKT["marketing:<br/>marketing__customer_360"]
    end

    DASH["📊 Customer Retention Dashboard<br/>(dbt exposure)"]

    SRC --> BRZ --> SLV --> CORE --> MKT --> DASH
    SEED --> SLV
```

**Why each layer exists**

| Layer | Answers the question | Knows about |
|---|---|---|
| **Bronze** | *What exactly did the source send, and when?* | Nothing: it preserves |
| **Silver** | *Is the data correct and understandable?* | The business, not the consumer |
| **Gold** | *How does this consumer need it?* | The consumer and the use case |

---

## 3. Layers

| | Bronze | Silver | Gold |
|---|---|---|---|
| **Purpose** | Land the source as-is | Make data reliable and reusable | Serve a specific analytical use case |
| **Transformations** | None. `select *` + `_loaded_at`, `_source_name`, `_dbt_invocation_id` | Rename to business names, explicit types, decode codes with seeds, split composite fields, standardise text, line-level metrics (revenue, cost, margin, delivery) | Star schema with surrogate keys, role-playing dates, Customer 360 aggregations and segmentations |
| **Materialisation** | Table | Table | Table |
| **Tests** | Primary keys at source (strict: a failure stops the load) | Uniqueness, relationships, accepted values and ranges, business rules, custom generic test | Grain, referential integrity fact → dimensions, row count of the 360 vs customers |
| **Readable by `reporter`** | No | No | Yes (production only) |

The rationale behind each decision is documented in [`docs/decisions.md`](docs/decisions.md).

---

## 4. Gold data model

### Core star schema (`models/gold/core/`)

```mermaid
erDiagram
    fct_order_lines }o--|| dim_customer : customer_key
    fct_order_lines }o--|| dim_part : part_key
    fct_order_lines }o--|| dim_supplier : supplier_key
    fct_order_lines }o--|| dim_date : "order / ship / commit / receipt date keys"
```

| Model | Grain | Content |
|---|---|---|
| `fct_order_lines` | One row per order line | Order and line attributes, revenue, discount, tax, cost, margin, delivery days, late and returned flags (0/1) |
| `dim_customer` | One row per customer | Segment, country, region. Includes customers who never purchased |
| `dim_part` | One row per part | Brand, manufacturer, product class / finish / material, size, packaging |
| `dim_supplier` | One row per supplier | Country, region |
| `dim_date` | One row per day | Calendar attributes. Plays four roles: order, ship, commit and receipt date |

### Customer 360 (`models/gold/marketing/`)

`marketing__customer_360` — one row per customer, built on the star schema:

| Block | Columns |
|---|---|
| Profile | Identity, segment, country, region, first order date, tenure |
| Segmentation | `customer_status` (Active / At risk / Churned / Never purchased), `value_tier_last_12m` (High / Medium / Low / No recent purchases) |
| Recency and frequency | Last order date, days since last order, average days between orders, `recency_ratio` |
| Last 12 / 6 months | Orders, net revenue, gross margin, favorite product class / material / brand |
| Whole history | Orders, revenue, returned revenue, `historical_clv`, margin %, average order value, discount rate, favorites, late delivery rate, return rate |

All time-based metrics are calculated against the last order date in the data (reference date), not today.

---

## 5. Data quality and testing

| Type | Examples |
|---|---|
| Source tests | Primary key uniqueness and not null on every source table (severity `error`) |
| Generic tests | `unique`, `not_null`, `relationships`, `accepted_values`, `dbt_utils.accepted_range`, `dbt_utils.unique_combination_of_columns`, `dbt_utils.equal_rowcount` |
| Custom generic test | `date_not_before` (`tests/generic/`): a process date cannot be earlier than the previous step (receipt ≥ ship, ship ≥ order, commit ≥ order) |
| Business rule tests | Order status consistent with its lines; returns only on shipped lines; order total equals the sum of its lines (`tests/`) |

Test severity follows business impact: legitimate business changes (e.g. a new market segment) raise a warning,
anything that would break downstream logic stops the build.

---

## 6. Environments and CI/CD

| Database | Purpose | Schemas | Written by |
|---|---|---|---|
| `TPCH_DEV` | Local development | `<DEVELOPER>_BRONZE` / `_SILVER` / `_GOLD` | Each developer |
| `TPCH_TST` | Pull request validation | `BRONZE` / `SILVER` / `GOLD` | CI pipeline |
| `TPCH_PRD` | Production | `BRONZE` / `SILVER` / `GOLD` | Deploy pipeline |

```mermaid
flowchart LR
    DEV["feature branch<br/>dbt build in TPCH_DEV"] --> PR["Pull request"]
    PR --> CI["CI: dbt build --target ci<br/>TPCH_TST"]
    CI -->|"✔ tests pass"| MERGE["Merge to main"]
    MERGE --> CD["Deploy: dbt build --target prod<br/>TPCH_PRD + docs"]
```

- **CI** (`.github/workflows/ci.yml`): on every pull request to `main`, builds and tests every layer in `TPCH_TST`.
- **CD** (`.github/workflows/deploy.yml`): on every merge to `main` (or manually), builds and tests production,
  generates the documentation and stores the production manifest and static docs as artifacts.
- The pipelines connect with a dedicated service user (`svc_dbt`, key-pair only). Credentials are stored as GitHub
  Secrets; `tpch_medallion/ci/profiles.yml` contains no secrets.

---

## 7. Project structure

```
.
├── .github/workflows/          # ci.yml (pull requests) and deploy.yml (production)
├── docs/
│   ├── decisions.md            # architecture decisions, trade-offs and backlog
│   └── profiling.md            # source profiling findings
├── setup/
│   └── snowflake_setup.sql     # one-off Snowflake setup: warehouse, databases, roles, users
├── requirements.txt            # pinned dbt version
└── tpch_medallion/             # dbt project (run dbt commands from here)
    ├── dbt_project.yml         # layer configuration: schemas, materialisation, tags, grants
    ├── packages.yml            # dbt_utils
    ├── ci/profiles.yml         # connection profile for GitHub Actions (no secrets)
    ├── analyses/               # source profiling queries
    ├── macros/                 # generate_schema_name, audit_columns, sentence_case
    ├── seeds/                  # code mappings (order status, line status, return flag, container size)
    ├── tests/                  # business rule tests + generic/ (custom generic test)
    └── models/
        ├── bronze/             # _sources.yml + brz_* (one .yml per model)
        ├── silver/             # slv_*
        ├── gold/
        │   ├── core/           # dim_* and fct_* (conformed star schema)
        │   └── marketing/      # marketing__customer_360
        └── exposures/          # downstream consumers (dashboards)
```

---

## 8. Getting started

### Prerequisites

- A Snowflake account with access to `SNOWFLAKE_SAMPLE_DATA`
- Python 3.11 or 3.12, Git, OpenSSL (included in Git for Windows)

### 1. Create a key pair for your user

```bash
mkdir -p ~/.snowflake && cd ~/.snowflake
openssl genrsa 2048 | openssl pkcs8 -topk8 -v2 aes-256-cbc -inform PEM -out rsa_key.p8
openssl rsa -in rsa_key.p8 -pubout -out rsa_key.pub
grep -v "PUBLIC KEY" rsa_key.pub | tr -d '\n'   # public key, to register in Snowflake
```

Run the commands one at a time: each `openssl` command asks for the passphrase.

### 2. Set up Snowflake

Run [`setup/snowflake_setup.sql`](setup/snowflake_setup.sql) as `ACCOUNTADMIN`, replacing the placeholders
(user name and public keys). It creates the warehouse, the three environment databases, the `transformer` and
`reporter` roles, and the CI/CD service user.

### 3. Install dbt

```bash
git clone <repository-url> && cd tpch-medallion
python -m venv .venv
source .venv/Scripts/activate      # Windows (Git Bash) — on macOS / Linux: source .venv/bin/activate
pip install -r requirements.txt
```

### 4. Configure your connection

Create `~/.dbt/profiles.yml` (outside the repository):

```yaml
tpch_medallion:
  target: dev
  outputs:
    dev:
      type: snowflake
      account: <ORGNAME-ACCOUNTNAME>
      user: <LOGIN_NAME>
      role: transformer
      warehouse: transforming_wh
      database: tpch_dev
      schema: <your_name>               # your schemas: <YOUR_NAME>_BRONZE / _SILVER / _GOLD
      threads: 4
      private_key_path: /absolute/path/to/.snowflake/rsa_key.p8
      private_key_passphrase: "{{ env_var('SNOWFLAKE_PRIVATE_KEY_PASSPHRASE') }}"
```

```bash
export SNOWFLAKE_PRIVATE_KEY_PASSPHRASE='<your passphrase>'
```

### 5. Build

```bash
cd tpch_medallion
dbt deps        # install dbt_utils
dbt debug       # check the connection
dbt build       # build and test every layer in TPCH_DEV
```

### 6. Explore the documentation and lineage

```bash
dbt docs generate
dbt docs serve
```

---

## 9. Development workflow

```bash
git checkout main && git pull
git checkout -b feature/<description>
# change models, then build what changed and everything downstream
dbt build --select <model>+
git add <files> && git commit -m "feat: <description>"
git push -u origin feature/<description>
# open a pull request → CI must pass → merge → automatic deployment to production
```

Useful selectors: `tag:bronze` / `tag:silver` / `tag:gold` (a layer), `+<model>` (a model and everything upstream),
`<model>+` (a model and everything downstream), `+exposure:customer_retention_dashboard` (everything the dashboard needs).

---

## 10. Conventions

- **Naming**: `brz_` (Bronze), `slv_` (Silver), `dim_` / `fct_` (Gold core), `<domain>__<entity>` (Gold domain models),
  `seed_` (seeds), `assert_` (business rule tests).
- **One `.yml` per model**, with the same name as the model. Sources in `_sources.yml`, exposures in `models/exposures/`.
- **Documentation in English**, in business language: every model and column is described.
- **SQL style**: lower case keywords, CTEs instead of subqueries (import CTEs → logic → `final`), explicit aliases of at
  least three characters, fully qualified joins, explicit `group by` columns.
- **Text values**: proper names in title case (`Middle East`), categories and statuses in sentence case (`At risk`).
- **Numbers**: full precision in Silver and the fact; rounding only in the Customer 360. Ratios stored as fractions
  (`0.1234` = 12.34%).
- **Business parameters** (churn thresholds, value tier cuts) declared at the top of the model where they are applied.

---

## 11. Example queries

**Retention priorities: customer status × value tier**

```sql
select
    customer_status,
    value_tier_last_12m,
    count(*) as n_customers,
    round(sum(historical_clv), 0) as total_historical_clv
from tpch_prd.gold.marketing__customer_360
group by customer_status, value_tier_last_12m
order by customer_status, value_tier_last_12m;
```

**Active customers overdue compared with their own rhythm**

```sql
select
    customer_id,
    customer_name,
    value_tier_last_12m,
    days_since_last_order,
    avg_days_between_orders,
    recency_ratio
from tpch_prd.gold.marketing__customer_360
where customer_status = 'Active'
    and recency_ratio > 2
order by historical_clv desc
limit 20;
```

**Revenue, margin and delivery performance by region and segment (star schema)**

```sql
select
    cst.region_name,
    cst.market_segment,
    count(distinct fct.order_id) as n_orders,
    sum(fct.net_revenue) as net_revenue,
    sum(fct.gross_margin) / nullif(sum(fct.net_revenue), 0) as margin_pct,
    sum(fct.is_late_delivery) / count(*) as late_delivery_rate
from tpch_prd.gold.fct_order_lines as fct
inner join tpch_prd.gold.dim_customer as cst
    on fct.customer_key = cst.customer_key
group by cst.region_name, cst.market_segment
order by net_revenue desc;
```

---

## 12. Further documentation

- [`docs/decisions.md`](docs/decisions.md): architecture decisions, trade-offs, production improvements and backlog.
- [`docs/profiling.md`](docs/profiling.md): source profiling and the design implications of each finding.
- **dbt docs**: model and column descriptions, tests and lineage (`dbt docs serve`, or the `dbt-prod-artifacts`
  artifact of the latest deploy run, which contains a static HTML version).
