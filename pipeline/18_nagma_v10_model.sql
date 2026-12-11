-- Step 18: creates nagma_v10_model
-- Model data set for unexplained patients with a severity score.
-- Statement as executed for the analysis, with deterministic tie-breaking added to ROW_NUMBER and LIMIT 1 orderings.

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` AS
WITH b AS (
 SELECT IF(db='eICU',1.0,0.0) eicu, CAST(olum AS INT64) olum, aag, CAST(yas AS FLOAT64) yas, siddet_z, sbe, CAST(vaso AS FLOAT64) vaso,
   COALESCE(lak, 1.9) lak_i, IF(lak IS NULL,1.0,0.0) lak_yok, lak, GREATEST(aag-12,0) h12
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` WHERE g IN ('1_acik_saf','2_acik_mikst') AND siddet_z IS NOT NULL)
SELECT *,
 (POW(GREATEST(aag-9.75,0),3) - POW(GREATEST(aag-15,0),3)*(19.5-9.75)/(19.5-15) + POW(GREATEST(aag-19.5,0),3)*(15-9.75)/(19.5-15))/POW(19.5-9.75,2) s1,
 (POW(GREATEST(aag-13.25,0),3) - POW(GREATEST(aag-15,0),3)*(19.5-13.25)/(19.5-15) + POW(GREATEST(aag-19.5,0),3)*(15-13.25)/(19.5-15))/POW(19.5-9.75,2) s2
FROM b;
