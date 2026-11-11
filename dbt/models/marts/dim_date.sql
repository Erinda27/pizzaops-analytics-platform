-- dim_date
-- A standard date dimension covering the full year of the Maven Analytics dataset.
-- Grain: one row per calendar date (2015-01-01 to 2015-12-31).
-- Uses dbt_date package utilities where available; pure SQL fallback below.

{{
    config(
        materialized = 'table',
        tags         = ['marts', 'dimension']
    )
}}

WITH date_spine AS (
    {{
        dbt_utils.date_spine(
            datepart   = "day",
            start_date = "cast('2015-01-01' as date)",
            end_date   = "cast('2016-01-01' as date)"
        )
    }}
),

enriched AS (
    SELECT
        date_day::DATE                                              AS date_id,

        -- Calendar attributes
        YEAR(date_day)                                             AS year_number,
        QUARTER(date_day)                                          AS quarter_number,
        'Q' || QUARTER(date_day)                                   AS quarter_label,
        MONTH(date_day)                                            AS month_number,
        MONTHNAME(date_day)                                        AS month_name,
        DAYOFWEEK(date_day)                                        AS day_of_week,     -- 0=Sun
        DAYNAME(date_day)                                          AS day_name,
        DAY(date_day)                                              AS day_of_month,
        DAYOFYEAR(date_day)                                        AS day_of_year,
        WEEKOFYEAR(date_day)                                       AS week_of_year,

        -- Boolean flags (useful for BI filtering)
        CASE WHEN DAYOFWEEK(date_day) IN (0, 6) THEN TRUE
             ELSE FALSE END                                        AS is_weekend,
        CASE WHEN DAYOFWEEK(date_day) IN (0, 6) THEN FALSE
             ELSE TRUE END                                         AS is_weekday,

        -- Fiscal quarters (assuming Jan–Dec fiscal year)
        QUARTER(date_day)                                          AS fiscal_quarter,
        YEAR(date_day)                                             AS fiscal_year,

        -- Human-readable labels
        TO_CHAR(date_day, 'YYYY-MM')                               AS year_month_label,
        TO_CHAR(date_day, 'Mon YYYY')                              AS month_year_label

    FROM date_spine
)

SELECT * FROM enriched
ORDER BY date_id
