---
tags: [sql, bigquery, funnel-analysis, ecommerce, portfolio-project]
date: 2026-08-08
---

# Purchase Funnel Drop-Off Analysis

**Where does an online store lose its shoppers, and is the platform to blame?**

An end-to-end SQL analysis of 92 days of real clickstream data from the Google
Merchandise Store — 269,792 shoppers, 1.8M events — tracing the path from
landing on the site to completing a purchase.

**Headline:** only **1.08%** of visitors complete the full journey. But the
drop-off is not where it first appears to be, and the platform gap that looked
like the obvious culprit turned out to be an artifact of my own aggregation.

---

## Three findings

### 1. The funnel loses almost everyone at the top, then stabilises

| Transition | Conversion |
|---|---:|
| Visited site → viewed a product | **22.69%** |
| Viewed a product → added to cart | **20.48%** |
| Added to cart → began checkout | **45.10%** |
| Began checkout → purchased | **45.49%** |
| **Full journey (all five steps)** | **1.08%** |

Over three-quarters of visitors leave without viewing a single product, and
four-fifths of those who do view one never add to cart. But conversion then
**more than doubles** — from 20.48% to 45.10% — and holds.

The most plausible reading is **survivorship**: the early steps are dominated
by casual, low-intent traffic, so the users still present at the cart stage are
a self-selected group who arrived with purchase intent. Later-stage rates are
high not because those steps are easy, but because only committed shoppers are
still being measured. Optimisation effort aimed at the checkout would be
chasing a number that is already inflated by who is left.

### 2. Platform makes no meaningful difference — and the finding that said otherwise was my bug

An earlier version of this analysis reported **iOS converting at 22.61% versus
Android at 18.62%** at the product-view step — a 3.99pp gap, with a tidy
explanation about Android hardware fragmentation.

It was wrong, and the cause was one line of SQL.

To assign each user a single platform I used `MAX(device_os)`. `MAX()` on a
string returns whichever value sorts last, and **BigQuery sorts by Unicode code
point, where lowercase letters rank above uppercase ones**. `'iOS'` (`i` =
0x69) therefore outranks `'Android'`, `'Windows'`, `'Macintosh'` and `'Web'`.
Every user who appeared on more than one platform was silently relabelled iOS.

Those multi-platform users are unusually engaged and convert far above average,
so iOS absorbed a high-converting group that did not belong to it. Correcting
the segmentation:

```sql
CASE WHEN COUNT(DISTINCT device_os) > 1 THEN 'Multi-Device'
     ELSE MAX(device_os) END
```

| | iOS | Android | Gap |
|---|---:|---:|---:|
| Before (buggy) | 22.61% | 18.62% | 3.99pp |
| After (corrected) | **19.06%** | **18.58%** | **0.48pp** |

Across every single-platform segment the full-journey rate spans just
0.76%–0.94%. **There is no platform effect.** The entire finding was the bug.

### 3. Step-to-step rates are not the same as milestone ratios

The first version of the funnel calculated each rate as
`users_at_step_N+1 / users_at_step_N` — two independent counts. That is only a
true conversion rate if everyone who reached a step also passed through the one
before it.

They don't. **4,058 of the 9,715 users who began checkout (41.8%) had no
recorded `add_to_cart` event at all.** Counting them made cart → checkout look
like 77.45% when the conditional rate is **45.10%**, and pushed the end-to-end
figure from 1.08% to 1.64%.

Every rate published here requires the previous step. The survivorship rebound
survives the correction — it is roughly half the size the original number
implied, not absent.

---

## Platform breakdown

| Platform | Visitors | Visit→Product | Product→Cart | Cart→Checkout | Checkout→Purchase | Full journey |
|---|---:|---:|---:|---:|---:|---:|
| Web | 155,328 | 22.07% | 19.73% | 43.44% | 43.82% | 0.94% |
| iOS | 30,402 | 21.47% | 19.06% | 44.77% | 40.83% | 0.85% |
| Windows | 30,326 | 21.95% | 18.16% | 42.36% | 38.50% | 0.76% |
| Android | 22,650 | 21.63% | 18.58% | 42.20% | 40.52% | 0.79% |
| Macintosh | 19,530 | 22.03% | 18.71% | 43.48% | 40.03% | 0.86% |
| `<Other>` | 6,585 | 20.90% | 19.40% | 44.19% | 40.72% | 0.82% |
| Multi-Device | 4,971 | 63.85% | 42.19% | 59.37% | 70.77% | 11.43% |
| **Total** | **269,792** | **22.69%** | **20.48%** | **45.10%** | **45.49%** | **1.08%** |

⚠️ **The Multi-Device row is reported, not interpreted.** It converts ~13×
better than any single-platform segment, but the label is *defined by* activity
on two or more platforms, which requires more visits. Engagement produces the
label; the label does not produce the conversion. Treating it as a finding
would be conditioning on a collider.

---

## Method

**Source:** `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*` —
the public GA4 sample, 92 days of genuine clickstream from the Google
Merchandise Store. Event names are used exactly as GA4 records them; nothing is
renamed or simulated.

**Funnel:** `page_view → view_item → add_to_cart → begin_checkout → purchase`

| File | Purpose |
|---|---|
| `01_create_clean_events_view.sql` | Canonical clean view: filters null user IDs, dedupes |
| `02a_duplicate_count.sql` | Quantifies what the dedup removed |
| `02b_validate_event_sequencing.sql` | Classifies every step transition with `LAG()` |
| `03_funnel_conversion_metrics.sql` | Conditional funnel + platform split |

*(The BigQuery project ID visible in these files, `kyc-funnel-analysis`, is a
holdover from an earlier project scope. The dataset was rescoped to plain
e-commerce funnel analysis; the project ID itself can't be renamed in GCP
without recreating the project, which wasn't worth doing.)*

**Cleaning.** Rapid double-clicks and client retries fire the same event
repeatedly within one second. Deduplicating on
`(user_id, event_name, second)` removed **25,517** redundant rows that would
otherwise have inflated every conversion count.

**Sequence validation.** Before calculating any rate, `LAG()` compares each
event with the user's previous one:

| Transition type | Events | % |
|---|---:|---:|
| Same Step Repeat | 929,489 | 51.15% |
| Normal Progression | 293,554 | 16.16% |
| Backward Movement | 290,815 | 16.00% |
| First Event | 269,821 | 14.85% |
| Step Skip | 33,378 | 1.84% |

Only 16% of transitions are clean forward movement. That 1.84% step-skip rate
is what prompted the check in finding 3 — at user level it turned out to be far
larger.

**All metrics count distinct users, never rows.** Event-level granularity is
preserved deliberately so that repeat behaviour stays visible.

---

## Limitations

- **Sample dataset.** The GA4 public sample is obfuscated and not a complete
  record of the store's traffic, so absolute volumes are not the real business's.
- **`device_os` is platform as reported by GA4.** `Web` is treated as its own
  platform; it is not a strict web-versus-app split.
- **Multi-Device is a collider,** as above. Reported for completeness only.
- **Event ordering ties.** `LAG()`/`ROW_NUMBER()` order by timestamp; two events
  sharing an identical timestamp break ties non-deterministically. No event-ID
  column exists in the source to use as a tiebreaker.
- **Correlational.** This is observational clickstream data. It shows where
  users leave, not why.

---

## Dashboard

**[Purchase Funnel Drop-Off Analysis — Tableau Public](https://public.tableau.com/app/profile/ziad.ali8502/viz/Book1_17870824322920/Dashboard1)**

Four tiles: a "Revenue at Risk" KPI, the funnel chart, conversion by
platform, and the transition-type breakdown above.
