/*
    one-off snowflake setup for the project. run as accountadmin.
    replace the placeholders:
      <USER_NAME>       name of the snowflake user object (select current_user();)
      <RSA_PUBLIC_KEY>  content of rsa_key.pub without the begin / end lines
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

-- 3. project database. schemas (bronze, silver, gold) are created by dbt
create database if not exists tpch_medallion;

-- 4. roles: transformer builds every layer, reporter only consumes gold
create role if not exists transformer;
create role if not exists reporter;
grant role transformer to role sysadmin;
grant role reporter to role sysadmin;

-- 5. privileges
grant usage on warehouse transforming_wh to role transformer;
grant usage on warehouse transforming_wh to role reporter;
grant all on database tpch_medallion to role transformer;
grant imported privileges on database snowflake_sample_data to role transformer;

-- reporter can see the schemas, but can only read the gold tables:
-- select on gold tables is granted by dbt (+grants in dbt_project.yml) every time they are built
grant usage on database tpch_medallion to role reporter;
grant usage on all schemas in database tpch_medallion to role reporter;
grant usage on future schemas in database tpch_medallion to role reporter;

-- 6. developer user: key-pair authentication for dbt
grant role transformer to user "<USER_NAME>";
grant role reporter to user "<USER_NAME>";
alter user "<USER_NAME>" set
    default_role = transformer
    default_warehouse = transforming_wh
    rsa_public_key = '<RSA_PUBLIC_KEY>';

-- 7. checks
desc user "<USER_NAME>";
use role transformer;
use warehouse transforming_wh;
select count(*) as n_rows
from snowflake_sample_data.tpch_sf1.lineitem;

-- 8. service user for ci/cd (github actions): no password, key-pair only, transformer role
--    use a key pair different from any developer key. <SERVICE_RSA_PUBLIC_KEY> = content of its .pub file
create user if not exists svc_dbt
    type = service
    default_role = transformer
    default_warehouse = transforming_wh
    rsa_public_key = '<SERVICE_RSA_PUBLIC_KEY>'
    comment = 'dbt service user for github actions ci/cd';
grant role transformer to user svc_dbt;
