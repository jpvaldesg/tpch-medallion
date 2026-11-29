# Architecture decisions

Key design decisions of the project and the reasoning behind them.
Each entry states the decision, why it was taken and what would change in a production setting.

---

## 1. Tooling: dbt Core run locally, versioned in GitHub

- **Decision**: dbt Core (1.12, Python) executed locally from VS Code; project versioned in GitHub; CI/CD with GitHub Actions.
- **Why**: full control over the execution and the CI/CD pipeline, no dependency on a SaaS plan, and the same engine used by most enterprise setups orchestrated with Airflow.
- **Production**: the same project can run on dbt Cloud or dbt Projects on Snowflake without code changes; the choice depends on the client's orchestration and governance needs.

## 2. Authentication: key-pair instead of password

- **Decision**: dbt connects to Snowflake with an RSA key pair. The private key never leaves the developer's machine; only the public key is registered in Snowflake.
- **Why**: no password travels or is stored in config files, and Snowflake is phasing out single-factor password sign-ins.
- **Production**: humans authenticate with SSO; CI/CD and orchestration use a dedicated service user (`TYPE = SERVICE`) with key-pair, with the key stored as a secret.

## 3. Access control by role

- **Decision**: permissions are granted to roles, not to people. `transformer` builds all layers; `reporter` will only read Gold.
- **Why**: Gold is the contract with the consumer. Consumers never depend on Bronze or Silver, so those layers can change without breaking dashboards.
- **Implementation**: privileges are managed as code. dbt grants `select` on every Gold table to `reporter` each time it is built (`+grants` in `dbt_project.yml`); the setup script only grants usage on the schemas. `reporter` can see that Bronze and Silver exist but cannot read them. Note: Snowflake activates all of a user's roles as secondary roles by default, so a user holding both `transformer` and `reporter` keeps transformer privileges; to verify the reporter scope use `use secondary roles none`. Real consumers (BI users, the BI service account) are granted only `reporter`.
- **Production**: one role per consumer group, masking / row access policies for sensitive data.

## 4. One database per environment

- **Decision**: three databases with the same layer schemas inside:
  - `TPCH_DEV`: local development. Each developer builds in their own prefixed schemas (`JUANVALDES_BRONZE`, `_SILVER`, `_GOLD`) so several developers can work at the same time.
  - `TPCH_TST`: CI. Every pull request is built and tested in `BRONZE` / `SILVER` / `GOLD` before it can be merged. It would also host the staging environment of an integration branch.
  - `TPCH_PRD`: production. Only the deployment pipeline writes here, and it is the only database the `reporter` role can read.
- **Why**: clear separation between environments, privileges granted per database, cost and usage measurable per environment, and production can be cloned for testing in seconds (`create database tpch_tst clone tpch_prd`, zero-copy). The `generate_schema_name` macro keeps clean layer names in CI and production and only prefixes schemas in development.
- **Production**: developers would get a role that can write in `TPCH_DEV` and only read `TPCH_TST` / `TPCH_PRD`; the service user would be the only identity able to write in production.

## 5. Bronze: raw copy plus load audit columns

- **Decision**: every source table is copied as-is (no renaming, casting or filtering) and materialised as a table, plus three audit columns: `_loaded_at`, `_source_name`, `_dbt_invocation_id`.
- **Why**:
  - The source is owned by another team and shared read-only. A physical copy decouples the platform from it and allows Silver and Gold to be rebuilt without querying the source again.
  - A view would not decouple anything: it would still depend on the source at query time.
  - The audit columns answer "where did this row come from, when and in which run" without altering the source content.
- **Production**: the load timestamp would come from the ingestion tool at arrival time; incremental loads instead of full copies; optional row hash for change detection.

## 6. Source quality gate: strict (`error`), not tolerant (`warn`)

- **Decision**: source tests (primary key uniqueness and not null) run with severity `error`. If a source test fails, the dependent Bronze model is not refreshed and nothing downstream is updated.
- **Why**: a problem in the source must stop the load rather than propagate. Bronze keeps the last valid load, so consumers see slightly older but correct data. For the business, data one day late is better than wrong data.
- **Trade-off considered**: a tolerant approach (`warn` at source, strict gate in Silver) would keep a copy of the problematic data in Bronze for investigation. It was rejected in favour of not letting anything suspicious enter the platform.
- **Mitigation**: the source remains available for investigation; `store_failures` can persist failing rows in an audit schema without letting them into the pipeline.
- **Production — monitoring**: a strict gate only works if someone is notified when it stops the load.
  - The orchestrator (e.g. Airflow) runs `dbt build` and alerts the team (Slack / Teams / email) when a test fails and models are skipped.
  - Elementary (or dbt artifacts) keeps the history of test results, detects volume and freshness anomalies and publishes a report.
  - Source freshness checks detect when the upstream system stops delivering data.
  - An agreed SLA and escalation path with the team that owns the source.

