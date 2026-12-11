-- Step 20: creates nagma_v11_sivi
-- MIMIC-IV net fluid balance over the first 24 ICU hours.
-- Statement as executed for the analysis, with deterministic tie-breaking added to ROW_NUMBER and LIMIT 1 orderings.

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v11_sivi` AS
WITH k AS (
 SELECT v.stay_id, i.intime, m.kilo FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` v
 JOIN `physionet-data.mimiciv_3_1_icu.icustays` i USING (stay_id)
 LEFT JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v3_model_veri` m USING (stay_id) WHERE v.db='MIMIC'),
gir AS (SELECT k.stay_id, SUM(ie.amount) ml FROM k JOIN `physionet-data.mimiciv_3_1_icu.inputevents` ie ON ie.stay_id=k.stay_id
  AND LOWER(ie.amountuom)='ml' AND ie.starttime >= k.intime AND ie.starttime < DATETIME_ADD(k.intime, INTERVAL 24 HOUR) GROUP BY 1),
cik AS (SELECT k.stay_id, SUM(oe.value) ml FROM k JOIN `physionet-data.mimiciv_3_1_icu.outputevents` oe ON oe.stay_id=k.stay_id
  AND oe.charttime >= k.intime AND oe.charttime < DATETIME_ADD(k.intime, INTERVAL 24 HOUR) GROUP BY 1)
SELECT k.stay_id, k.kilo, gir.ml giren, cik.ml cikan, COALESCE(gir.ml,0)-COALESCE(cik.ml,0) net,
 SAFE_DIVIDE(COALESCE(gir.ml,0)-COALESCE(cik.ml,0), k.kilo) net_kg
FROM k LEFT JOIN gir USING (stay_id) LEFT JOIN cik USING (stay_id);
