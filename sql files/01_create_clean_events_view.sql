-- =====================================================================
-- Phase 1 -- Canonical clean event view
--
-- Reads the public GA4 e-commerce sample and produces the single source of
-- truth for every downstream query: one row per real user action, with
-- duplicate double-fires removed.
--
-- Event names are kept exactly as GA4 records them. The five that make up
-- the purchase funnel are:
--   page_view -> view_item -> add_to_cart -> begin_checkout -> purchase
-- =====================================================================

CREATE OR REPLACE VIEW `kyc-funnel-analysis.ecommerce_funnel.events_clean` AS
WITH raw_events AS (
  SELECT
    user_pseudo_id                     AS user_id,
    device.operating_system            AS device_os,
    event_name,
    TIMESTAMP_MICROS(event_timestamp)  AS event_timestamp
  FROM
    `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE
    user_pseudo_id IS NOT NULL
)
SELECT
  user_id,
  device_os,
  event_name,
  event_timestamp
FROM
  raw_events
-- Keep one event per user + event type + second. Rapid double-clicks and
-- client-side retries fire the same event several times inside one second;
-- leaving them in would inflate every conversion count downstream.
QUALIFY
  ROW_NUMBER() OVER (
    PARTITION BY user_id, event_name, TIMESTAMP_TRUNC(event_timestamp, SECOND)
    ORDER BY event_timestamp ASC
  ) = 1;
