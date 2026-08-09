-- =====================================================================
-- Phase 2 -- EDA: how much duplication did the dedup in 01 remove?
--
-- Applies the same ROW_NUMBER key used in 01, then counts everything that
-- was NOT the first event in its group. Quantifies the cleaning step so the
-- README can state the impact rather than assert it.
-- =====================================================================

SELECT
  COUNT(*) AS duplicate_rows_dropped
FROM (
  SELECT
    ROW_NUMBER() OVER (
      PARTITION BY user_pseudo_id,
                   event_name,
                   TIMESTAMP_TRUNC(TIMESTAMP_MICROS(event_timestamp), SECOND)
      ORDER BY event_timestamp ASC
    ) AS row_num
  FROM
    `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE
    user_pseudo_id IS NOT NULL
)
WHERE
  row_num > 1;
