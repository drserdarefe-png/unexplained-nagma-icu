-- Step 3: creates nagma_v3_dm_egfr
-- MIMIC-IV diabetes history, baseline and index creatinine.
-- Statement as executed for the analysis, with deterministic tie-breaking added to ROW_NUMBER and LIMIT 1 orderings.

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v3_dm_egfr` AS
WITH k AS (
  SELECT c.subject_id, c.hadm_id, c.stay_id, c.index_time, c.admission_age, c.gender, c.k AS kalium, c.lactate, c.grup, c.yb_gelisen
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` c WHERE c.akis = '9_analiz'),
adm AS (SELECT hadm_id, admittime FROM `physionet-data.mimiciv_3_1_hosp.admissions`),
dmdx AS (
  SELECT di.subject_id, di.hadm_id, a.admittime,
    MAX(IF(STARTS_WITH(di.icd_code,'250') OR STARTS_WITH(di.icd_code,'249') OR REGEXP_CONTAINS(di.icd_code, r'^E(08|09|10|11|13)'), 1, 0)) AS dm,
    MAX(IF(REGEXP_CONTAINS(di.icd_code, r'^(2504|2494)') OR REGEXP_CONTAINS(di.icd_code, r'^E(08|09|10|11|13)2'), 1, 0)) AS dm_bobrek,
    MAX(IF(REGEXP_CONTAINS(di.icd_code, r'^(2505|2506|2495|2496)') OR REGEXP_CONTAINS(di.icd_code, r'^E(08|09|10|11|13)[34]'), 1, 0)) AS dm_goz_noro,
    MAX(IF(di.icd_code IN ('Z794','V5867'), 1, 0)) AS insulin_uzun
  FROM `physionet-data.mimiciv_3_1_hosp.diagnoses_icd` di
  JOIN `physionet-data.mimiciv_3_1_hosp.admissions` a ON a.hadm_id = di.hadm_id
  WHERE di.subject_id IN (SELECT subject_id FROM k)
  GROUP BY 1,2,3
),
dm AS (
  SELECT k.stay_id,
    MAX(d.dm) AS dm, MAX(d.dm_bobrek) AS dm_bobrek, MAX(d.dm_goz_noro) AS dm_goz_noro, MAX(d.insulin_uzun) AS insulin_uzun,
    MIN(IF(d.dm = 1, d.admittime, NULL)) AS ilk_dm_yatis
  FROM k JOIN dmdx d ON d.subject_id = k.subject_id AND d.admittime <= k.index_time
  GROUP BY 1
),
baz AS (
  SELECT k.stay_id, ARRAY_AGG(le.valuenum IGNORE NULLS ORDER BY le.valuenum)[SAFE_OFFSET(DIV(COUNT(le.valuenum) - 1, 2))] AS bazal_kr, COUNT(*) AS bazal_n
  FROM k JOIN adm ON adm.hadm_id = k.hadm_id
  JOIN `physionet-data.mimiciv_3_1_hosp.labevents` le ON le.subject_id = k.subject_id AND le.itemid = 50912
   AND le.valuenum BETWEEN 0.2 AND 20
   AND le.charttime BETWEEN DATETIME_SUB(adm.admittime, INTERVAL 365 DAY) AND DATETIME_SUB(adm.admittime, INTERVAL 7 DAY)
  GROUP BY 1
),
g AS (
  SELECT k.stay_id, ch.glucose
  FROM k JOIN `physionet-data.mimiciv_3_1_derived.chemistry` ch ON ch.hadm_id = k.hadm_id AND ch.glucose IS NOT NULL
   AND ABS(DATETIME_DIFF(ch.charttime, k.index_time, MINUTE)) <= 120
  QUALIFY ROW_NUMBER() OVER (PARTITION BY k.stay_id ORDER BY ABS(DATETIME_DIFF(ch.charttime, k.index_time, MINUTE)), TO_JSON_STRING(ch)) = 1
),
cr AS (
  SELECT k.stay_id, ch.creatinine
  FROM k JOIN `physionet-data.mimiciv_3_1_derived.chemistry` ch ON ch.hadm_id = k.hadm_id AND ch.creatinine IS NOT NULL
   AND ABS(DATETIME_DIFF(ch.charttime, k.index_time, MINUTE)) <= 720
  QUALIFY ROW_NUMBER() OVER (PARTITION BY k.stay_id ORDER BY ABS(DATETIME_DIFF(ch.charttime, k.index_time, MINUTE)), TO_JSON_STRING(ch)) = 1
),
x AS (
  SELECT k.*, IFNULL(dm.dm,0) = 1 AS dm_var,
    (IFNULL(dm.dm,0) = 1 AND (dm.dm_bobrek = 1 OR dm.dm_goz_noro = 1 OR dm.insulin_uzun = 1
       OR DATETIME_DIFF(k.index_time, dm.ilk_dm_yatis, DAY) >= 365)) AS dm_uzun,
    baz.bazal_kr, baz.bazal_n, cr.creatinine AS indeks_kr, g.glucose,
    IF(k.gender = 'F', 0.7, 0.9) AS kappa, IF(k.gender = 'F', -0.241, -0.302) AS alfa
  FROM k LEFT JOIN dm USING (stay_id) LEFT JOIN baz USING (stay_id) LEFT JOIN g USING (stay_id) LEFT JOIN cr USING (stay_id)
)
SELECT x.* EXCEPT (kappa, alfa),
  CASE WHEN NOT dm_var THEN '0_DM_yok' WHEN dm_uzun THEN '2_DM_uzun_komplike' ELSE '1_DM_komplikasyonsuz' END AS dm_kat,
  142 * POW(LEAST(bazal_kr / kappa, 1), alfa) * POW(GREATEST(bazal_kr / kappa, 1), -1.200)
      * POW(0.9938, admission_age) * IF(gender = 'F', 1.012, 1) AS bazal_egfr
FROM x;
