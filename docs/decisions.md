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
- **Production**: one role per consumer group, masking / row access policies for sensitive data.

## 4. Environment isolation through schema naming

- **Decision**: the `generate_schema_name` macro creates `BRONZE` / `SILVER` / `GOLD` in production and `<developer>_BRONZE` / `_SILVER` / `_GOLD` in development and CI.
- **Why**: several developers and CI runs can work at the same time without overwriting each other or touching production.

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

## 13. Churn as a business rule, not a predictive model

- **Decision**: customer status (never purchased / active / at risk / churned) based on days since the last order, with thresholds defined as dbt variables.
- **Why**: transparent, explainable and adjustable by the business without changing SQL. The reference date is the last order date in the data, not today.
- **Production**: a predictive churn score once the rule-based status is adopted and there is a feedback loop to evaluate it.

## 14. Test severity follows business impact

- **Decision**: each test's severity is chosen by its impact, not left at the default.
  - `error` when the data would break downstream logic or mislead consumers: primary keys, relationships, priority rank, discount and tax ranges, business rules between orders and lines.
  - `warn` when the change is a legitimate business evolution that must be reviewed but must not stop the load: a new market segment.
- **Why**: a strict gate on everything blocks the platform for normal business changes; a tolerant gate on everything lets errors through. The tax range is deliberately wider than current values (0–25%) to allow regulatory changes while catching input errors such as 0.8 instead of 0.08. The discount range only rejects impossible values (outside 0–100%), because extreme commercial discounts are legitimate.