## 7. Silver solves usability and semantics, not data quality

- **Decision**: Silver renames columns to business names, sets explicit types, decodes status codes, splits composite fields and calculates line-level metrics. It does not deduplicate or clean values.
- **Why**: the source profiling (`docs/profiling.md`) found no duplicates and no untrimmed text. The real problems are cryptic names, one-letter codes, composite fields and missing metrics. Quality problems are not invented; uniqueness tests are kept to document the grain and protect against future changes.

## 8. Code decoding through seeds

- **Decision**: status codes (order status, line status, return flag) are decoded with versioned seed files, not with `case` statements in each model.
- **Why**: one mapping shared by every model; a new unmapped code makes a `not_null` test fail instead of silently producing nulls.

## 9. Line-level metrics defined once in Silver

- **Decision**: revenue, discount, tax, cost, margin and delivery metrics are calculated in `slv_order_lines`, without rounding.
- **Why**: a single definition reused by every Gold model, so two reports never compute revenue differently. No rounding at line level avoids drift when aggregating.

## 10. Margin uses the current supplier cost

- **Decision**: cost of goods sold = current unit supply cost × quantity.
- **Why**: the source only keeps the current cost per part and supplier, not its history. The metric is documented as an approximation.
- **Production**: capture the cost at transaction time or keep the cost history (SCD type 2) to calculate the real historical margin.

## 11. Account balances are not used for metrics

- **Decision**: `account_balance` of customers and suppliers is kept as a descriptive attribute only.
- **Why**: its calculation is not documented by the source owner and it cannot be reconciled with transactions. Metrics are only built on fields whose meaning can be explained.

## 12. Gold use case: customer value (Customer 360) on top of a star schema

- **Decision**: a star schema at order line grain (`fct_order_lines` with customer, part, supplier and date dimensions) and, on top of it, a `customer_360` table with one row per customer.
- **Why**: the star is the flexible, reusable base; the 360 is the consolidated view for marketing / CRM and key account managers, ready to use without joins.
- **Consumer and decisions**: who to retain (high value and long time without purchasing), where to reduce discounts (high discount, low margin), which segments and regions to prioritise, and how to activate the one third of customers who never purchased.

## 12b. Consumers declared as exposures

- **Decision**: the marketing dashboard is declared as a dbt exposure that depends on `marketing__customer_360`.
- **Why**: the lineage does not end in a table but in a business decision with an owner. Any change upstream (e.g. in `fct_order_lines`) shows its impact on the dashboard before it is merged, and `dbt build --select +exposure:customer_retention_dashboard` builds exactly what the dashboard needs.

## 13. Churn as a business rule, not a predictive model

- **Decision**: customer status (never purchased / active / at risk / churned) based on days since the last order, with thresholds defined as dbt variables.
- **Why**: transparent, explainable and adjustable by the business without changing SQL. The reference date is the last order date in the data, not today.
- **Production**: a predictive churn score once the rule-based status is adopted and there is a feedback loop to evaluate it.

## 14. Test severity follows business impact

- **Decision**: each test's severity is chosen by its impact, not left at the default.
  - `error` when the data would break downstream logic or mislead consumers: primary keys, relationships, priority rank, discount and tax ranges, business rules between orders and lines.
  - `warn` when the change is a legitimate business evolution that must be reviewed but must not stop the load: a new market segment.
- **Why**: a strict gate on everything blocks the platform for normal business changes; a tolerant gate on everything lets errors through. The tax range is deliberately wider than current values (0–25%) to allow regulatory changes while catching input errors such as 0.8 instead of 0.08. The discount range only rejects impossible values (outside 0–100%), because extreme commercial discounts are legitimate.

## 15. Gold star schema design

