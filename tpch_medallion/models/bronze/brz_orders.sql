{# raw copy of tpch_sf1.orders plus load audit columns. no renaming, casting or filtering. #}
select
    src.*,
    {{ audit_columns('tpch_sf1.orders') }}
from {{ source('tpch_sf1', 'orders') }} as src
