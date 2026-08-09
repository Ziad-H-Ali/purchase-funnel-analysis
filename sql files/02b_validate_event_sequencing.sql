-- =====================================================================
-- Phase 2 -- EDA: do users move through the funnel in order?
--
-- Assigns each funnel event a step number, then uses LAG() to compare each
-- event with the same user's previous one. The difference between the two
-- step numbers classifies the transition. This is what surfaces repeats,
-- backward moves and step skips before any conversion rate is calculated.
--
-- Saved as a view (not just a one-off query) so the dashboard has a named
-- BigQuery object to connect to.
-- =====================================================================

CREATE OR REPLACE VIEW `kyc-funnel-analysis.ecommerce_funnel.transition_summary` AS
WITH base_steps AS (
  SELECT
    user_id,
    event_name,
    event_timestamp,
    CASE event_name
      WHEN 'page_view'      THEN 1
      WHEN 'view_item'      THEN 2
      WHEN 'add_to_cart'    THEN 3
      WHEN 'begin_checkout' THEN 4
      WHEN 'purchase'       THEN 5
    END AS step_number
  FROM
    `kyc-funnel-analysis.ecommerce_funnel.events_clean`
  WHERE
    -- Filter to funnel events BEFORE the window function runs. Non-funnel
    -- events would carry a NULL step number and break every comparison.
    event_name IN ('page_view', 'view_item', 'add_to_cart', 'begin_checkout', 'purchase')
),

sequenced_events AS (
  SELECT
    step_number,
    LAG(step_number) OVER (
      PARTITION BY user_id
      ORDER BY event_timestamp ASC
    ) AS prev_step_number
  FROM
    base_steps
)

SELECT
  CASE
    WHEN prev_step_number IS NULL            THEN 'First Event'
    WHEN step_number - prev_step_number = 1  THEN 'Normal Progression'
    WHEN step_number - prev_step_number = 0  THEN 'Same Step Repeat'
    WHEN step_number - prev_step_number < 0  THEN 'Backward Movement'
    WHEN step_number - prev_step_number > 1  THEN 'Step Skip'
  END AS transition_status,
  COUNT(*) AS total_events,
  ROUND(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER (), 2) AS pct_of_total
FROM
  sequenced_events
GROUP BY
  transition_status
ORDER BY
  total_events DESC;
