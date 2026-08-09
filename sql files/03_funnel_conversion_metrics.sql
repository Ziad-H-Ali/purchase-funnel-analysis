-- =====================================================================
-- Phase 3 -- Purchase funnel conversion, split by platform
--
-- One row per user with a flag for each funnel milestone reached, then
-- aggregated into step-to-step conversion rates. ROLLUP adds the grand
-- total row.
--
-- Two things worth noting:
--
-- 1. Platform is assigned with a COUNT(DISTINCT) check, NOT MAX(device_os).
--    MAX() on a string returns whatever sorts last, and BigQuery sorts by
--    Unicode code point, so lowercase 'iOS' outranks every uppercase OS
--    name. Every multi-platform user was silently being relabelled iOS.
--
-- 2. Every rate below is CONDITIONAL: the denominator is users who reached
--    the previous step, which is what a funnel chart implies. A ratio of two
--    independent milestone counts is not the same thing -- users can reach
--    begin_checkout without a recorded add_to_cart, which inflates that link
--    badly if the previous step isn't required.
--
-- Saved as a view (not just a one-off query) so the dashboard has a named
-- BigQuery object to connect to.
-- =====================================================================

CREATE OR REPLACE VIEW `kyc-funnel-analysis.ecommerce_funnel.funnel_by_platform` AS
WITH user_milestones AS (
  SELECT
    user_id,

    CASE
      WHEN COUNT(DISTINCT device_os) > 1 THEN 'Multi-Device'
      ELSE MAX(device_os)
    END AS platform,

    MAX(CASE WHEN event_name = 'page_view'      THEN 1 ELSE 0 END) AS visited,
    MAX(CASE WHEN event_name = 'view_item'      THEN 1 ELSE 0 END) AS viewed_product,
    MAX(CASE WHEN event_name = 'add_to_cart'    THEN 1 ELSE 0 END) AS added_to_cart,
    MAX(CASE WHEN event_name = 'begin_checkout' THEN 1 ELSE 0 END) AS began_checkout,
    MAX(CASE WHEN event_name = 'purchase'       THEN 1 ELSE 0 END) AS purchased
  FROM
    `kyc-funnel-analysis.ecommerce_funnel.events_clean`
  GROUP BY
    user_id
)

SELECT
  -- Alias deliberately differs from the input column name: an output alias
  -- of `platform` would shadow the CTE column and break GROUP BY ROLLUP.
  IF(GROUPING(platform) = 1, 'Total / All', IFNULL(platform, 'Unknown')) AS platform_segment,

  -- Users reaching each milestone
  SUM(visited)        AS visited,
  SUM(viewed_product) AS viewed_product,
  SUM(added_to_cart)  AS added_to_cart,
  SUM(began_checkout) AS began_checkout,
  SUM(purchased)      AS purchased,

  -- Step-to-step conversion, each conditional on the previous step
  ROUND(SUM(CASE WHEN visited = 1 AND viewed_product = 1 THEN 1 ELSE 0 END) * 100.0
        / NULLIF(SUM(visited), 0), 2) AS pct_visit_to_product,

  ROUND(SUM(CASE WHEN viewed_product = 1 AND added_to_cart = 1 THEN 1 ELSE 0 END) * 100.0
        / NULLIF(SUM(viewed_product), 0), 2) AS pct_product_to_cart,

  ROUND(SUM(CASE WHEN added_to_cart = 1 AND began_checkout = 1 THEN 1 ELSE 0 END) * 100.0
        / NULLIF(SUM(added_to_cart), 0), 2) AS pct_cart_to_checkout,

  ROUND(SUM(CASE WHEN began_checkout = 1 AND purchased = 1 THEN 1 ELSE 0 END) * 100.0
        / NULLIF(SUM(began_checkout), 0), 2) AS pct_checkout_to_purchase,

  -- Completed all five steps in order
  ROUND(SUM(CASE WHEN visited = 1 AND viewed_product = 1 AND added_to_cart = 1
                  AND began_checkout = 1 AND purchased = 1 THEN 1 ELSE 0 END) * 100.0
        / NULLIF(SUM(visited), 0), 2) AS pct_full_journey
FROM
  user_milestones
WHERE
  visited = 1   -- anchor every denominator to users who actually entered the site
GROUP BY
  ROLLUP(platform)
ORDER BY
  CASE WHEN GROUPING(platform) = 1 THEN 1 ELSE 0 END,
  visited DESC;
