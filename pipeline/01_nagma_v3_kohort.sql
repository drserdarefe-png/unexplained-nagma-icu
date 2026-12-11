-- Step 1: creates nagma_v3_kohort
-- MIMIC-IV cohort: first ICU stay of adults, index blood gas (first ICU gas with bicarbonate below 22 mmol/L), electrolytes, albumin, exclusion steps (akis) and acid-base class (grup).
-- Statement as executed for the analysis, with deterministic tie-breaking added to ROW_NUMBER and LIMIT 1 orderings.

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` AS
WITH stays AS (
  SELECT subject_id, hadm_id, stay_id, icu_intime, icu_outtime, admission_age, gender,
    ROW_NUMBER() OVER (PARTITION BY subject_id ORDER BY icu_intime, stay_id) = 1 AS hasta_ilk_yb
  FROM `physionet-data.mimiciv_3_1_derived.icustay_detail`
),
gas AS (
  SELECT s.stay_id, s.hadm_id, b.charttime, b.specimen, b.ph, b.pco2,
         b.bicarbonate AS hco3_gas, b.sodium AS na_gas, b.potassium AS k_gas, b.chloride AS cl_gas, b.lactate AS lac_gas
  FROM stays s
  JOIN `physionet-data.mimiciv_3_1_derived.bg` b
    ON b.hadm_id = s.hadm_id AND b.charttime BETWEEN s.icu_intime AND s.icu_outtime
  WHERE b.ph BETWEEN 6.5 AND 8.0 AND b.pco2 BETWEEN 5 AND 200
),
chem AS (
  SELECT hadm_id, charttime, bicarbonate, sodium, potassium, chloride, albumin
  FROM `physionet-data.mimiciv_3_1_derived.chemistry`
),
gas_hco3 AS (
  SELECT g.*, COALESCE(g.hco3_gas, c.bicarbonate) AS hco3
  FROM gas g
  LEFT JOIN chem c ON c.hadm_id = g.hadm_id AND c.bicarbonate IS NOT NULL
   AND ABS(DATETIME_DIFF(c.charttime, g.charttime, MINUTE)) <= 120
  QUALIFY ROW_NUMBER() OVER (PARTITION BY g.stay_id, g.charttime
           ORDER BY ABS(DATETIME_DIFF(c.charttime, g.charttime, MINUTE)), TO_JSON_STRING(c), TO_JSON_STRING(g)) = 1
),
gstay AS (SELECT DISTINCT stay_id FROM gas),
idx AS (
  SELECT * FROM gas_hco3 WHERE hco3 > 0 AND hco3 < 22
  QUALIFY ROW_NUMBER() OVER (PARTITION BY stay_id ORDER BY charttime, TO_JSON_STRING(STRUCT(ph, pco2, hco3))) = 1
),
prior_normal AS (
  SELECT DISTINCT i.stay_id FROM idx i JOIN gas_hco3 g ON g.stay_id = i.stay_id
  WHERE g.charttime < i.charttime AND g.hco3 >= 22
),
lab_e AS (
  SELECT i.stay_id, c.sodium, c.chloride, c.potassium
  FROM idx i JOIN chem c ON c.hadm_id = i.hadm_id
   AND c.sodium IS NOT NULL AND c.chloride IS NOT NULL
   AND ABS(DATETIME_DIFF(c.charttime, i.charttime, MINUTE)) <= 120
  QUALIFY ROW_NUMBER() OVER (PARTITION BY i.stay_id ORDER BY ABS(DATETIME_DIFF(c.charttime, i.charttime, MINUTE)), TO_JSON_STRING(c)) = 1
),
lab_a AS (
  SELECT i.stay_id, c.albumin, ABS(DATETIME_DIFF(c.charttime, i.charttime, MINUTE)) AS alb_dk
  FROM idx i JOIN chem c ON c.hadm_id = i.hadm_id AND c.albumin IS NOT NULL
   AND ABS(DATETIME_DIFF(c.charttime, i.charttime, MINUTE)) <= 4320
  QUALIFY ROW_NUMBER() OVER (PARTITION BY i.stay_id ORDER BY ABS(DATETIME_DIFF(c.charttime, i.charttime, MINUTE)), TO_JSON_STRING(c)) = 1
),
lab_l AS (
  SELECT i.stay_id, b.lactate
  FROM idx i JOIN `physionet-data.mimiciv_3_1_derived.bg` b ON b.hadm_id = i.hadm_id
   AND b.lactate IS NOT NULL AND ABS(DATETIME_DIFF(b.charttime, i.charttime, MINUTE)) <= 120
  QUALIFY ROW_NUMBER() OVER (PARTITION BY i.stay_id ORDER BY ABS(DATETIME_DIFF(b.charttime, i.charttime, MINUTE)), TO_JSON_STRING(b)) = 1
),
esrd AS (
  SELECT DISTINCT hadm_id FROM `physionet-data.mimiciv_3_1_hosp.diagnoses_icd`
  WHERE (icd_version = 10 AND icd_code = 'N186') OR (icd_version = 9 AND icd_code = '5856')
),
rrt_pre AS (
  SELECT DISTINCT i.stay_id FROM idx i
  JOIN `physionet-data.mimiciv_3_1_derived.rrt` r ON r.stay_id = i.stay_id
  WHERE r.dialysis_present = 1 AND r.charttime <= i.charttime
),
c AS (
  SELECT s.*, (gs.stay_id IS NOT NULL) AS gaz_var,
    i.charttime AS index_time, i.specimen, i.ph, i.pco2, i.hco3,
    COALESCE(le.sodium, i.na_gas) AS na, COALESCE(le.potassium, i.k_gas) AS k,
    COALESCE(le.chloride, i.cl_gas) AS cl, la.albumin, la.alb_dk,
    COALESCE(i.lac_gas, ll.lactate) AS lactate,
    (e.hadm_id IS NOT NULL) AS esrd, (r.stay_id IS NOT NULL) AS rrt_before,
    (pn.stay_id IS NOT NULL) AS onceki_normal_gaz
  FROM stays s
  LEFT JOIN gstay gs USING (stay_id)
  LEFT JOIN idx i USING (stay_id)
  LEFT JOIN prior_normal pn USING (stay_id)
  LEFT JOIN lab_e le USING (stay_id)
  LEFT JOIN lab_a la USING (stay_id)
  LEFT JOIN lab_l ll USING (stay_id)
  LEFT JOIN esrd e ON e.hadm_id = s.hadm_id
  LEFT JOIN rrt_pre r ON r.stay_id = s.stay_id
),
f AS (
  SELECT c.*,
    CASE
      WHEN NOT hasta_ilk_yb THEN '1_tekrar_yb'
      WHEN NOT gaz_var THEN '2_gaz_yok'
      WHEN index_time IS NULL THEN '3_hco3_hep_22_ustu'
      WHEN esrd THEN '4_esrd'
      WHEN rrt_before THEN '5_onceki_rrt'
      WHEN na IS NULL OR cl IS NULL OR k IS NULL THEN '6_elektrolit_yok'
      WHEN ph > 7.45 AND pco2 < 35 THEN '7_solunumsal_alkaloz'
      WHEN albumin IS NULL THEN '8_albumin_yok'
      ELSE '9_analiz' END AS akis,
    na - cl - hco3 AS ag_ham,
    na - cl - hco3 + 2.5 * (4.5 - albumin) AS aag
  FROM c
)
SELECT f.*,
  CASE WHEN aag IS NULL THEN NULL
       WHEN aag > 12 AND (aag - 12) / (24 - hco3) < 0.8 THEN 'yagma_esl_nagma'
       WHEN aag > 12 THEN 'saf_yagma'
       WHEN aag < 8 THEN 'lagma' ELSE 'saf_nagma' END AS grup,
  (onceki_normal_gaz AND index_time >= DATETIME_ADD(icu_intime, INTERVAL 72 HOUR)) AS yb_gelisen
FROM f;
