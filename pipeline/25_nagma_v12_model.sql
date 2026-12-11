-- Step 25: creates nagma_v12_model
-- Model data set with hospital identifier for cluster-robust models.
-- Statement as executed for the analysis, with deterministic tie-breaking added to ROW_NUMBER and LIMIT 1 orderings.

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v12_model` AS
WITH b AS (
 SELECT v.db, v.stay_id, IF(v.db='eICU', k.hospitalid, 0) hastane, IF(v.db='eICU',1.0,0.0) eicu, CAST(v.olum AS INT64) olum, v.aag, CAST(v.yas AS FLOAT64) yas, v.siddet_z, v.sbe, CAST(v.vaso AS FLOAT64) vaso,
   COALESCE(v.lak, 1.9) lak_i, IF(v.lak IS NULL,1.0,0.0) lak_yok, v.lak, GREATEST(v.aag-12,0) h12
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` v
 LEFT JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_kohort` k ON v.db='eICU' AND k.patientunitstayid=v.stay_id
 WHERE v.g IN ('1_acik_saf','2_acik_mikst') AND v.siddet_z IS NOT NULL)
SELECT *,
 (POW(GREATEST(aag-9.75,0),3) - POW(GREATEST(aag-15,0),3)*(19.5-9.75)/(19.5-15) + POW(GREATEST(aag-19.5,0),3)*(15-9.75)/(19.5-15))/POW(19.5-9.75,2) s1,
 (POW(GREATEST(aag-13.25,0),3) - POW(GREATEST(aag-15,0),3)*(19.5-13.25)/(19.5-15) + POW(GREATEST(aag-19.5,0),3)*(15-13.25)/(19.5-15))/POW(19.5-9.75,2) s2
FROM b;
