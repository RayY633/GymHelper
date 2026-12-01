# Training Load: Evidence and Product Decisions

Research reviewed on 30 November 2026. This feature concerns resistance-training
load monitoring, not a biomechanical model of force, joint torque, or work.

## Evidence

- [ACSM position stand, 2026](https://doi.org/10.1249/MSS.0000000000003897):
  resistance-training adaptations depend on the outcome and prescription. The
  review supports sufficient effort but does not establish an exact universal
  RIR threshold. It does not justify a single optimum or safe weekly dose for
  every person. Volume load alone is an incomplete description of training.
- [Pelland et al., 2026](https://pubmed.ncbi.nlm.nih.gov/41343037/): a
  meta-regression of 67 studies found positive dose-response relationships with
  diminishing returns. Direct and indirect muscle involvement matter; the
  fractional counting approach fit better than treating every tagged muscle
  identically. This app currently lacks primary/secondary muscle attribution,
  so its tagged-muscle counts must not be interpreted as fractional doses.
- [Robinson et al., 2024](https://pubmed.ncbi.nlm.nih.gov/38970765/): estimated
  proximity to failure was associated with hypertrophy in exploratory
  meta-regressions, with a different relationship for strength. Estimated RIR
  and study heterogeneity limit precise individual predictions.
- [Refalo et al., 2024](https://pubmed.ncbi.nlm.nih.gov/38393985/): an eight-week
  trial in 18 trained participants found similar quadriceps growth with failure
  and 1-2 RIR protocols; failure produced more acute neuromuscular fatigue.
  This is not proof that every exercise or person has the same response.
- [ECSS/ACSM consensus, Meeusen et al., 2013](https://pubmed.ncbi.nlm.nih.gov/23247672/):
  overtraining syndrome requires assessment of prolonged maladaptation and
  exclusion of other causes. No isolated load metric establishes the diagnosis.

## Implemented Definitions

1. A completed set has an actual end timestamp. Its local completion date
   determines the day, including sessions that are not yet fully complete.
2. Recorded external volume load is the sum of weight_kg multiplied by
   actual_reps for sets with both measurements. For identical sets, this is
   weight multiplied by reps multiplied by sets. Units are kg-repetitions,
   not joules. Unknown measurements are never inferred from planned targets.
   Zero external weight is valid for bodyweight exercise but does not quantify
   the body's contribution. Dumbbells should use their combined external load.
3. High-effort working sets are non-warmup sets with actual_reps greater than
   zero and recorded RIR from 0 through 3. This is a product-level operational
   proxy, not a validated effective-set equation or a claim that RIR above 3
   is ineffective. It does not account for relative intensity, technique, ROM,
   individual RIR estimation error, or all goal-specific adaptations.
4. Warmups, zero-rep attempts, and recorded sets above 3 RIR are displayed as
   other recorded sets. Working sets without enough effort information remain
   unknown. RIR may be known even when weight is missing; set and volume
   coverage can therefore differ.
5. Chart colors distinguish high-effort, other, and unknown-effort records.
   Weight/repetition coverage is always displayed. A zero recorded load with
   missing data is not evidence of zero real training. Long date ranges are
   grouped into at most 14 time buckets; tooltips identify each interval.
6. Each muscle tag receives the entire set; tags overlap and cannot be added
   to get the all-training total. Comparing tonnage across different exercises,
   machines, ranges of motion, or people is not a stimulus comparison.
7. The optional weekly high-effort set limit is set by the user independently
   for each muscle and for all training. With an N-day inclusive selected range,
   each curve point sums its date and the previous N-1 calendar days. The
   repository reads max(N-1, 6) preceding days for context, without adding that
   context to period volume or set totals. Weekly-limit comparisons always use
   seven-day windows, independently of the custom curve window. The summary
   compares the highest seven-day count with the personal weekly limit. For a
   seven-day selection, a dashed reference line and amber segments/points show
   where known counts exceed that limit; other window lengths omit this weekly
   line. These are not biological danger thresholds. Gray points
   identify windows containing unknown-effort sets, making the count a lower bound.
   The app never labels a person safe, optimally stimulated, or overtrained.
8. All-plans charts sum every matching completed set, including multiple plans
   on the same day. A selected plan and muscle filter the measurements together.
   Personal weekly thresholds remain combined-load limits, so single-plan charts
   omit the global threshold rather than suggesting their subtotal represents
   all training. Planned-date schedule counts are separate from actual
   completion-date set and volume counts.

## Data and Compatibility

SQLite schema version 6 adds nullable weight_kg, actual_reps, and rir fields
and an is_warmup flag. Older records keep unknown measurements. Limits are
local preferences and are not uploaded. Set measurements are included in the
existing session snapshot, and the Go API accepts and validates the optional
fields. API compatibility with old clients is preserved; deploy the updated
server before using measured-set uploads with a previously deployed server.

The in-app information dialog identifies the operational definitions and key
research. Persistent fatigue, pain, or declining performance call for a broader
recovery assessment rather than a diagnosis from the chart.
