{# raw copy of tpch_sf1.supplier plus load audit columns. no renaming, casting or filtering. #}
select
    src.*,
    {{ audit_columns('tpch_sf1.supplier') }}
from {{ source('tpch_sf1', 'supplier') }} as src
