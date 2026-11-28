{# raw copy of tpch_sf1.nation plus load audit columns. no renaming, casting or filtering. #}
select
    src.*,
    {{ audit_columns('tpch_sf1.nation') }}
from {{ source('tpch_sf1', 'nation') }} as src
