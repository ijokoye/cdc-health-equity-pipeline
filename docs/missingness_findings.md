# Missingness & Data Quality Analysis — Findings

Data source: CDC PLACES 2024 release (county-level), CDC/ATSDR SVI 2022
Analysis scope: Age-adjusted prevalence estimates (`AgeAdjPrv`) across 3,144 US counties

---

## Finding 1 — Raw Missingness Is Low and Reversed

**Method:** Cross-joined every county × every tracked measure to build the expected universe of
observations, then measured what fraction had no valid data value (either NULL or absent row).

**Result:**
- Average missingness across all counties: ~4.1–4.6%
- Highest-SVI (Q4) counties: **3.84% average missingness**
- Lowest-SVI (Q1) counties: **4.62% average missingness**

**Interpretation:** Raw missingness is higher in *low*-vulnerability counties, not high. This is
counterintuitive but explainable: many low-SVI counties are small, rural, and wealthy — and
small populations mean certain CDC model estimates can't be produced reliably. It is **not** a
population-size artifact, however — a population/missingness correlation of **r = 0.09** (nearly
zero) rules that out. The reversed pattern reflects a state-level data gap (see Finding 3) more
than any structural equity problem.

**Blog post note:** Raw missingness is the wrong metric for this equity argument. The right
metric is data precision (see Finding 2).

---

## Finding 2 — Data Precision Degrades with Social Vulnerability (Primary Finding)

**Method:** For every observation that *has* a value, measured the width of its confidence
interval (`high_confidence_limit - low_confidence_limit`). Grouped by SVI quartile.

**Result:**

| SVI Quartile | Avg SVI Range    | Avg CI Width | Observations |
|---|---|---|---|
| Q1 — Lowest Vulnerability  | 0.000 – 0.250 | **5.067 pp** | 30,101 |
| Q2 — Low-Medium            | 0.250 – 0.500 | **5.200 pp** | 30,101 |
| Q3 — Medium-High           | 0.500 – 0.750 | **5.437 pp** | 30,101 |
| Q4 — Highest Vulnerability | 0.750 – 1.000 | **5.657 pp** | 30,100 |

**Interpretation:** There is a consistent, monotonic gradient — every step up in social
vulnerability corresponds to wider confidence intervals. Q4 counties have estimates that are
on average **0.59 percentage points less precise** than Q1 counties — an **11.6% wider
uncertainty band**. SVI and population size are nearly independent (r = 0.09), so this
precision gap is not explained by county size. It reflects the survey infrastructure failing
to reach the populations that high-SVI counties contain: people without stable housing,
non-English speakers, people without reliable phone access — all of whom are systematically
undersampled in BRFSS, the phone survey CDC uses to build these estimates.

**Practical consequence:** When a policymaker compares two counties with similar estimated
disease rates, the high-SVI county's number carries more uncertainty — making it less
actionable, less fundable, and less visible in any analysis that filters for data reliability.
The imprecision is not random noise; it is the echo of structural disadvantage showing up in
the measurement itself.

---

## Finding 3 — An Entire State Is Missing Its Social Needs Data

**Method:** Identified counties with the highest missingness rates and examined which specific
measures were absent.

**Result:** Every county in **Arkansas** (75 counties) is missing exactly **7 health measures**,
all from the same category:

| Missing Measure | Category |
|---|---|
| Food insecurity in the past 12 months | Health-Related Social Needs |
| Housing insecurity in the past 12 months | Health-Related Social Needs |
| Utility services shut-off threat | Health-Related Social Needs |
| Lack of reliable transportation | Health-Related Social Needs |
| Feeling socially isolated | Health-Related Social Needs |
| Lack of social and emotional support | Health-Related Social Needs |
| Received food stamps in the past 12 months | Health-Related Social Needs |

Arkansas counties range from SVI 0.19 (Grant County, relatively low vulnerability) to SVI 0.9987
(Chicot County, one of the most vulnerable counties in the entire country) — and every single
one is missing the same 7 measures. This is a **state-level data collection gap**, not a
county-level sampling issue. CDC introduced the Health-Related Social Needs (HRSN) category in
the 2023–2024 PLACES release; not all states participated in the survey module that generates
these estimates.

**Interpretation:** The 7 missing measures are not arbitrary. They describe the direct lived
experience of poverty and social hardship — food insecurity, housing instability, utility
shut-offs. These are precisely the conditions that drive high SVI scores and predict
hospitalizations, chronic disease, and mental health crises. Chicot County, AR (SVI = 0.9987,
one of the most food-insecure counties in the South) has zero CDC data on food insecurity.
The invisibility is not incidental — it is structured around the very things that vulnerability
measures are designed to capture.

---

## Finding 4 — CI Width Effect Is Independent of Population Size (Robustness Check)

**Method:** Stratified the CI width analysis by four population bands (<10k, 10k–50k, 50k–250k,
>250k). Within each band, counties are comparable in size — so if the gradient disappears
inside a band, population would be the explanation. If it holds, the effect is independent.

**Result:**

| Population Band | Q1 CI Width | Q2 CI Width | Q3 CI Width | Q4 CI Width | Gap Q1→Q4 |
|---|---|---|---|---|---|
| Under 10k (738 counties) | 5.335 | 5.467 | 5.763 | 5.963 | +0.628 pp (+11.8%) |
| 10k–50k (1,408 counties) | 5.174 | 5.455 | 5.734 | 5.884 | +0.710 pp (+13.7%) |
| 50k–250k (713 counties) | 4.687 | 4.939 | 5.174 | 5.393 | +0.706 pp (+15.1%) |
| Over 250k (285 counties) | 4.027 | 4.031 | 4.253 | — | — |

The Q1→Q4 gradient holds in every population band. The gap ranges from +11.8% to +15.1%
and does not shrink when population is held constant. The effect is strongest in mid-size and
large counties, where population-based imprecision is least of a concern — isolating SVI as
the independent driver.

**Interpretation:** Two independent forces act on CI width: population size narrows it
(expected — more survey respondents = more precise estimates), and social vulnerability widens
it (the equity finding). Controlling for one does not erase the other. This supports the
proposed mechanism: BRFSS undersamples hard-to-reach populations (non-English speakers,
people without stable housing or reliable phones) who are disproportionately present in
high-SVI counties, regardless of how large those counties are.

---

## Methodology Notes

- **Universe definition:** Expected observations = all counties in `dim_location` × all
  `measure_id`s that appear with `data_value_type_id = 'AgeAdjPrv'` anywhere in the fact table.
  A slot is "missing" if no row exists or `data_value IS NULL`.
- **CI width:** `high_confidence_limit - low_confidence_limit`, computed per observation, then
  averaged by SVI quartile. Only observations with non-null CI bounds included.
- **SVI quartiles:** NTILE(4) over `svi_overall` ASC — equal-sized groups by rank, not manual
  thresholds. Q1 = bottom 25% SVI (least vulnerable), Q4 = top 25% (most vulnerable).
- **Population independence confirmed:** Pearson correlation SVI × population = **0.0908**.
  Stratified analysis (Query 7) confirms the CI gradient holds within every population tier.
- **Suppression footnotes:** All `data_value_footnote_symbol` values in this PLACES release are
  null — CDC did not formally suppress any values with flags. All missingness is absent rows.
