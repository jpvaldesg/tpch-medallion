{# calendar dimension. one row per day across the business calendar range. #}
with

date_spine as (
    {{ dbt_utils.date_spine(
        datepart="day",
        start_date="cast('" ~ var('calendar_start_date') ~ "' as date)",
        end_date="cast('" ~ var('calendar_end_date') ~ "' as date)"
    ) }}
),

final as (
    select
        cast(to_char(date_day, 'YYYYMMDD') as integer) as date_key,
        cast(date_day as date) as calendar_date,
        year(date_day) as calendar_year,
        quarter(date_day) as calendar_quarter,
        month(date_day) as calendar_month,
        monthname(date_day) as month_name,
        cast(to_char(date_day, 'YYYYMM') as integer) as year_month,
        cast(date_trunc('month', date_day) as date) as first_day_of_month,
        last_day(date_day, 'month') as last_day_of_month,
        weekiso(date_day) as iso_week,
        dayofweekiso(date_day) as day_of_week,
        dayname(date_day) as day_name,
        dayofweekiso(date_day) in (6, 7) as is_weekend
    from date_spine
)

select *
from final
