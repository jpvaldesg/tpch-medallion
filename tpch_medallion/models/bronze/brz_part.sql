{# raw copy of tpch_sf1.part plus load audit columns. no renaming, casting or filtering. #}
select
    src.*,
    {{ audit_columns('tpch_sf1.part') }}
from {{ source('tpch_sf1', 'part') }} as src
