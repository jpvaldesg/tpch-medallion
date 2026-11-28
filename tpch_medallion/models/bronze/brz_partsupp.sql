{# raw copy of tpch_sf1.partsupp plus load audit columns. no renaming, casting or filtering. #}
select
    src.*,
    {{ audit_columns('tpch_sf1.partsupp') }}
from {{ source('tpch_sf1', 'partsupp') }} as src
