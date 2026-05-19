-- =========================================
-- MISSINGNESS AUDIT — Phase 1
-- Data Invisibility and Social Vulnerability
-- =========================================
--
-- Argument: counties with the highest social vulnerability (SVI)
-- are also the ones with the most missing or suppressed health
-- outcome data in CDC PLACES — a structural equity problem that
-- shapes every downstream analysis.
--
-- Run order:
--   1. Create schema (idempotent)
--   2. Build analytics.county_missingness
--   3. Build analytics.missingness_by_svi_quartile
--   4. Run comparison query (top/bottom 50 SVI counties)
--
-- Dependencies:
--   analytics.fact_health_measure
--   analytics.dim_location
--   analytics.dim_measure
--   analytics.dim_svi
--   analytics.stg_places_cleaned  (for suppression footnote detail)


CREATE SCHEMA IF NOT EXISTS analysis;


-- =========================================
-- QUERY 1: County-level missingness rate
-- =========================================
-- The "expected universe" is every (county × measure) combination
-- for age-adjusted prevalence (AgeAdjPrv), which is the canonical
-- value type used throughout this project. A slot is counted as
-- missing if:
--   (a) The fact row exists but data_value IS NULL  (suppressed/unreported), OR
--   (b) No fact row exists for that county × measure at all.
-- Both represent data the county is invisible in.

DROP TABLE IF EXISTS analytics.county_missingness;

CREATE TABLE analytics.county_missingness AS
WITH measure_universe AS (
    -- All measures that should have an AgeAdjPrv observation somewhere
    SELECT DISTINCT measure_id
    FROM analytics.fact_health_measure
    WHERE data_value_type_id = 'AgeAdjPrv'
),
expected_grid AS (
    -- Every county × every tracked measure = the full expected dataset
    SELECT
        l.location_id,
        l.location_name,
        l.state_abbr,
        mu.measure_id
    FROM analytics.dim_location l
    CROSS JOIN measure_universe mu
),
present_data AS (
    -- Observations that actually have a non-null value
    SELECT location_id, measure_id
    FROM analytics.fact_health_measure
    WHERE data_value_type_id = 'AgeAdjPrv'
      AND data_value IS NOT NULL
)
SELECT
    g.location_id,
    g.location_name,
    g.state_abbr,
    COUNT(*)                          AS total_expected_measures,
    COUNT(p.location_id)              AS measures_with_data,
    COUNT(*) - COUNT(p.location_id)   AS missing_count,
    ROUND(
        (COUNT(*) - COUNT(p.location_id))::numeric
        / COUNT(*) * 100,
        2
    )                                 AS missingness_rate_pct
FROM expected_grid g
LEFT JOIN present_data p
    ON g.location_id = p.location_id
    AND g.measure_id = p.measure_id
GROUP BY g.location_id, g.location_name, g.state_abbr
ORDER BY missingness_rate_pct DESC;


-- =========================================
-- QUERY 2: Missingness by SVI quartile
-- =========================================
-- Divides counties into four equal groups by svi_overall (NTILE 1 =
-- lowest vulnerability, NTILE 4 = highest). Shows whether missingness
-- rises with social vulnerability.

DROP TABLE IF EXISTS analytics.missingness_by_svi_quartile;

