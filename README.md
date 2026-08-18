---
tags: [sql, bigquery, funnel-analysis, ecommerce, portfolio-project]
date: 2026-08-08
---

# Purchase Funnel Drop-Off Analysis

**Where does an online store lose its shoppers, and is the platform to blame?**

This is a SQL analysis of 92 days of clickstream data from the Google
Merchandise Store, covering 269,792 shoppers and about 1.8 million recorded
events. It follows the path from landing on the site through to completing a
purchase, and asks where along that path the store loses people.

The short answer is that 1.08% of visitors complete the full journey. The more
useful answer is that the drop-off is not where it first appears to be, and
that a platform gap which looked like the obvious cause turned out to be a bug
in my own code.

---

## Three findings

### 1. The funnel loses almost everyone at the top, then stabilises

| Transition | Conversion |
|---|---:|
| Visited site → viewed a product | 22.69% |
| Viewed a product → added to cart | 20.48% |
| Added to cart → began checkout | 45.10% |
| Began checkout → purchased | 45.49% |
| **Full journey (all five steps)** | **1.08%** |

Over three-quarters of visitors leave without looking at a single product, and
of those who do look at one, roughly four in five never add it to a cart. After
that point the pattern reverses. Conversion more than doubles, from 20.48% to
45.10%, and then holds steady through checkout.

The most likely explanation is survivorship. The early steps are full of casual
traffic, people browsing with no real intention of buying. By the time users
reach the cart stage, most of that traffic has already gone, so the group being
measured is a self-selected set of shoppers who arrived wanting to buy
something. The later steps look easy because of who is left in the sample, not
because those steps are genuinely easier to complete.

That distinction matters for what a business would do about it. A team looking
at this funnel might reasonably decide the checkout needs work, since the
biggest raw numbers sit there. But the 45% checkout conversion is already
flattered by selection. The genuine loss is at the top, where three-quarters of
visitors leave before engaging with a product at all.

### 2. Platform makes no meaningful difference, and the finding that said otherwise was my bug

An earlier version of this analysis reported that, of users who viewed a
product, 22.61% of iOS users went on to add it to cart against 18.62% of
Android users. That is a gap of almost four percentage points, and it came with
a tidy explanation about Android hardware fragmentation.

The finding was wrong. The cause was a single line of SQL.

To give each user one platform label, I used `MAX(device_os)`. Applied to text,
`MAX()` returns whichever value sorts last. BigQuery sorts text by Unicode code
point, and in that ordering lowercase letters rank above uppercase ones. Since
`'iOS'` begins with a lowercase `i` (code point 0x69), it outranks `'Android'`,
`'Windows'`, `'Macintosh'` and `'Web'`. The practical effect was that every user
who appeared on more than one platform was quietly relabelled as an iOS user.

Those multi-platform users convert far above average, so iOS ended up absorbing
a high-converting group that did not belong to it. The fix was to give them
their own segment rather than folding them into whichever label happened to
sort last:

```sql
CASE WHEN COUNT(DISTINCT device_os) > 1 THEN 'Multi-Device'
     ELSE MAX(device_os) END
```

Product → cart conversion, before and after:

| | iOS | Android | Gap |
|---|---:|---:|---:|
| Before (buggy) | 22.61% | 18.62% | 3.99pp |
| After (corrected) | 19.06% | 18.58% | 0.48pp |

Across every single-platform segment, full-journey conversion sits between
0.76% and 0.94%. There is no platform effect in this data. The gap was entirely
an artefact of how I had assigned the labels.

### 3. Step-to-step rates are not the same as milestone ratios

The first version of the funnel calculated each rate as
`users_at_step_N+1 / users_at_step_N`, dividing one milestone count by another.
That only gives a true conversion rate if everyone who reached a step also
passed through the step before it.

In this data, many users did not. Of the 9,715 users who began checkout, 4,058
(41.8%) had no recorded `add_to_cart` event at all. Including them made cart to
checkout look like 77.45% conversion, when the rate among users who actually
added something to a cart is 45.10%. The end-to-end figure moved from 1.64%
down to 1.08%.

