-- Step 16: creates nagma_v9_analiz
-- Analysis groups with standard base excess, Fencl-Stewart components, severity, vasopressors and urinary measurements.
-- Statement as executed for the analysis, with deterministic tie-breaking added to ROW_NUMBER and LIMIT 1 orderings.

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v9_analiz` AS
WITH f AS (
  SELECT f.*, e.albumin, e.pco2, e.ph AS ph_idx, e.laktat AS lak, e.k AS kk,
    CASE WHEN f.basamak7 = '11_ayirt_edilemeyen' AND f.grup = 'saf_nagma' THEN '1_acik_saf'
         WHEN f.basamak7 = '11_ayirt_edilemeyen' THEN '2_acik_mikst'
         WHEN f.basamak7 = '10_periop' THEN '3_ameliyat'
         WHEN f.basamak7 = '01_aki' THEN '4_aki'
         WHEN f.basamak7 = '05_klorur' THEN '5_kayitli_klorur'
         WHEN f.basamak7 = '04_gis' THEN '6_gis' END AS g
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v8_fenotip` f
  JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v7_ek` e USING (db, stay_id)
),
mk AS (
  SELECT k.stay_id, k.hadm_id, k.index_time, k.icu_outtime, a.deathtime
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` k
  JOIN `physionet-data.mimiciv_3_1_hosp.admissions` a USING (hadm_id)
  WHERE k.stay_id IN (SELECT stay_id FROM f WHERE db = 'MIMIC')
),
m_vaso AS (
  SELECT mk.stay_id, 1 vaso FROM mk JOIN `physionet-data.mimiciv_3_1_derived.vasoactive_agent` v ON v.stay_id = mk.stay_id
   AND COALESCE(v.norepinephrine, v.epinephrine, v.vasopressin, v.phenylephrine, v.dopamine) IS NOT NULL
   AND v.starttime <= DATETIME_ADD(mk.index_time, INTERVAL 6 HOUR) AND v.endtime >= DATETIME_SUB(mk.index_time, INTERVAL 6 HOUR)
  GROUP BY 1
),
m_urin AS (
  SELECT mk.stay_id,
    MAX(IF(l.itemid IN (51100, 52047), 1, 0)) u_na, MAX(IF(l.itemid IN (51097, 52046), 1, 0)) u_k,
    MAX(IF(l.itemid = 51078, 1, 0)) u_cl, MAX(IF(l.itemid IN (51093, 52044), 1, 0)) u_osm,
    MAX(IF(l.itemid = 51104, 1, 0)) u_ure, MAX(IF(l.itemid IN (51491, 52045), 1, 0)) u_ph
  FROM mk JOIN `physionet-data.mimiciv_3_1_hosp.labevents` l ON l.hadm_id = mk.hadm_id
   AND l.itemid IN (51100, 52047, 51097, 52046, 51078, 51093, 52044, 51104, 51491, 52045) AND l.valuenum IS NOT NULL
   AND l.charttime BETWEEN DATETIME_SUB(mk.index_time, INTERVAL 24 HOUR) AND DATETIME_ADD(mk.index_time, INTERVAL 72 HOUR)
  GROUP BY 1
),
m_son AS (
  SELECT mk.stay_id,
    IF(mk.deathtime IS NOT NULL AND mk.deathtime < DATETIME_ADD(mk.index_time, INTERVAL 48 HOUR), 1, 0) olum48,
    IF(mk.icu_outtime < DATETIME_ADD(mk.index_time, INTERVAL 24 HOUR), 1, 0) yb_cikis24,
    m_vaso.vaso, m_urin.* EXCEPT (stay_id)
  FROM mk LEFT JOIN m_vaso USING (stay_id) LEFT JOIN m_urin USING (stay_id)
),
ek AS (
  SELECT k.patientunitstayid stay_id, k.index_t, p.unitdischargeoffset, p.hospitaldischargeoffset, p.hospitaldischargestatus
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_kohort` k
  JOIN `physionet-data.eicu_crd.patient` p USING (patientunitstayid)
  WHERE k.patientunitstayid IN (SELECT stay_id FROM f WHERE db = 'eICU')
),
e_vaso AS (
  SELECT ek.stay_id, 1 vaso FROM ek JOIN `physionet-data.eicu_crd.infusiondrug` i ON i.patientunitstayid = ek.stay_id
   AND REGEXP_CONTAINS(LOWER(i.drugname), r'norepi|levophed|epinephrine|vasopressin|phenylephrine|neosynephrine|dopamine')
   AND i.infusionoffset BETWEEN ek.index_t - 360 AND ek.index_t + 360
  GROUP BY 1
),
e_urin AS (
  SELECT ek.stay_id, MAX(IF(l.labname = 'urinary sodium', 1, 0)) u_na, MAX(IF(l.labname = 'urinary osmolality', 1, 0)) u_osm
  FROM ek JOIN `physionet-data.eicu_crd.lab` l ON l.patientunitstayid = ek.stay_id
   AND l.labname IN ('urinary sodium', 'urinary osmolality') AND l.labresult IS NOT NULL
   AND l.labresultoffset BETWEEN ek.index_t - 1440 AND ek.index_t + 4320
  GROUP BY 1
),
e_son AS (
  SELECT ek.stay_id,
    IF(ek.hospitaldischargestatus = 'Expired' AND ek.hospitaldischargeoffset < ek.index_t + 2880, 1, 0) olum48,
    IF(ek.unitdischargeoffset < ek.index_t + 1440, 1, 0) yb_cikis24,
    e_vaso.vaso, e_urin.u_na, CAST(NULL AS INT64) u_k, CAST(NULL AS INT64) u_cl, e_urin.u_osm,
    CAST(NULL AS INT64) u_ure, CAST(NULL AS INT64) u_ph
  FROM ek LEFT JOIN e_vaso USING (stay_id) LEFT JOIN e_urin USING (stay_id)
),
son AS (
  SELECT 'MIMIC' db, * FROM m_son UNION ALL SELECT 'eICU' db, * FROM e_son
)
SELECT f.db, f.stay_id, f.g, f.grup, f.olum, f.seyir, f.ilk6saat,
  f.ph_idx ph, f.hco3, f.pco2, f.na, f.cl, f.kk AS k, f.albumin, f.lak, f.aag, f.kr0,
  0.9287 * (f.hco3 - 24.4 + 14.83 * (f.ph_idx - 7.4)) AS sbe,
  f.na - f.cl - 38 AS be_nacl,
  0.25 * (42 - 10 * f.albumin) AS be_alb,
  1 - COALESCE(f.lak, 1) AS be_lak,
  0.9287 * (f.hco3 - 24.4 + 14.83 * (f.ph_idx - 7.4)) - ((f.na - f.cl - 38) + 0.25 * (42 - 10 * f.albumin) + (1 - COALESCE(f.lak, 1))) AS be_ua,
  f.na2, f.cl2, f.hco32,
  f.na2 - f.cl2 - f.hco32 + 2.5 * (4.5 - f.albumin) AS aag2,
  p.siddet, p.siddet_z,
  COALESCE(s.vaso, 0) vaso, s.olum48, s.yb_cikis24,
  s.u_na, s.u_k, s.u_cl, s.u_osm, s.u_ure, s.u_ph
FROM f
LEFT JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v5_prognoz` p USING (db, stay_id)
LEFT JOIN son s USING (db, stay_id)
WHERE f.g IS NOT NULL;
