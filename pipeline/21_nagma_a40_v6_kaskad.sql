-- Step 21: creates nagma_a40_v6_kaskad
-- Sensitivity analysis with albumin reference 4.0 g/dL: same statement as nagma_v6_kaskad.
-- Statement as executed for the analysis, with deterministic tie-breaking added to ROW_NUMBER and LIMIT 1 orderings.

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v6_kaskad` AS
WITH mv AS (
  SELECT m.* REPLACE (CASE WHEN k.aag-1.25 < 8 THEN 'lagma' WHEN k.aag-1.25 <= 12 THEN 'saf_nagma' WHEN SAFE_DIVIDE(k.aag-1.25-12, 24-k.hco3) < 0.8 THEN 'yagma_esl_nagma' ELSE 'saf_yagma' END AS grup), k.hadm_id, k.subject_id, k.index_time, k.icu_intime, k.k, k.cl, k.na, k.hco3, k.ph, k.pco2, k.albumin, k.aag - 1.25 AS aag, k.admission_age yas
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_model_veri` m
  JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` k USING (stay_id)
  WHERE CASE WHEN k.aag-1.25 < 8 THEN 'lagma' WHEN k.aag-1.25 <= 12 THEN 'saf_nagma' WHEN SAFE_DIVIDE(k.aag-1.25-12, 24-k.hco3) < 0.8 THEN 'yagma_esl_nagma' ELSE 'saf_yagma' END IN ('saf_nagma', 'yagma_esl_nagma')
),
m_apap AS (
  SELECT DISTINCT mv.stay_id FROM mv JOIN `physionet-data.mimiciv_3_1_hosp.emar` e ON e.hadm_id = mv.hadm_id
  WHERE REGEXP_CONTAINS(LOWER(e.medication), r'acetaminophen') AND LOWER(IFNULL(e.event_txt, '')) LIKE 'administered%'
    AND e.charttime BETWEEN DATETIME_SUB(mv.index_time, INTERVAL 72 HOUR) AND mv.index_time
),
m_pers AS (
  SELECT mv.stay_id, c.bicarbonate AS hco3_24_48
  FROM mv JOIN `physionet-data.mimiciv_3_1_derived.chemistry` c ON c.hadm_id = mv.hadm_id AND c.bicarbonate IS NOT NULL
   AND c.charttime BETWEEN DATETIME_ADD(mv.index_time, INTERVAL 24 HOUR) AND DATETIME_ADD(mv.index_time, INTERVAL 48 HOUR)
  QUALIFY ROW_NUMBER() OVER (PARTITION BY mv.stay_id ORDER BY c.charttime DESC, TO_JSON_STRING(c)) = 1
),
m_uph AS (
  SELECT mv.stay_id, l.valuenum AS idrar_ph
  FROM mv JOIN `physionet-data.mimiciv_3_1_hosp.labevents` l ON l.hadm_id = mv.hadm_id AND l.itemid = 51491 AND l.valuenum BETWEEN 4 AND 9
   AND ABS(DATETIME_DIFF(l.charttime, mv.index_time, HOUR)) <= 24
  QUALIFY ROW_NUMBER() OVER (PARTITION BY mv.stay_id ORDER BY ABS(DATETIME_DIFF(l.charttime, mv.index_time, MINUTE)), TO_JSON_STRING(l)) = 1
),
m AS (
  SELECT 'MIMIC' db, mv.stay_id, mv.grup, mv.f_dka, mv.d_aki, mv.c_uro, mv.b_ishal, mv.b_stoma_cerrahi, mv.b_laktuloz, mv.a_salin, mv.a_diger_klorur,
    mv.e_ilac, mv.d_kbh, mv.d_diger_bobrek, mv.f_posthipo, mv.ilk6saat, mv.dm_uzun, mv.laktat, mv.yas, mv.kadin,
    mv.k, mv.cl, mv.na, mv.hco3, mv.ph, mv.pco2, mv.albumin, mv.aag,
    a.admission_location AS gelis, i.first_careunit AS unite,
    REGEXP_CONTAINS(i.first_careunit, r'Surgical|SICU|CVICU|Trauma') AS cerrahi,
    REGEXP_CONTAINS(IFNULL(a.admission_location, ''), r'EMERGENCY') AS acilden,
    DATETIME_DIFF(mv.icu_intime, a.admittime, MINUTE) / 60 AS yb_oncesi_saat,
    (ap.stay_id IS NOT NULL) AS parasetamol, p.hco3_24_48, u.idrar_ph, a.hospital_expire_flag AS olum
  FROM mv
  JOIN `physionet-data.mimiciv_3_1_hosp.admissions` a ON a.hadm_id = mv.hadm_id
  JOIN `physionet-data.mimiciv_3_1_icu.icustays` i ON i.stay_id = mv.stay_id
  LEFT JOIN m_apap ap ON ap.stay_id = mv.stay_id
  LEFT JOIN m_pers p ON p.stay_id = mv.stay_id
  LEFT JOIN m_uph u ON u.stay_id = mv.stay_id
),
ev AS (
  SELECT m.* REPLACE (CASE WHEN k.aag-1.25 < 8 THEN 'lagma' WHEN k.aag-1.25 <= 12 THEN 'saf_nagma' WHEN SAFE_DIVIDE(k.aag-1.25-12, 24-k.hco3) < 0.8 THEN 'yagma_esl_nagma' ELSE 'saf_yagma' END AS grup), k.k, k.cl, k.na, k.hco3, k.ph, k.pco2, k.albumin, k.aag - 1.25 AS aag, k.yas
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_model_veri` m
  JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_kohort` k ON k.patientunitstayid = m.stay_id
  WHERE CASE WHEN k.aag-1.25 < 8 THEN 'lagma' WHEN k.aag-1.25 <= 12 THEN 'saf_nagma' WHEN SAFE_DIVIDE(k.aag-1.25-12, 24-k.hco3) < 0.8 THEN 'yagma_esl_nagma' ELSE 'saf_yagma' END IN ('saf_nagma', 'yagma_esl_nagma')
),
e_apap AS (
  SELECT DISTINCT ev.stay_id FROM ev JOIN `physionet-data.eicu_crd.medication` d ON d.patientunitstayid = ev.stay_id
  WHERE REGEXP_CONTAINS(LOWER(IFNULL(d.drugname, '')), r'acetaminophen|paracetamol|tylenol') AND d.drugstartoffset BETWEEN ev.index_t - 4320 AND ev.index_t
),
e_pers AS (
  SELECT ev.stay_id, l.labresult AS hco3_24_48
  FROM ev JOIN `physionet-data.eicu_crd.lab` l ON l.patientunitstayid = ev.stay_id AND l.labname = 'bicarbonate' AND l.labresult IS NOT NULL
   AND l.labresultoffset BETWEEN ev.index_t + 1440 AND ev.index_t + 2880
  QUALIFY ROW_NUMBER() OVER (PARTITION BY ev.stay_id ORDER BY l.labresultoffset DESC, TO_JSON_STRING(l)) = 1
),
e AS (
  SELECT 'eICU', ev.stay_id, ev.grup, ev.f_dka, ev.d_aki, ev.c_uro, ev.b_ishal, ev.b_stoma_cerrahi, ev.b_laktuloz, ev.a_salin, ev.a_diger_klorur,
    ev.e_ilac, ev.d_kbh, ev.d_diger_bobrek, ev.f_posthipo, ev.ilk6saat, ev.dm_uzun, ev.laktat, ev.yas, ev.kadin,
    ev.k, ev.cl, ev.na, ev.hco3, ev.ph, ev.pco2, ev.albumin, ev.aag,
    p.unitadmitsource, p.unittype,
    (REGEXP_CONTAINS(IFNULL(p.unitadmitsource, ''), r'Operating Room|Recovery Room|PACU') OR REGEXP_CONTAINS(IFNULL(p.unittype, ''), r'SICU|CSICU|CTICU')) ,
    REGEXP_CONTAINS(IFNULL(p.unitadmitsource, ''), r'Emergency'),
    -p.hospitaladmitoffset / 60,
    (ap.stay_id IS NOT NULL), ps.hco3_24_48, CAST(NULL AS FLOAT64),
    IF(p.hospitaldischargestatus = 'Expired', 1, IF(p.hospitaldischargestatus = 'Alive', 0, NULL))
  FROM ev
  JOIN `physionet-data.eicu_crd.patient` p ON p.patientunitstayid = ev.stay_id
  LEFT JOIN e_apap ap ON ap.stay_id = ev.stay_id
  LEFT JOIN e_pers ps ON ps.stay_id = ev.stay_id
),
u AS (SELECT * FROM m UNION ALL SELECT * FROM e)
SELECT u.*,
  CASE
    WHEN f_dka = 1 THEN '1_DKA'
    WHEN d_aki = 1 THEN '2_AKI'
    WHEN c_uro = 1 THEN '3_uriner_diversiyon'
    WHEN b_ishal = 1 OR b_stoma_cerrahi = 1 OR b_laktuloz = 1 THEN '4_GIS_kayip'
    WHEN a_salin = 1 OR a_diger_klorur = 1 THEN '5_klorur_yuku'
    WHEN e_ilac = 1 THEN '6_ilac'
    WHEN d_kbh = 1 OR d_diger_bobrek = 1 THEN '7_KBH_diger_bobrek'
    WHEN f_posthipo = 1 THEN '8_posthipokapni'
    ELSE '9_ACIKLANAMAYAN' END AS basamak,
  CASE WHEN k < 3.5 THEN 'hipoK' WHEN k > 5.0 THEN 'hiperK' ELSE 'normoK' END AS k_fenotip,
  CASE WHEN hco3_24_48 IS NULL THEN 'olcum_yok' WHEN hco3_24_48 < 22 THEN 'kalici' ELSE 'duzeldi' END AS kalicilik
FROM u;