- **Grain**: `fct_order_lines` has one row per sales order line. It is the most detailed grain available, so any aggregation (order, customer, month, product) can be derived from it without losing information.
- **No separate order fact**: order header attributes (customer, order date, status, priority) are carried down to each line. Orders are counted with `count(distinct order_id)`. One fact less to maintain and reconcile.
- **Surrogate keys**: dimensions use a hashed surrogate key (`dbt_utils.generate_surrogate_key`) of the natural key. The fact derives the same keys from its natural keys, so it does not need to join the dimensions to get them. Relationship tests guarantee that every key in the fact exists in its dimension.
- **Why surrogate keys without history (yet)**: today the key is 1:1 with the natural id. It is kept because it is the contract between the fact and its dimensions: if history (SCD type 2) or a second source is added, only the way the key is generated inside the dimension changes, and no consumer is affected. Adding it later would force every BI model, relationship and query built on the natural id to migrate. The natural id is also kept in each dimension so analysts can search by the identifier the business knows. Implementation details of SCD2 are pending review.
- **No "unknown" member**: referential integrity is enforced with `error` tests in Silver and Gold, so orphan keys cannot reach the fact. An unknown member would only hide a problem that the tests already stop.
- **Date keys in `YYYYMMDD` format**: readable, sortable and the same in every fact. `dim_date` plays four roles (order, ship, commit and receipt dates).
- **Star, not snowflake**: country and region are denormalised into the customer and supplier dimensions to reduce joins for BI users. Consistency is guaranteed because both are built from the same conformed `slv_geography`.
- **Additive measures only**: flags are stored as 0/1 and ratios (late delivery rate, margin %) are not stored. They must be calculated as `sum(numerator) / sum(denominator)`: averaging ratios across segments gives wrong results.
- **Account balances are excluded from Gold**: they stay in Silver as descriptive attributes, but are not exposed to consumers to prevent their use as metrics.

## 16. Full rebuilds instead of incremental models (for now)

- **Decision**: every model, including the order line fact, is rebuilt in full on each run.
- **Why**:
  - The source has no reliable change indicator (no `updated_at` or change log). Order lines change after they are created (open → closed, accepted → returned), so an incremental model based on order date would miss those updates and silently diverge from the source.
  - At the current volume a full rebuild takes minutes on an XS warehouse; incremental logic would add complexity and risk without a measurable gain.
- **Production**: incremental loading once volume or cost justify it and the source exposes changes:
  - Bronze loaded incrementally from a change column or CDC stream.
  - The fact as an incremental model with `merge` on `order_id` + `line_number`, reprocessing a lookback window long enough to capture late status changes (e.g. the last months of orders), plus a periodic full refresh to correct any drift.
  - Alternatively, `delete+insert` by closed period, so each run rewrites complete periods and is idempotent.

## 17. Customer 360 design (`marketing__customer_360`)

- **Grain and scope**: one row per customer, including customers who never purchased (tested with an equal row count against `dim_customer`). Built on the Gold star, not on Silver, so it uses exactly the same measures as any other consumer.
- **Reference date**: every time-based metric is calculated against the last order date in the data, not today.
- **Business parameters declared at the top of the model** (`{% set %}`): churn thresholds and value tier cuts are visible where they are applied. Project-level variables would only be justified if they were shared by several models or needed to be overridden at run time.
- **Churn status as a rule**: active up to 200 days since the last order (~p75 of days between consecutive orders), at risk up to 450 days (~p95), churned beyond that. Thresholds come from observed behaviour, not from an arbitrary number.
- **Personalised churn signal (`recency_ratio`)**: days since the last order divided by the customer's own average days between orders. It complements `customer_status`, whose thresholds are the same for every customer: the same number of days without purchasing means very different things for a customer who buys monthly and one who buys twice a year. A ratio of 3 reads as "three usual intervals without buying". It is kept as a continuous indicator, not turned into another status, so the business can rank and prioritise within each status.
- **Historical CLV, not projected**: `historical_clv` is the margin generated to date, excluding returned lines (the margin of a returned line is never realised). Revenue metrics keep returned lines (sales as invoiced) next to `returned_net_revenue`, so the revenue the customer kept can be derived. An average monthly margin was considered and dropped: customers buy roughly every three months and tenure is almost identical across customers, so it added no information beyond the CLV. A projection with the same horizon for every customer was rejected: expected remaining lifetime differs by customer (long-standing customers are often more likely to stay). The projection is in the backlog.
- **Favorites by units, not revenue**: the goal is to capture the customer's preference, not what is most profitable for the business. Calculated at category level (product class, material, brand) for the whole history and the last 6 months. Part-level favorites were discarded: customers almost never buy the same part twice, so it would be noise.
- **Value tier on a 12-month window**: top 20% / next 30% / remaining 50% by gross margin among customers who purchased in the last 12 months. The window is deliberately longer than the at-risk threshold (200 days); with a 6-month window a high-value customer could never be at risk and the retention matrix would be empty.
- **Column order**: profile (including tenure), segmentation, recency and frequency, last 12 months, last 6 months, then whole-history blocks (value, preferences, service experience). Within each block metrics follow their arithmetic order (orders, revenue, margin, ratios), and both windows expose the same metrics.
- **Ratios per customer**: margin %, discount rate, late delivery rate and return rate are calculated from their components for each customer. The return rate only counts resolved lines (returned or accepted).

