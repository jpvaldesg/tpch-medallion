{# raw copy of tpch_sf1.customer plus load audit columns. no renaming, casting or filtering. #}
select
    src.*,
    {{ audit_columns('tpch_sf1.customer') }}
from {{ source('tpch_sf1', 'customer') }} as src
