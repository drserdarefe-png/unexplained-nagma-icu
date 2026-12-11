-- Step 17: creates nagma_v10_veri
-- nagma_v9_analiz plus age, perioperative subgroup, 48 h death and ICU discharge.
-- Statement as executed for the analysis, with deterministic tie-breaking added to ROW_NUMBER and LIMIT 1 orderings.

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` AS
WITH mk AS (
  SELECT k.stay_id, k.index_time, k.icu_outtime, a.deathtime FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` k
  JOIN `physionet-data.mimiciv_3_1_hosp.admissions` a USING (hadm_id)),
ek AS (
  SELECT k.patientunitstayid stay_id, k.index_t, p.unitdischargeoffset, p.unitdischargestatus, p.hospitaldischargeoffset, p.hospitaldischargestatus
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_kohort` k JOIN `physionet-data.eicu_crd.patient` p USING (patientunitstayid)),
t AS (
  SELECT 'MIMIC' db, stay_id,
    IF(deathtime IS NOT NULL AND deathtime < DATETIME_ADD(index_time, INTERVAL 48 HOUR), 1, 0) olum48,
    IF(icu_outtime < DATETIME_ADD(index_time, INTERVAL 48 HOUR), 1, 0) cikis48,
    DATETIME_DIFF(icu_outtime, index_time, MINUTE) / 60 yb_kalan_sa FROM mk
  UNION ALL
  SELECT 'eICU', stay_id,
    IF(hospitaldischargestatus = 'Expired' AND hospitaldischargeoffset < index_t + 2880, 1, 0),
    IF(unitdischargeoffset < index_t + 2880, 1, 0), (unitdischargeoffset - index_t) / 60 FROM ek)
SELECT v.*, e.yas, f.periop_cl4, f.periop_alt, t.olum48 AS olum48_, t.cikis48, t.yb_kalan_sa, f.kr_max72
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v9_analiz` v
JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v7_ek` e USING (db, stay_id)
JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v8_fenotip` f USING (db, stay_id)
LEFT JOIN t USING (db, stay_id);