CREATE TABLE analytics.missingness_by_svi_quartile AS
WITH county_quartiles AS (
    SELECT
        cm.location_id,
        cm.location_name,
        cm.state_abbr,
        cm.missingness_rate_pct,
        cm.total_expected_measures,
        cm.missing_count,
        s.svi_overall,
        NTILE(4) OVER (ORDER BY s.svi_overall ASC) AS svi_quartile
    FROM analytics.county_missingness cm
    JOIN analytics.dim_svi s
        ON cm.location_id = s.location_id
    WHERE s.svi_overall IS NOT NULL
)
SELECT
    svi_quartile,
    CASE svi_quartile
        WHEN 1 THEN 'Q1 — Lowest Vulnerability'
        WHEN 2 THEN 'Q2 — Low-Medium Vulnerability'
        WHEN 3 THEN 'Q3 — Medium-High Vulnerability'
        WHEN 4 THEN 'Q4 — Highest Vulnerability'
    END                                                     AS quartile_label,
    COUNT(*)                                                AS county_count,
    ROUND(MIN(svi_overall)::numeric, 4)                     AS svi_min,
    ROUND(MAX(svi_overall)::numeric, 4)                     AS svi_max,
    ROUND(AVG(missingness_rate_pct)::numeric, 2)            AS avg_missingness_rate_pct,
    ROUND(MIN(missingness_rate_pct)::numeric, 2)            AS min_missingness_rate_pct,
    ROUND(MAX(missingness_rate_pct)::numeric, 2)            AS max_missingness_rate_pct,
    ROUND(STDDEV(missingness_rate_pct)::numeric, 2)         AS stddev_missingness_rate_pct,
    SUM(cm_agg.total_missing)                               AS total_missing_observations,
    SUM(cm_agg.total_expected)                              AS total_expected_observations
FROM county_quartiles
-- Re-aggregate raw counts per quartile for the totals columns
JOIN (
    SELECT
        cm2.location_id,
        cm2.missing_count   AS total_missing,
        cm2.total_expected_measures AS total_expected
    FROM analytics.county_missingness cm2
) cm_agg ON county_quartiles.location_id = cm_agg.location_id
GROUP BY svi_quartile
ORDER BY svi_quartile;


-- =========================================
-- QUERY 3: Top 50 vs Bottom 50 SVI counties
-- =========================================
-- Point comparison: the 50 most vulnerable counties vs the 50 least.
-- Run as a standalone SELECT (no permanent table needed).

WITH ranked_counties AS (
    SELECT
        cm.location_id,
        cm.location_name,
        cm.state_abbr,
        cm.missingness_rate_pct,
        cm.missing_count,
        cm.total_expected_measures,
        s.svi_overall,
        ROW_NUMBER() OVER (ORDER BY s.svi_overall DESC) AS rank_highest_svi,
        ROW_NUMBER() OVER (ORDER BY s.svi_overall ASC)  AS rank_lowest_svi
    FROM analytics.county_missingness cm
    JOIN analytics.dim_svi s
        ON cm.location_id = s.location_id
    WHERE s.svi_overall IS NOT NULL
),
top_50 AS (
    SELECT
        'Top 50 — Highest Vulnerability' AS group_label,
        ROUND(AVG(missingness_rate_pct)::numeric, 2)          AS avg_missingness_rate_pct,
        ROUND(AVG(svi_overall)::numeric, 4)                   AS avg_svi,
        ROUND(MIN(missingness_rate_pct)::numeric, 2)          AS min_missingness_rate_pct,
        ROUND(MAX(missingness_rate_pct)::numeric, 2)          AS max_missingness_rate_pct,
        COUNT(*)                                               AS county_count,
        SUM(missing_count)                                     AS total_missing_observations
    FROM ranked_counties
    WHERE rank_highest_svi <= 50
),
bottom_50 AS (
    SELECT
        'Bottom 50 — Lowest Vulnerability' AS group_label,
        ROUND(AVG(missingness_rate_pct)::numeric, 2)          AS avg_missingness_rate_pct,
        ROUND(AVG(svi_overall)::numeric, 4)                   AS avg_svi,
        ROUND(MIN(missingness_rate_pct)::numeric, 2)          AS min_missingness_rate_pct,
        ROUND(MAX(missingness_rate_pct)::numeric, 2)          AS max_missingness_rate_pct,
        COUNT(*)                                               AS county_count,
        SUM(missing_count)                                     AS total_missing_observations
    FROM ranked_counties
    WHERE rank_lowest_svi <= 50
)
SELECT * FROM top_50
UNION ALL
SELECT * FROM bottom_50;


