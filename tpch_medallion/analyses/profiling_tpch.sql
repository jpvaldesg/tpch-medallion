/*
    profiling inicial de snowflake_sample_data.tpch_sf1
    objetivo: verificar volumenes, unicidad de claves, rangos de fechas,
    valores de codigos y formatos antes de disenar silver y gold.
    se ejecuta manualmente en una worksheet (rol transformer).
    resultados y conclusiones: docs/profiling.md
*/

-- 1. volumen por tabla
select 'region' as table_name, count(*) as n_rows from snowflake_sample_data.tpch_sf1.region
union all
select 'nation' as table_name, count(*) as n_rows from snowflake_sample_data.tpch_sf1.nation
union all
select 'customer' as table_name, count(*) as n_rows from snowflake_sample_data.tpch_sf1.customer
union all
select 'supplier' as table_name, count(*) as n_rows from snowflake_sample_data.tpch_sf1.supplier
union all
select 'part' as table_name, count(*) as n_rows from snowflake_sample_data.tpch_sf1.part
union all
select 'partsupp' as table_name, count(*) as n_rows from snowflake_sample_data.tpch_sf1.partsupp
union all
select 'orders' as table_name, count(*) as n_rows from snowflake_sample_data.tpch_sf1.orders
union all
select 'lineitem' as table_name, count(*) as n_rows from snowflake_sample_data.tpch_sf1.lineitem;

-- 2. unicidad de claves primarias (todas deberian dar 0)
with

dup_orders as (
    select count(*) - count(distinct o_orderkey) as n_dup
    from snowflake_sample_data.tpch_sf1.orders
),

dup_customers as (
    select count(*) - count(distinct c_custkey) as n_dup
    from snowflake_sample_data.tpch_sf1.customer
),

lineitem_keys as (
    select
        l_orderkey,
        l_linenumber
    from snowflake_sample_data.tpch_sf1.lineitem
    group by l_orderkey, l_linenumber
    having count(*) > 1
),

dup_lineitems as (
    select count(*) as n_dup
    from lineitem_keys
),

partsupp_keys as (
    select
        ps_partkey,
        ps_suppkey
    from snowflake_sample_data.tpch_sf1.partsupp
    group by ps_partkey, ps_suppkey
    having count(*) > 1
),

dup_partsupp as (
    select count(*) as n_dup
    from partsupp_keys
)

select
    dor.n_dup as dup_orders,
    dcu.n_dup as dup_customers,
    dli.n_dup as dup_lineitems,
    dps.n_dup as dup_partsupp
from dup_orders as dor
cross join dup_customers as dcu
cross join dup_lineitems as dli
cross join dup_partsupp as dps;

-- 3. rango de fechas
select
    min(o_orderdate) as min_order_date,
    max(o_orderdate) as max_order_date
from snowflake_sample_data.tpch_sf1.orders;

select
    min(l_shipdate) as min_ship_date,
    max(l_shipdate) as max_ship_date,
    min(l_commitdate) as min_commit_date,
    max(l_commitdate) as max_commit_date,
    min(l_receiptdate) as min_receipt_date,
    max(l_receiptdate) as max_receipt_date
from snowflake_sample_data.tpch_sf1.lineitem;

-- 4. valores de los codigos (candidatos a seeds de decodificacion)
select
    o_orderstatus,
    count(*) as n_rows
from snowflake_sample_data.tpch_sf1.orders
group by o_orderstatus
order by o_orderstatus;

select
    o_orderpriority,
    count(*) as n_rows
from snowflake_sample_data.tpch_sf1.orders
group by o_orderpriority
order by o_orderpriority;

select
    l_returnflag,
    l_linestatus,
    count(*) as n_rows
from snowflake_sample_data.tpch_sf1.lineitem
group by l_returnflag, l_linestatus
order by l_returnflag, l_linestatus;

select
    l_shipmode,
    count(*) as n_rows
from snowflake_sample_data.tpch_sf1.lineitem
group by l_shipmode
order by l_shipmode;

select
    l_shipinstruct,
    count(*) as n_rows
from snowflake_sample_data.tpch_sf1.lineitem
group by l_shipinstruct
order by l_shipinstruct;

select
    c_mktsegment,
    count(*) as n_rows
from snowflake_sample_data.tpch_sf1.customer
group by c_mktsegment
order by c_mktsegment;

-- 5. campos compuestos (candidatos a descomponer en silver)
select
    p_type,
    array_size(split(p_type, ' ')) as n_words,
    count(*) as n_rows
from snowflake_sample_data.tpch_sf1.part
group by p_type, n_words
order by n_rows desc
limit 10;

select
    array_size(split(p_type, ' ')) as n_words_type,
    count(*) as n_rows
from snowflake_sample_data.tpch_sf1.part
group by n_words_type
order by n_words_type;

select
    p_container,
    count(*) as n_rows
from snowflake_sample_data.tpch_sf1.part
group by p_container
order by n_rows desc
limit 10;

select
    array_size(split(p_container, ' ')) as n_words_container,
    count(*) as n_rows
from snowflake_sample_data.tpch_sf1.part
group by n_words_container
order by n_words_container;

-- 6. espacios sobrantes y nulos en textos
select
    count_if(c_name != trim(c_name)) as untrimmed_names,
    count_if(c_mktsegment != trim(c_mktsegment)) as untrimmed_segments,
    count_if(c_phone is null) as null_phones
from snowflake_sample_data.tpch_sf1.customer;

select
    count_if(l_shipmode != trim(l_shipmode)) as untrimmed_shipmode,
    count_if(l_comment is null) as null_comments
from snowflake_sample_data.tpch_sf1.lineitem;

-- 7. clientes sin pedidos
select count(*) as customers_without_orders
from snowflake_sample_data.tpch_sf1.customer as cst
where not exists (
    select 1
    from snowflake_sample_data.tpch_sf1.orders as ord
    where ord.o_custkey = cst.c_custkey
);