## 18. Consistent text formatting and rounding

- **Text formatting is standardised in Silver**, so every Gold model and consumer sees the same values:
  - Proper names (countries, regions, part names) in title case: `Middle East`, `United States`.
  - Categories and statuses in sentence case: `Automobile`, `Not specified`, `At risk`, `No recent purchases`. Implemented with the reusable `sentence_case` macro.
  - Identifiers are left untouched (`Brand#13`, `Customer#000000001`).
  - Abbreviated packaging sizes are decoded with a seed (`SM` → `Small`) that also provides their order (`container_size_rank`), so sizes can be sorted in BI.
- **Rounding only at the presentation layer**: Silver and the fact keep full precision, because rounding before aggregating accumulates errors. The customer 360, a final per-customer table, rounds amounts to 2 decimals, ratios to 4 and days to 1. Number formatting (thousand separators, percentages) is left to the BI tool.

## 19. CI/CD with GitHub Actions

- **Decision**: two workflows.
  - **CI** (`.github/workflows/ci.yml`): on every pull request to `main`, a clean runner installs the pinned dbt version and runs `dbt build --target ci`, which builds and tests every layer in the test database (`TPCH_TST`). A failing model or test marks the pull request as failed.
  - **CD** (`.github/workflows/deploy.yml`): on every merge to `main` (or manually), it runs `dbt build --target prod`, which builds and tests `BRONZE` / `SILVER` / `GOLD` in the production database (`TPCH_PRD`), generates the documentation and stores the production manifest as an artifact.
- **Identity**: the pipeline connects with a dedicated service user (`svc_dbt`, `TYPE = SERVICE`, key-pair only, `transformer` role), separate from any developer. Its private key and passphrase are stored as GitHub Secrets and written to a temporary file only during the run. The CI profile (`tpch_medallion/ci/profiles.yml`) contains no secrets, only environment variable references.
- **Why**: errors are caught before production; every change to production has a pull request, an author and a test result; deployments are reproducible and do not depend on anyone's machine.
- **Simplifications and production improvements**:
  - Full build in CI instead of slim CI. At this size a full build takes minutes; with a larger project, `dbt build --select state:modified+ --defer --state <prod manifest>` would build and test only the changed models and their dependants, using the manifest stored by the deploy workflow.
  - One CI run at a time on the shared test database (`concurrency`), instead of one isolated schema or clone per pull request plus cleanup.
  - Production credentials in a GitHub environment with protection rules (e.g. manual approval before deploying) and branch protection requiring CI to pass before merging.
  - Linting (SQLFluff) and documentation checks as additional CI steps.
  - **With several developers: an integration branch and environment.** Feature branches merge into `develop`, which deploys to a staging environment (`TPCH_TST`, refreshed as a zero-copy clone of production so validation runs on production-like data). Once the combined changes are validated (including business validation when needed), `develop` is merged into `main` and deployed to production. Trade-off: safer integration and controlled releases, at the cost of slower delivery and the risk of long-lived branches diverging; keeping feature branches short and merging `main` back into `develop` mitigates it. With a single developer, as in this project, it would add process without adding safety.

## Backlog — improvements considered, not yet implemented

- **Append-only Bronze to keep the full history of the source.** Each load appends a complete copy of the source (incremental, `append` strategy, protected with `full_refresh: false`) and Silver keeps only the latest load. Nothing is lost when statuses change (e.g. accepted → returned), any past state can be reconstructed by comparing loads, and records deleted in the source disappear from Silver because they are not in the latest load. Alternative with less storage: dbt snapshots storing only changed rows with validity dates. Today Bronze is rebuilt in full, so status history is overwritten: the current use case does not need it, but history that is not captured cannot be recovered later.
- **Time windows for BI (MTD, YTD, rolling 3 / 12 months).** Belong to the semantic layer (Power BI time intelligence or dbt Semantic Layer cumulative metrics). If needed in the model: offset columns in `dim_date` relative to a reference date, or a separate period bridge table in Gold (different grain, never inside `dim_date`).
- **Projected CLV.** Estimate the monthly churn rate of each customer group (e.g. market segment × value tier) from the customers that historically moved to Churned. Expected remaining lifetime in months = 1 / monthly churn rate. Projected CLV = average monthly margin × expected remaining lifetime. Simple to explain and derived from the data instead of a fixed horizon; it assumes a constant churn rate within each group.
- **SCD type 2 for customer attributes** (e.g. market segment changes), with the surrogate key generated from the customer id and the version start date. Implementation to be reviewed.