-- =========================================
-- QUERY 4: Population confound diagnostic
-- =========================================
-- Tests whether missingness is driven by county population size
-- rather than SVI. If tiny low-SVI rural counties are driving the
-- reversed pattern, missingness is a sample-size artifact, not equity.

SELECT
    CASE
        WHEN f.total_population < 10000  THEN '1 — Under 10k'
        WHEN f.total_population < 50000  THEN '2 — 10k to 50k'
        WHEN f.total_population < 250000 THEN '3 — 50k to 250k'
        ELSE                                  '4 — Over 250k'
    END                                                   AS pop_band,
    COUNT(DISTINCT cm.location_id)                        AS county_count,
    ROUND(AVG(cm.missingness_rate_pct)::numeric, 2)       AS avg_missingness_pct,
    ROUND(AVG(s.svi_overall)::numeric, 4)                 AS avg_svi
FROM analytics.county_missingness cm
JOIN analytics.dim_svi s ON cm.location_id = s.location_id
JOIN (
    SELECT DISTINCT ON (location_id)
        location_id, total_population
    FROM analytics.fact_health_measure
    WHERE total_population IS NOT NULL
    ORDER BY location_id, year DESC
) f ON cm.location_id = f.location_id
WHERE s.svi_overall IS NOT NULL
GROUP BY pop_band
ORDER BY pop_band;


-- =========================================
-- QUERY 5: High-missingness county detail
-- =========================================
-- Lists the specific counties with most missing data alongside SVI
-- and population — reveals whether small rural low-SVI counties are
-- the driver, or whether there is a genuine pattern to investigate.

SELECT
    cm.location_name,
    cm.state_abbr,
    cm.missingness_rate_pct,
    cm.missing_count,
    cm.total_expected_measures,
    ROUND(s.svi_overall::numeric, 4)  AS svi_overall,
    f.total_population
FROM analytics.county_missingness cm
JOIN analytics.dim_svi s ON cm.location_id = s.location_id
JOIN (
    SELECT DISTINCT ON (location_id)
        location_id, total_population
    FROM analytics.fact_health_measure
    WHERE total_population IS NOT NULL
    ORDER BY location_id, year DESC
) f ON cm.location_id = f.location_id
WHERE cm.missingness_rate_pct > 0
ORDER BY cm.missingness_rate_pct DESC
LIMIT 30;


-- =========================================
-- QUERY 6: Confidence interval width by SVI quartile
-- =========================================
-- Even when data exists, high-SVI counties have wider confidence
-- intervals — meaning the data is less precise for exactly the
-- communities that need targeted investment. This is the primary
-- equity argument supported by this dataset.
-- Result: Q1 avg=5.067, Q2=5.200, Q3=5.437, Q4=5.657 (11.6% wider)

DROP TABLE IF EXISTS analytics.ci_width_by_svi_quartile;

CREATE TABLE analytics.ci_width_by_svi_quartile AS
WITH obs_with_quartile AS (
    SELECT
        f.location_id,
        s.svi_overall,
        f.high_confidence_limit - f.low_confidence_limit AS ci_width,
        NTILE(4) OVER (ORDER BY s.svi_overall ASC)        AS svi_quartile
    FROM analytics.fact_health_measure f
    JOIN analytics.dim_svi s ON f.location_id = s.location_id
    WHERE f.data_value_type_id = 'AgeAdjPrv'
      AND f.data_value IS NOT NULL
      AND f.low_confidence_limit IS NOT NULL
      AND f.high_confidence_limit IS NOT NULL
      AND s.svi_overall IS NOT NULL
)
SELECT
    svi_quartile,
    CASE svi_quartile
        WHEN 1 THEN 'Q1 — Lowest Vulnerability'
        WHEN 2 THEN 'Q2 — Low-Medium'
        WHEN 3 THEN 'Q3 — Medium-High'
        WHEN 4 THEN 'Q4 — Highest Vulnerability'
    END                                              AS quartile_label,
    COUNT(*)                                         AS observation_count,
    ROUND(MIN(svi_overall)::numeric, 4)              AS svi_min,
    ROUND(MAX(svi_overall)::numeric, 4)              AS svi_max,
    ROUND(AVG(ci_width)::numeric, 3)                 AS avg_ci_width,
    ROUND(MIN(ci_width)::numeric, 3)                 AS min_ci_width,
    ROUND(MAX(ci_width)::numeric, 3)                 AS max_ci_width,
    ROUND(STDDEV(ci_width)::numeric, 3)              AS stddev_ci_width
