{# raw copy of tpch_sf1.region plus load audit columns. no renaming, casting or filtering. #}
select
    src.*,
    {{ audit_columns('tpch_sf1.region') }}
from {{ source('tpch_sf1', 'region') }} as src
