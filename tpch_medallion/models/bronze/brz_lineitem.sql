{# raw copy of tpch_sf1.lineitem plus load audit columns. no renaming, casting or filtering. #}
select
    src.*,
    {{ audit_columns('tpch_sf1.lineitem') }}
from {{ source('tpch_sf1', 'lineitem') }} as src