FROM obs_with_quartile
GROUP BY svi_quartile
ORDER BY svi_quartile;


-- =========================================
-- QUERY 7: Population-controlled CI width check
-- =========================================
-- Addresses the reviewer concern: "does the CI width gradient hold
-- after controlling for county population size?"
-- Method: stratified analysis — compare Q1 vs Q4 within the same
-- population band. If the gradient holds inside each band, population
-- cannot explain the effect.
-- A clean result shows each row going up Q1→Q4 regardless of pop_band.

WITH obs_with_strata AS (
    SELECT
        f.location_id,
        s.svi_overall,
        f.high_confidence_limit - f.low_confidence_limit AS ci_width,
        NTILE(4) OVER (ORDER BY s.svi_overall ASC) AS svi_quartile,
        CASE
            WHEN pop.total_population < 10000  THEN '1 — Under 10k'
            WHEN pop.total_population < 50000  THEN '2 — 10k to 50k'
            WHEN pop.total_population < 250000 THEN '3 — 50k to 250k'
            ELSE                                    '4 — Over 250k'
        END AS pop_band
    FROM analytics.fact_health_measure f
    JOIN analytics.dim_svi s ON f.location_id = s.location_id
    JOIN (
        SELECT DISTINCT ON (location_id)
            location_id, total_population
        FROM analytics.fact_health_measure
        WHERE total_population IS NOT NULL
        ORDER BY location_id, year DESC
    ) pop ON f.location_id = pop.location_id
    WHERE f.data_value_type_id = 'AgeAdjPrv'
      AND f.data_value IS NOT NULL
      AND f.low_confidence_limit IS NOT NULL
      AND f.high_confidence_limit IS NOT NULL
      AND s.svi_overall IS NOT NULL
)
SELECT
    pop_band,
    svi_quartile,
    COUNT(DISTINCT location_id)              AS county_count,
    COUNT(*)                                 AS observations,
    ROUND(AVG(ci_width)::numeric, 3)         AS avg_ci_width,
    ROUND(AVG(svi_overall)::numeric, 4)      AS avg_svi
FROM obs_with_strata
GROUP BY pop_band, svi_quartile
ORDER BY pop_band, svi_quartile;


-- =========================================
-- BONUS: Suppression detail from staging
-- =========================================
-- Unlike the fact table, stg_places_cleaned preserves the CDC
-- footnote columns that distinguish suppressed values (small sample)
-- from values that were simply never collected.
-- Run this if you want to separate the two types of missingness.

SELECT
    LPAD(locationid::text, 5, '0')      AS location_id,
    locationname                         AS location_name,
    stateabbr                            AS state_abbr,
    COUNT(*)                             AS total_rows,
    SUM(CASE WHEN data_value IS NULL
              AND data_value_footnote_symbol IS NOT NULL
              THEN 1 ELSE 0 END)         AS suppressed_count,
    SUM(CASE WHEN data_value IS NULL
              AND data_value_footnote_symbol IS NULL
              THEN 1 ELSE 0 END)         AS missing_no_footnote_count,
    SUM(CASE WHEN data_value IS NOT NULL
              THEN 1 ELSE 0 END)         AS present_count
FROM public.stg_places
WHERE stateabbr <> 'US'
  AND datavaluetypeid = 'AgeAdjPrv'
GROUP BY location_id, location_name, state_abbr
ORDER BY suppressed_count DESC
LIMIT 50;
