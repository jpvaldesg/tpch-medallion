/*
    one-off snowflake setup for the project. run as accountadmin.
    replace the placeholders:
      <USER_NAME>               name of the developer's snowflake user object (select current_user();)
      <RSA_PUBLIC_KEY>          developer public key: content of rsa_key.pub without the begin / end lines
      <SERVICE_RSA_PUBLIC_KEY>  ci/cd public key: content of svc_dbt_rsa_key.pub without the begin / end lines
*/
use role accountadmin;

-- 1. source data: the sample data share. if it does not exist, uncomment the next line
show databases like 'snowflake_sample_data';
-- create database snowflake_sample_data from share sfc_samples.sample_data;

-- 2. compute: extra small warehouse that suspends after 60 seconds idle
create warehouse if not exists transforming_wh
    warehouse_size = 'xsmall'
    auto_suspend = 60
    auto_resume = true
    initially_suspended = true;

-- 3. one database per environment. schemas (bronze, silver, gold) are created by dbt
--    tpch_dev: local development (one set of schemas per developer)
--    tpch_tst: ci, every pull request is built and tested here
--    tpch_prd: production, written only by the deployment pipeline
create database if not exists tpch_dev;
create database if not exists tpch_tst;
create database if not exists tpch_prd;

-- 4. roles: transformer builds every layer, reporter only consumes gold in production
create role if not exists transformer;
create role if not exists reporter;
grant role transformer to role sysadmin;
grant role reporter to role sysadmin;

-- 5. privileges
grant usage on warehouse transforming_wh to role transformer;
grant usage on warehouse transforming_wh to role reporter;
grant imported privileges on database snowflake_sample_data to role transformer;
grant all on database tpch_dev to role transformer;
grant all on database tpch_tst to role transformer;
grant all on database tpch_prd to role transformer;

-- reporter can see the production schemas, but can only read the gold tables:
-- select on gold tables is granted by dbt (+grants in dbt_project.yml) every time they are built
grant usage on database tpch_prd to role reporter;
grant usage on all schemas in database tpch_prd to role reporter;
grant usage on future schemas in database tpch_prd to role reporter;

-- 6. developer user: key-pair authentication for dbt
grant role transformer to user "<USER_NAME>";
grant role reporter to user "<USER_NAME>";
alter user "<USER_NAME>" set
    default_role = transformer
    default_warehouse = transforming_wh
    rsa_public_key = '<RSA_PUBLIC_KEY>';

-- 7. service user for ci/cd (github actions): no password, key-pair only, transformer role.
--    use a key pair different from any developer key
create user if not exists svc_dbt
    type = service
    default_role = transformer
    default_warehouse = transforming_wh
    rsa_public_key = '<SERVICE_RSA_PUBLIC_KEY>'
    comment = 'dbt service user for github actions ci/cd';
grant role transformer to user svc_dbt;

-- 8. checks
desc user "<USER_NAME>";
use role transformer;
use warehouse transforming_wh;
select count(*) as n_rows
from snowflake_sample_data.tpch_sf1.lineitem;