Every rate published here requires the previous step. The survivorship pattern
in finding 1 still holds after the correction. It is about half the size the
original number suggested, but it does not disappear.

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

A note on the Multi-Device row. It converts around thirteen times better than
any single-platform segment, which makes it the most eye-catching number in the
table and also the least trustworthy one. To land in that segment at all, a
user has to be recorded on two or more platforms, and that takes repeat visits.
The segment is therefore closer to a measure of engagement than a measure of
device usage, and engaged users were always going to convert better. Using more
devices is not what causes anyone to buy. It is included here for completeness
but left off the dashboard, where there is no room to explain the caveat
alongside the chart.

---

## Method

**Source.** `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`,
the public GA4 sample dataset. It contains 92 days of clickstream from the
Google Merchandise Store. Event names are used exactly as GA4 records them,
with nothing renamed or simulated.

**Funnel.** `page_view → view_item → add_to_cart → begin_checkout → purchase`

| File | Purpose |
|---|---|
| `01_create_clean_events_view.sql` | Canonical clean view: filters null user IDs, dedupes |
| `02a_duplicate_count.sql` | Quantifies what the dedup removed |
| `02b_validate_event_sequencing.sql` | Classifies every step transition with `LAG()` |
| `03_funnel_conversion_metrics.sql` | Conditional funnel and platform split |

The BigQuery project ID visible in these files, `kyc-funnel-analysis`, is a
holdover from an earlier version of this project. The dataset was later
rescoped to plain e-commerce funnel analysis. GCP project IDs cannot be renamed
after creation without rebuilding the project, which was not worth doing.

**Cleaning.** Rapid double-clicks and client-side retries cause the same event
to fire several times within a single second. Removing duplicates on
`(user_id, event_name, second)` dropped 25,517 redundant rows that would
otherwise have inflated every conversion count.

**Sequence validation.** Before calculating any conversion rate, `LAG()`
compares each event against the same user's previous event to check whether
people actually move through the funnel in order:

| Transition type | Events | % |
|---|---:|---:|
| Same Step Repeat | 929,489 | 51.15% |
| Normal Progression | 293,554 | 16.16% |
| Backward Movement | 290,815 | 16.00% |
| First Event | 269,821 | 14.85% |
| Step Skip | 33,378 | 1.84% |

Only 16% of transitions are clean forward movement. The step-skip rate of 1.84%
looks minor at first, but that figure counts individual movements between
events rather than people. A user with fifty recorded events might skip a step
once, which barely registers as a percentage of all movements while still
meaning that user skipped the step entirely. Counting people instead of
movements is what led to finding 3, where 41.8% of everyone who reached
checkout had bypassed the cart stage.

**Counting rule.** Every metric counts distinct users rather than rows. The
cleaned data keeps one row per user action rather than collapsing each user
down to a single summary row, which is what makes the repeat behaviour above
visible at all. The trade-off is that an active user contributes many more rows
than a casual one, so counting rows would let the busiest users dominate any
result. Reducing to one row per user first, then counting, avoids that.

---

## Limitations

- **Sample dataset.** The GA4 public sample is obfuscated and is not a complete
  record of the store's traffic, so the absolute volumes here are not the real
  business's numbers.
- **`device_os` is platform as reported by GA4.** `Web` appears as its own
  value alongside operating system names, so this is not a strict web-versus-app
  split.
- **Multi-Device is confounded by engagement,** as described above. Reported for
  completeness only.
- **Event ordering ties.** `LAG()` and `ROW_NUMBER()` order events by timestamp.
  Where two events share an identical timestamp, the tie is broken
  non-deterministically. The source has no event ID column to use as a
  secondary sort key.
- **Correlational.** This is observational clickstream data. It shows where
  users leave, not why they leave.

---

## Dashboard

**[Purchase Funnel Drop-Off Analysis on Tableau Public](https://public.tableau.com/app/profile/ziad.ali8502/viz/Book1_17870824322920/Dashboard1)**

Four tiles: a "Revenue at Risk" KPI, the funnel chart, conversion by platform,
and the transition-type breakdown above.
