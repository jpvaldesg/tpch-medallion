select current_user();

/* ===== setup inicial: ejecutar como accountadmin una sola vez ===== */
use role accountadmin;

-- 1. datos de ejemplo: si no aparece, descomentar la línea siguiente
show databases like 'snowflake_sample_data';
-- create database snowflake_sample_data from share sfc_samples.sample_data;

-- 2. warehouse
create warehouse if not exists transforming_wh
    warehouse_size = 'xsmall'
    auto_suspend = 60
    auto_resume = true
    initially_suspended = true;

-- 3. base de datos del proyecto
create database if not exists tpch_medallion;

-- 4. roles
create role if not exists transformer;
create role if not exists reporter;
grant role transformer to role sysadmin;
grant role reporter to role sysadmin;

-- 5. permisos
grant usage on warehouse transforming_wh to role transformer;
grant usage on warehouse transforming_wh to role reporter;
grant all on database tpch_medallion to role transformer;
grant imported privileges on database snowflake_sample_data to role transformer;
grant usage on database tpch_medallion to role reporter;

-- 6. tu usuario
grant role transformer to user "juan.valdes";
grant role reporter to user "juan.valdes";
alter user "juan.valdes" set
    default_role = transformer
    default_warehouse = transforming_wh
    rsa_public_key = '<RSA_PUBLIC_KEY>';

-- 7. comprobaciones
desc user "juan.valdes";
use role transformer;
use warehouse transforming_wh;
select count(*) as n_rows
from snowflake_sample_data.tpch_sf1.lineitem;

