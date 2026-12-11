-- v12-01: Albümin referansı 4,0 g/dL (AAG = AG + 2,5 x (4,0 - albümin); AG eşikleri 12 ve 8, delta referansı 12 değişmeden).
-- v6 -> v8 neden kaskadı aynen yeniden çalıştırıldı; tablolar nagma_a40_ önekiyle. Önceki AAG (post-YAGMA) hesapları da 4,0 ile.
-- Not: AG eşiklerini 10,75 / 6,75 yapan ikinci senaryo 4,5 sınıflamasını matematiksel olarak aynen üretir (AAG tüm hastalarda sabit 1,25 kayar); ayrıca çalıştırılmadı.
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
  QUALIFY ROW_NUMBER() OVER (PARTITION BY mv.stay_id ORDER BY c.charttime DESC) = 1
),
m_uph AS (
  SELECT mv.stay_id, l.valuenum AS idrar_ph
  FROM mv JOIN `physionet-data.mimiciv_3_1_hosp.labevents` l ON l.hadm_id = mv.hadm_id AND l.itemid = 51491 AND l.valuenum BETWEEN 4 AND 9
   AND ABS(DATETIME_DIFF(l.charttime, mv.index_time, HOUR)) <= 24
  QUALIFY ROW_NUMBER() OVER (PARTITION BY mv.stay_id ORDER BY ABS(DATETIME_DIFF(l.charttime, mv.index_time, MINUTE))) = 1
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
  QUALIFY ROW_NUMBER() OVER (PARTITION BY ev.stay_id ORDER BY l.labresultoffset DESC) = 1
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

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v6_kaskad2` AS
WITH ms AS (
  SELECT k.stay_id, s.curr_service
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` k
  JOIN `physionet-data.mimiciv_3_1_hosp.services` s ON s.hadm_id = k.hadm_id AND s.transfertime <= DATETIME_ADD(k.icu_intime, INTERVAL 1 HOUR)
  QUALIFY ROW_NUMBER() OVER (PARTITION BY k.stay_id ORDER BY s.transfertime DESC) = 1
)
SELECT c.*, ms.curr_service,
  CASE WHEN c.db = 'MIMIC' THEN IFNULL(ms.curr_service, '') IN ('CSURG','VSURG','TSURG','SURG','NSURG','ORTHO','PSURG','TRAUM','GU','ENT','GYN')
       ELSE REGEXP_CONTAINS(IFNULL(c.gelis, ''), r'Operating Room|Recovery Room|PACU') END AS periop,
  CASE WHEN c.basamak != '9_ACIKLANAMAYAN' THEN NULL
       WHEN c.ilk6saat = 1 AND (CASE WHEN c.db = 'MIMIC' THEN IFNULL(ms.curr_service, '') IN ('CSURG','VSURG','TSURG','SURG','NSURG','ORTHO','PSURG','TRAUM','GU','ENT','GYN')
                                    ELSE REGEXP_CONTAINS(IFNULL(c.gelis, ''), r'Operating Room|Recovery Room|PACU') END) THEN 'R1_erken_perioperatif'
       WHEN c.ilk6saat = 1 THEN 'R2_erken_operasyon_disi'
       ELSE 'R3_YB_de_gec' END AS alt_grup
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v6_kaskad` c
LEFT JOIN ms ON c.db = 'MIMIC' AND ms.stay_id = c.stay_id;

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_ek` AS
WITH b AS (
  SELECT c.*, k.hadm_id, k.index_time, k.icu_intime FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v6_kaskad2` c
  JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` k USING (stay_id) WHERE c.db = 'MIMIC'
),
m_ch AS (
  SELECT b.stay_id,
    MAX(IF(ch.charttime < DATETIME_SUB(b.index_time, INTERVAL 1 HOUR) AND ch.bicarbonate < 22
           AND ch.sodium - ch.chloride - ch.bicarbonate + 2.5 * (4.0 - b.albumin) > 12, 1, 0)) AS onceki_yagma
  FROM b JOIN `physionet-data.mimiciv_3_1_derived.chemistry` ch ON ch.hadm_id = b.hadm_id
   AND ch.charttime BETWEEN DATETIME_SUB(b.index_time, INTERVAL 72 HOUR) AND b.index_time
   AND ch.sodium IS NOT NULL AND ch.chloride IS NOT NULL AND ch.bicarbonate IS NOT NULL
  GROUP BY 1
),
m_lac AS (
  SELECT b.stay_id, MAX(IF(g.lactate > 4, 1, 0)) AS onceki_laktat4
  FROM b JOIN `physionet-data.mimiciv_3_1_derived.bg` g ON g.hadm_id = b.hadm_id AND g.lactate IS NOT NULL
   AND g.charttime BETWEEN DATETIME_SUB(b.index_time, INTERVAL 72 HOUR) AND DATETIME_SUB(b.index_time, INTERVAL 1 HOUR)
  GROUP BY 1
),
m_kd AS (
  SELECT b.stay_id, MAX(IF(kd.aki_stage >= 1, 1, 0)) AS aki_evre1, MAX(IF(kd.aki_stage_uo >= 1, 1, 0)) AS oliguri
  FROM b JOIN `physionet-data.mimiciv_3_1_derived.kdigo_stages` kd ON kd.stay_id = b.stay_id
   AND kd.charttime BETWEEN DATETIME_SUB(b.index_time, INTERVAL 48 HOUR) AND b.index_time
  GROUP BY 1
),
m_pre AS (
  SELECT b.stay_id, ch.sodium AS na0, ch.chloride AS cl0, ch.bicarbonate AS hco30
  FROM b JOIN `physionet-data.mimiciv_3_1_derived.chemistry` ch ON ch.hadm_id = b.hadm_id
   AND ch.sodium IS NOT NULL AND ch.chloride IS NOT NULL AND ch.bicarbonate IS NOT NULL
   AND ch.charttime BETWEEN DATETIME_SUB(b.icu_intime, INTERVAL 72 HOUR) AND DATETIME_SUB(b.icu_intime, INTERVAL 1 HOUR)
  QUALIFY ROW_NUMBER() OVER (PARTITION BY b.stay_id ORDER BY ch.charttime DESC) = 1
),
mm AS (
  SELECT b.db, b.stay_id, IFNULL(ch.onceki_yagma, 0) onceki_yagma, IFNULL(l.onceki_laktat4, 0) onceki_laktat4,
    IFNULL(kd.aki_evre1, 0) aki_evre1, IFNULL(kd.oliguri, 0) oliguri, p.na0, p.cl0, p.hco30
  FROM b LEFT JOIN m_ch ch USING (stay_id) LEFT JOIN m_lac l USING (stay_id) LEFT JOIN m_kd kd USING (stay_id) LEFT JOIN m_pre p USING (stay_id)
),
eb AS (
  SELECT c.*, k.index_t FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v6_kaskad2` c
  JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_kohort` k ON k.patientunitstayid = c.stay_id WHERE c.db = 'eICU'
),
el AS (
  SELECT l.patientunitstayid, l.labresultoffset t, l.labname, l.labresult v FROM `physionet-data.eicu_crd.lab` l
  JOIN eb ON eb.stay_id = l.patientunitstayid
  WHERE l.labname IN ('sodium', 'chloride', 'bicarbonate', 'lactate', 'creatinine') AND l.labresult IS NOT NULL
    AND l.labresultoffset BETWEEN LEAST(eb.index_t - 10080, -4320) AND eb.index_t
),
e_trip AS (
  SELECT eb.stay_id, s.t, s.v na, c.v cl, h.v hco3
  FROM eb JOIN el s ON s.patientunitstayid = eb.stay_id AND s.labname = 'sodium'
  JOIN el c ON c.patientunitstayid = eb.stay_id AND c.labname = 'chloride' AND c.t = s.t
  JOIN el h ON h.patientunitstayid = eb.stay_id AND h.labname = 'bicarbonate' AND h.t = s.t
),
e_ch AS (
  SELECT eb.stay_id, MAX(IF(tr.t BETWEEN eb.index_t - 4320 AND eb.index_t - 60 AND tr.hco3 < 22
                            AND tr.na - tr.cl - tr.hco3 + 2.5 * (4.0 - eb.albumin) > 12, 1, 0)) onceki_yagma
  FROM eb JOIN e_trip tr USING (stay_id) GROUP BY 1
),
e_lac AS (
  SELECT eb.stay_id, MAX(IF(el.v > 4, 1, 0)) onceki_laktat4 FROM eb JOIN el ON el.patientunitstayid = eb.stay_id
   AND el.labname = 'lactate' AND el.t BETWEEN eb.index_t - 4320 AND eb.index_t - 60 GROUP BY 1
),
e_kr AS (
  SELECT eb.stay_id,
    MAX(IF(el.t >= eb.index_t - 2880, el.v, NULL)) kr_max48, MIN(IF(el.t >= eb.index_t - 2880, el.v, NULL)) kr_min48, MIN(el.v) kr_min7g
  FROM eb JOIN el ON el.patientunitstayid = eb.stay_id AND el.labname = 'creatinine' GROUP BY 1
),
e_pre AS (
  SELECT eb.stay_id, tr.na na0, tr.cl cl0, tr.hco3 hco30 FROM eb JOIN e_trip tr USING (stay_id)
  WHERE tr.t BETWEEN -4320 AND -60
  QUALIFY ROW_NUMBER() OVER (PARTITION BY eb.stay_id ORDER BY tr.t DESC) = 1
),
ee AS (
  SELECT eb.db, eb.stay_id, IFNULL(ch.onceki_yagma, 0), IFNULL(l.onceki_laktat4, 0),
    IF(kr.kr_max48 - kr.kr_min48 >= 0.3 OR kr.kr_max48 >= 1.5 * kr.kr_min7g, 1, 0), 0, p.na0, p.cl0, p.hco30
  FROM eb LEFT JOIN e_ch ch USING (stay_id) LEFT JOIN e_lac l USING (stay_id) LEFT JOIN e_kr kr USING (stay_id) LEFT JOIN e_pre p USING (stay_id)
)
SELECT c.*, x.onceki_yagma, x.onceki_laktat4, x.aki_evre1, x.oliguri, x.na0 AS na0_v7, x.cl0 AS cl0_v7, x.hco30 AS hco30_v7
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v6_kaskad2` c
JOIN (SELECT * FROM mm UNION ALL SELECT * FROM ee) x USING (db, stay_id);

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_prior` AS
WITH b AS (
  SELECT c.stay_id, c.albumin, k.hadm_id, k.index_time FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_ek` c
  JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` k USING (stay_id) WHERE c.db = 'MIMIC'),
m AS (
  SELECT 'MIMIC' db, b.stay_id,
    MAX(IF(ch.bicarbonate < 22, ch.sodium - ch.chloride - ch.bicarbonate + 2.5 * (4.0 - b.albumin), NULL)) max_onceki_aag
  FROM b JOIN `physionet-data.mimiciv_3_1_derived.chemistry` ch ON ch.hadm_id = b.hadm_id
   AND ch.charttime BETWEEN DATETIME_SUB(b.index_time, INTERVAL 72 HOUR) AND DATETIME_SUB(b.index_time, INTERVAL 1 HOUR)
   AND ch.sodium IS NOT NULL AND ch.chloride IS NOT NULL AND ch.bicarbonate IS NOT NULL
  GROUP BY 2),
mlac AS (
  SELECT b.stay_id, MAX(g.lactate) max_onceki_lak
  FROM b JOIN `physionet-data.mimiciv_3_1_derived.bg` g ON g.hadm_id = b.hadm_id AND g.lactate IS NOT NULL
   AND g.charttime BETWEEN DATETIME_SUB(b.index_time, INTERVAL 72 HOUR) AND DATETIME_SUB(b.index_time, INTERVAL 1 HOUR)
  GROUP BY 1),
eb AS (
  SELECT c.stay_id, c.albumin, k.index_t FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_ek` c
  JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_kohort` k ON k.patientunitstayid = c.stay_id WHERE c.db = 'eICU'),
el AS (
  SELECT l.patientunitstayid, l.labresultoffset t, l.labname, l.labresult v FROM `physionet-data.eicu_crd.lab` l
  JOIN eb ON eb.stay_id = l.patientunitstayid
  WHERE l.labname IN ('sodium','chloride','bicarbonate','lactate') AND l.labresult IS NOT NULL
    AND l.labresultoffset BETWEEN eb.index_t - 4320 AND eb.index_t - 60),
e AS (
  SELECT 'eICU' db, eb.stay_id,
    MAX(IF(h.v < 22, s.v - c.v - h.v + 2.5 * (4.0 - eb.albumin), NULL)) max_onceki_aag
  FROM eb JOIN el s ON s.patientunitstayid = eb.stay_id AND s.labname = 'sodium'
  JOIN el c ON c.patientunitstayid = eb.stay_id AND c.labname = 'chloride' AND c.t = s.t
  JOIN el h ON h.patientunitstayid = eb.stay_id AND h.labname = 'bicarbonate' AND h.t = s.t
  GROUP BY 2),
elac AS (SELECT patientunitstayid stay_id, MAX(v) max_onceki_lak FROM el WHERE labname = 'lactate' GROUP BY 1)
SELECT m.db, m.stay_id, m.max_onceki_aag, mlac.max_onceki_lak FROM m LEFT JOIN mlac USING (stay_id)
UNION ALL
SELECT 'MIMIC', mlac.stay_id, NULL, mlac.max_onceki_lak FROM mlac WHERE stay_id NOT IN (SELECT stay_id FROM m)
UNION ALL
SELECT e.db, e.stay_id, e.max_onceki_aag, elac.max_onceki_lak FROM e LEFT JOIN elac USING (stay_id)
UNION ALL
SELECT 'eICU', elac.stay_id, NULL, elac.max_onceki_lak FROM elac WHERE stay_id NOT IN (SELECT stay_id FROM e);

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_flag` AS
SELECT e.db, e.stay_id, e.grup, e.periop, e.kalicilik, e.k_fenotip, e.idrar_ph, e.olum, e.na, e.cl, e.hco3, e.aag, e.laktat,
  e.na0_v7 na0, e.cl0_v7 cl0, e.hco30_v7 hco30, p.max_onceki_aag, p.max_onceki_lak,
  IF(e.b_ishal=1 OR e.b_stoma_cerrahi=1 OR e.b_laktuloz=1,1,0) gis,
  IF(e.d_kbh=1 OR e.d_diger_bobrek=1,1,0) kbh,
  e.f_posthipo ph,
  IF(e.a_salin=1 OR e.a_diger_klorur=1,1,0) cl_kayit,
  e.f_dka dka,
  IF(e.d_aki=1 OR e.aki_evre1=1 OR e.oliguri=1,1,0) aki,
  e.e_ilac ilac, e.c_uro uro,
  IF((p.max_onceki_aag > 12 AND p.max_onceki_aag - e.aag >= 4) OR (p.max_onceki_lak > 4 AND e.laktat IS NOT NULL AND e.laktat <= p.max_onceki_lak - 2), 1, 0) post_yagma
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_ek` e
LEFT JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_prior` p USING (db, stay_id);

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_kaskad` AS
SELECT f.*,
  CASE WHEN aki=1 THEN '01_aki' WHEN post_yagma=1 THEN '02_post_yagma' WHEN kbh=1 THEN '03_kbh' WHEN gis=1 THEN '04_gis'
       WHEN cl_kayit=1 THEN '05_klorur' WHEN ph=1 THEN '06_posthipo' WHEN dka=1 THEN '07_dka' WHEN ilac=1 THEN '08_ilac'
       WHEN uro=1 THEN '09_uro' WHEN periop THEN '10_periop' ELSE '11_ayirt_edilemeyen' END basamak7,
  (periop AND cl0 IS NOT NULL AND cl - cl0 >= 4) periop_cl4,
  CASE WHEN hco30 IS NULL THEN 'C_yok' WHEN hco30 >= 22 THEN 'A_normal' ELSE 'B_dusuk' END onceki7
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_flag` f;

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v8_seyir` AS
WITH b AS (
  SELECT c.db, c.stay_id, k.hadm_id, k.index_time FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_kaskad` c
  JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` k USING (stay_id) WHERE c.db = 'MIMIC'
),
m_s AS (
  SELECT b.stay_id, ch.sodium na2, ch.chloride cl2, ch.bicarbonate hco32, ch.potassium k2
  FROM b JOIN `physionet-data.mimiciv_3_1_derived.chemistry` ch ON ch.hadm_id = b.hadm_id
   AND ch.bicarbonate IS NOT NULL AND ch.chloride IS NOT NULL AND ch.sodium IS NOT NULL
   AND ch.charttime BETWEEN DATETIME_ADD(b.index_time, INTERVAL 24 HOUR) AND DATETIME_ADD(b.index_time, INTERVAL 48 HOUR)
  QUALIFY ROW_NUMBER() OVER (PARTITION BY b.stay_id ORDER BY ch.charttime DESC) = 1
),
m_kr AS (
  SELECT b.stay_id,
    ARRAY_AGG(IF(ch.charttime <= b.index_time, ch.creatinine, NULL) IGNORE NULLS ORDER BY ch.charttime DESC LIMIT 1)[SAFE_OFFSET(0)] kr0,
    MAX(IF(ch.charttime > b.index_time, ch.creatinine, NULL)) kr_max72
  FROM b JOIN `physionet-data.mimiciv_3_1_derived.chemistry` ch ON ch.hadm_id = b.hadm_id AND ch.creatinine IS NOT NULL
   AND ch.charttime BETWEEN DATETIME_SUB(b.index_time, INTERVAL 24 HOUR) AND DATETIME_ADD(b.index_time, INTERVAL 72 HOUR)
  GROUP BY 1
),
eb AS (
  SELECT c.db, c.stay_id, k.index_t FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_kaskad` c
  JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_kohort` k ON k.patientunitstayid = c.stay_id WHERE c.db = 'eICU'
),
el AS (
  SELECT eb.stay_id, l.labresultoffset t, l.labname, l.labresult v FROM eb JOIN `physionet-data.eicu_crd.lab` l
   ON l.patientunitstayid = eb.stay_id AND l.labname IN ('sodium', 'chloride', 'bicarbonate', 'potassium', 'creatinine')
   AND l.labresult IS NOT NULL AND l.labresultoffset BETWEEN eb.index_t - 1440 AND eb.index_t + 4320
),
e_s AS (
  SELECT eb.stay_id, s.v na2, c.v cl2, h.v hco32, k.v k2
  FROM eb JOIN el h ON h.stay_id = eb.stay_id AND h.labname = 'bicarbonate' AND h.t BETWEEN eb.index_t + 1440 AND eb.index_t + 2880
  JOIN el c ON c.stay_id = eb.stay_id AND c.labname = 'chloride' AND c.t = h.t
  JOIN el s ON s.stay_id = eb.stay_id AND s.labname = 'sodium' AND s.t = h.t
  LEFT JOIN el k ON k.stay_id = eb.stay_id AND k.labname = 'potassium' AND k.t = h.t
  QUALIFY ROW_NUMBER() OVER (PARTITION BY eb.stay_id ORDER BY h.t DESC) = 1
),
e_kr AS (
  SELECT eb.stay_id,
    ARRAY_AGG(IF(el.t <= eb.index_t, el.v, NULL) IGNORE NULLS ORDER BY el.t DESC LIMIT 1)[SAFE_OFFSET(0)] kr0,
    MAX(IF(el.t > eb.index_t, el.v, NULL)) kr_max72
  FROM eb JOIN el ON el.stay_id = eb.stay_id AND el.labname = 'creatinine' GROUP BY 1
)
SELECT 'MIMIC' db, b.stay_id, s.na2, s.cl2, s.hco32, s.k2, kr.kr0, kr.kr_max72
FROM b LEFT JOIN m_s s USING (stay_id) LEFT JOIN m_kr kr USING (stay_id)
UNION ALL
SELECT 'eICU', eb.stay_id, s.na2, s.cl2, s.hco32, s.k2, kr.kr0, kr.kr_max72
FROM eb LEFT JOIN e_s s USING (stay_id) LEFT JOIN e_kr kr USING (stay_id);

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v8_fenotip` AS
SELECT c.*, e.k k0, e.ilk6saat, s.na2, s.cl2, s.hco32, s.k2, s.kr0, s.kr_max72,
  CASE WHEN s.hco32 IS NULL THEN 'P0_olcum_yok'
       WHEN s.hco32 >= 22 AND s.cl2 <= c.cl - 3 THEN 'P1_duzeldi_Cl_dustu'
       WHEN s.hco32 >= 22 THEN 'P2_duzeldi_Cl_dusmeden'
       WHEN s.kr0 IS NOT NULL AND (s.kr_max72 - s.kr0 >= 0.3 OR s.kr_max72 >= 1.5 * s.kr0) THEN 'P3_suruyor_sonradan_AKI'
       WHEN COALESCE(s.k2, e.k) > 5.0 THEN 'P4_suruyor_hiperK'
       WHEN COALESCE(s.k2, e.k) < 3.5 THEN 'P5_suruyor_hipoK'
       ELSE 'P6_suruyor_normoK' END AS seyir,
  CASE WHEN c.basamak7 = '10_periop' AND c.periop_cl4 THEN '10a_Cl_artisi_dogrulanan'
       WHEN c.basamak7 = '10_periop' AND c.cl0 IS NOT NULL THEN '10b_Cl_artmayan'
       WHEN c.basamak7 = '10_periop' THEN '10c_onceki_deger_yok' END AS periop_alt
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_kaskad` c
JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_ek` e USING (db, stay_id)
LEFT JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v8_seyir` s USING (db, stay_id);
-- v12-02: Hastane kümelenmesine dayanıklı (cluster-robust sandwich) standart hatalarla lojistik modeller. 10.12.2026
-- Küme: eICU'da hospitalid; MIMIC tek merkez olduğundan her hasta kendi kümesi. Küçük örneklem düzeltmesi G/(G-1) x (n-1)/(n-p).
-- Çıktı: katsayılar, model tabanlı SE, sağlam SE, sağlam kovaryans (düzleştirilmiş), log-olabilirlik.
CREATE TEMP FUNCTION logit_cr(y ARRAY<FLOAT64>, X ARRAY<STRUCT<v ARRAY<FLOAT64>>>, cl ARRAY<STRING>)
RETURNS STRUCT<beta ARRAY<FLOAT64>, se ARRAY<FLOAT64>, se_r ARRAY<FLOAT64>, cov_r ARRAY<FLOAT64>, ll FLOAT64, g INT64, conv BOOL>
LANGUAGE js AS r"""
  const n = y.length, p = X[0].v.length + 1;
  const row = i => [1].concat(X[i].v);
  function inv(A) {
    const m = A.length, M = A.map((r, i) => r.concat(Array.from({length: m}, (_, j) => (i === j ? 1 : 0))));
    for (let c = 0; c < m; c++) {
      let piv = c; for (let r = c + 1; r < m; r++) if (Math.abs(M[r][c]) > Math.abs(M[piv][c])) piv = r;
      [M[c], M[piv]] = [M[piv], M[c]]; const d = M[c][c];
      for (let j = 0; j < 2 * m; j++) M[c][j] /= d;
      for (let r = 0; r < m; r++) if (r !== c) { const f = M[r][c]; for (let j = 0; j < 2 * m; j++) M[r][j] -= f * M[c][j]; }
    }
    return M.map(r => r.slice(m));
  }
  let b = new Array(p).fill(0), ll = 0, llOld = -Infinity, conv = false, H;
  for (let it = 1; it <= 100; it++) {
    const g = new Array(p).fill(0); H = Array.from({length: p}, () => new Array(p).fill(0)); ll = 0;
    for (let i = 0; i < n; i++) {
      const x = row(i); let eta = 0; for (let j = 0; j < p; j++) eta += x[j] * b[j];
      const mu = 1 / (1 + Math.exp(-eta)), w = mu * (1 - mu);
      ll += y[i] * Math.log(Math.max(mu, 1e-300)) + (1 - y[i]) * Math.log(Math.max(1 - mu, 1e-300));
      for (let j = 0; j < p; j++) { g[j] += (y[i] - mu) * x[j]; for (let k = 0; k < p; k++) H[j][k] += w * x[j] * x[k]; }
    }
    const Hi = inv(H);
    for (let j = 0; j < p; j++) { let s = 0; for (let k = 0; k < p; k++) s += Hi[j][k] * g[k]; b[j] += s; }
    if (Math.abs(ll - llOld) < 1e-10) { conv = true; break; }
    llOld = ll;
  }
  // son kestirimde H ve küme skorları
  H = Array.from({length: p}, () => new Array(p).fill(0)); const sc = {};
  for (let i = 0; i < n; i++) {
    const x = row(i); let eta = 0; for (let j = 0; j < p; j++) eta += x[j] * b[j];
    const mu = 1 / (1 + Math.exp(-eta)), w = mu * (1 - mu);
    for (let j = 0; j < p; j++) for (let k = 0; k < p; k++) H[j][k] += w * x[j] * x[k];
    if (!sc[cl[i]]) sc[cl[i]] = new Array(p).fill(0);
    for (let j = 0; j < p; j++) sc[cl[i]][j] += (y[i] - mu) * x[j];
  }
  const Hi = inv(H), keys = Object.keys(sc), G = keys.length;
  const M = Array.from({length: p}, () => new Array(p).fill(0));
  for (const k of keys) { const s = sc[k]; for (let a = 0; a < p; a++) for (let c = 0; c < p; c++) M[a][c] += s[a] * s[c]; }
  const f = (G / (G - 1)) * ((n - 1) / (n - p));
  const V = Array.from({length: p}, (_, a) => Array.from({length: p}, (_, c) => {
    let s = 0; for (let u = 0; u < p; u++) for (let v = 0; v < p; v++) s += Hi[a][u] * M[u][v] * Hi[v][c]; return f * s; }));
  return {beta: b, se: Hi.map((r, j) => Math.sqrt(r[j])), se_r: V.map((r, j) => Math.sqrt(r[j])), cov_r: [].concat(...V), ll: ll, g: G, conv: conv};
""";
WITH d AS (SELECT *, IF(db = 'eICU', CONCAT('h', CAST(hastane AS STRING)), CONCAT('m', CAST(stay_id AS STRING))) kume
           FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v12_model`)
SELECT model, n, olay, r.ll, r.g, r.conv, r.beta, r.se, r.se_r, r.cov_r FROM (
 SELECT 'm4' model, COUNT(*) n, SUM(olum) olay, logit_cr(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,eicu,yas,siddet_z,lak_i,lak_yok,vaso,sbe] AS v)), ARRAY_AGG(kume)) r FROM d
 UNION ALL
 SELECT 'm4s', COUNT(*), SUM(olum), logit_cr(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,s1,s2,eicu,yas,siddet_z,lak_i,lak_yok,vaso,sbe] AS v)), ARRAY_AGG(kume)) FROM d
 UNION ALL
 SELECT 'm4_eicu', COUNT(*), SUM(olum), logit_cr(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,yas,siddet_z,lak_i,lak_yok,vaso,sbe] AS v)), ARRAY_AGG(kume)) FROM d WHERE db = 'eICU'
 UNION ALL
 SELECT 'm4s_eicu', COUNT(*), SUM(olum), logit_cr(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,s1,s2,yas,siddet_z,lak_i,lak_yok,vaso,sbe] AS v)), ARRAY_AGG(kume)) FROM d WHERE db = 'eICU'
) ORDER BY model;
-- v12-03: 4,0 ve 4,5 referanslarında temel sonuçların karşılaştırılması (nagma_a40_v8_fenotip ile nagma_v8_fenotip). 10.12.2026
-- Tübüler aday: ayırt edilemeyen + 24-48 sa asidoz sürüyor + sonradan AKI yok + K anormal (P4/P5); B = YB öncesi HCO3 < 22, C = YB öncesi değer yok.
SELECT db, COUNT(*) n, COUNTIF(grup='saf_nagma') saf,
 COUNTIF(aki+post_yagma+kbh+gis+cl_kayit+ph+dka+ilac+uro=0) kayitli_yok,
 COUNTIF(basamak7='10_periop') periop, COUNTIF(basamak7='10_periop' AND periop_cl4) periop_cl4,
 COUNTIF(basamak7='11_ayirt_edilemeyen') ayirt, COUNTIF(basamak7='11_ayirt_edilemeyen' AND grup='saf_nagma') ayirt_saf,
 COUNTIF(basamak7='11_ayirt_edilemeyen' AND grup='saf_nagma' AND ilk6saat=1) ayirt_saf_ilk6,
 COUNTIF(basamak7='11_ayirt_edilemeyen' AND grup='saf_nagma' AND hco32 IS NOT NULL) ayirt_saf_olcum,
 COUNTIF(basamak7='11_ayirt_edilemeyen' AND grup='saf_nagma' AND hco32>=22) ayirt_saf_duzeldi,
 COUNTIF(basamak7='11_ayirt_edilemeyen' AND grup!='saf_nagma' AND hco32 IS NOT NULL) ayirt_mikst_olcum,
 COUNTIF(basamak7='11_ayirt_edilemeyen' AND grup!='saf_nagma' AND hco32>=22) ayirt_mikst_duzeldi,
 COUNTIF(basamak7='11_ayirt_edilemeyen' AND onceki7='B_dusuk' AND seyir IN ('P4_suruyor_hiperK','P5_suruyor_hipoK')) tubuler_B,
 COUNTIF(basamak7='11_ayirt_edilemeyen' AND onceki7='C_yok' AND seyir IN ('P4_suruyor_hiperK','P5_suruyor_hipoK')) tubuler_C,
 AVG(IF(basamak7='11_ayirt_edilemeyen' AND grup='saf_nagma', olum, NULL)) olum_saf,
 AVG(IF(basamak7='11_ayirt_edilemeyen' AND grup!='saf_nagma', olum, NULL)) olum_mikst
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v8_fenotip` GROUP BY 1;
-- Aynı sorgu nagma_v8_fenotip üzerinde 4,5 referansı için çalıştırıldı ve önceki sonuçları birebir yeniden üretti.

-- v12-04: Eşleştirilmiş çift içi farklar; varyans kontrol hastasına göre kümelenmiş (geri koymalı eşleştirmede aynı kontrolü paylaşan çiftler).
WITH v AS (SELECT v.*, IF(hco32 IS NULL, NULL, IF(hco32>=22,1,0)) duz, hco32-hco3 dhco3, cl2-cl dcl,
  IF(kr0 IS NULL OR kr_max72 IS NULL, NULL, IF(kr_max72-kr0>=0.3 OR kr_max72>=1.5*kr0,1,0)) sonra_aki, s.net_kg
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` v LEFT JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v11_sivi` s ON v.db='MIMIC' AND s.stay_id=v.stay_id),
p0 AS (SELECT e.db, e.kon_id, [STRUCT('duzelme' AS olcut, CAST(a.duz-b.duz AS FLOAT64) AS d), STRUCT('dHCO3' AS olcut, a.dhco3-b.dhco3 AS d), STRUCT('dCl' AS olcut, a.dcl-b.dcl AS d),
          STRUCT('sonra_aki' AS olcut, CAST(a.sonra_aki-b.sonra_aki AS FLOAT64) AS d), STRUCT('olum' AS olcut, CAST(a.olum-b.olum AS FLOAT64) AS d), STRUCT('net_ml_kg' AS olcut, a.net_kg-b.net_kg AS d)] arr
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v11_eslesme` e
  JOIN v a ON a.db=e.db AND a.stay_id=e.saf_id JOIN v b ON b.db=e.db AND b.stay_id=e.kon_id),
p AS (SELECT p0.db, p0.kon_id, x.olcut, x.d FROM p0, UNNEST(p0.arr) x WHERE x.d IS NOT NULL),
m AS (SELECT db, olcut, AVG(d) md, COUNT(*) n, COUNT(DISTINCT kon_id) g, STDDEV(d) sd FROM p GROUP BY 1,2),
c AS (SELECT p.db, p.olcut, p.kon_id, SUM(p.d - m.md) r FROM p JOIN m USING (db, olcut) GROUP BY 1,2,3)
SELECT m.db, m.olcut, m.n, m.g, m.md fark, 1.96*m.sd/SQRT(m.n) yaricap_naif, 1.96*SQRT(m.g/(m.g-1)*SUM(c.r*c.r))/m.n yaricap_kumeli
FROM m JOIN c USING (db, olcut) GROUP BY m.db, m.olcut, m.n, m.g, m.md, m.sd;
-- BigQuery iş geçmişinden kurtarılan, dosyalarda yalnız yorum olarak bulunan CREATE ifadeleri (4,5 referansı). 10.12.2026
CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v6_kaskad2` AS
WITH ms AS (
  SELECT k.stay_id, s.curr_service
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` k
  JOIN `physionet-data.mimiciv_3_1_hosp.services` s ON s.hadm_id = k.hadm_id AND s.transfertime <= DATETIME_ADD(k.icu_intime, INTERVAL 1 HOUR)
  QUALIFY ROW_NUMBER() OVER (PARTITION BY k.stay_id ORDER BY s.transfertime DESC) = 1
)
SELECT c.*, ms.curr_service,
  CASE WHEN c.db = 'MIMIC' THEN IFNULL(ms.curr_service, '') IN ('CSURG','VSURG','TSURG','SURG','NSURG','ORTHO','PSURG','TRAUM','GU','ENT','GYN')
       ELSE REGEXP_CONTAINS(IFNULL(c.gelis, ''), r'Operating Room|Recovery Room|PACU') END AS periop,
  CASE WHEN c.basamak != '9_ACIKLANAMAYAN' THEN NULL
       WHEN c.ilk6saat = 1 AND (CASE WHEN c.db = 'MIMIC' THEN IFNULL(ms.curr_service, '') IN ('CSURG','VSURG','TSURG','SURG','NSURG','ORTHO','PSURG','TRAUM','GU','ENT','GYN')
                                    ELSE REGEXP_CONTAINS(IFNULL(c.gelis, ''), r'Operating Room|Recovery Room|PACU') END) THEN 'R1_erken_perioperatif'
       WHEN c.ilk6saat = 1 THEN 'R2_erken_operasyon_disi'
       ELSE 'R3_YB_de_gec' END AS alt_grup
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v6_kaskad` c
LEFT JOIN ms ON c.db = 'MIMIC' AND ms.stay_id = c.stay_id;

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v7_prior` AS
WITH b AS (
  SELECT c.stay_id, c.albumin, k.hadm_id, k.index_time FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v7_ek` c
  JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` k USING (stay_id) WHERE c.db = 'MIMIC'),
m AS (
  SELECT 'MIMIC' db, b.stay_id,
    MAX(IF(ch.bicarbonate < 22, ch.sodium - ch.chloride - ch.bicarbonate + 2.5 * (4.5 - b.albumin), NULL)) max_onceki_aag
  FROM b JOIN `physionet-data.mimiciv_3_1_derived.chemistry` ch ON ch.hadm_id = b.hadm_id
   AND ch.charttime BETWEEN DATETIME_SUB(b.index_time, INTERVAL 72 HOUR) AND DATETIME_SUB(b.index_time, INTERVAL 1 HOUR)
   AND ch.sodium IS NOT NULL AND ch.chloride IS NOT NULL AND ch.bicarbonate IS NOT NULL
  GROUP BY 2),
mlac AS (
  SELECT b.stay_id, MAX(g.lactate) max_onceki_lak
  FROM b JOIN `physionet-data.mimiciv_3_1_derived.bg` g ON g.hadm_id = b.hadm_id AND g.lactate IS NOT NULL
   AND g.charttime BETWEEN DATETIME_SUB(b.index_time, INTERVAL 72 HOUR) AND DATETIME_SUB(b.index_time, INTERVAL 1 HOUR)
  GROUP BY 1),
eb AS (
  SELECT c.stay_id, c.albumin, k.index_t FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v7_ek` c
  JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_kohort` k ON k.patientunitstayid = c.stay_id WHERE c.db = 'eICU'),
el AS (
  SELECT l.patientunitstayid, l.labresultoffset t, l.labname, l.labresult v FROM `physionet-data.eicu_crd.lab` l
  JOIN eb ON eb.stay_id = l.patientunitstayid
  WHERE l.labname IN ('sodium','chloride','bicarbonate','lactate') AND l.labresult IS NOT NULL
    AND l.labresultoffset BETWEEN eb.index_t - 4320 AND eb.index_t - 60),
e AS (
  SELECT 'eICU' db, eb.stay_id,
    MAX(IF(h.v < 22, s.v - c.v - h.v + 2.5 * (4.5 - eb.albumin), NULL)) max_onceki_aag
  FROM eb JOIN el s ON s.patientunitstayid = eb.stay_id AND s.labname = 'sodium'
  JOIN el c ON c.patientunitstayid = eb.stay_id AND c.labname = 'chloride' AND c.t = s.t
  JOIN el h ON h.patientunitstayid = eb.stay_id AND h.labname = 'bicarbonate' AND h.t = s.t
  GROUP BY 2),
elac AS (SELECT patientunitstayid stay_id, MAX(v) max_onceki_lak FROM el WHERE labname = 'lactate' GROUP BY 1)
SELECT m.db, m.stay_id, m.max_onceki_aag, mlac.max_onceki_lak FROM m LEFT JOIN mlac USING (stay_id)
UNION ALL
SELECT 'MIMIC', mlac.stay_id, NULL, mlac.max_onceki_lak FROM mlac WHERE stay_id NOT IN (SELECT stay_id FROM m)
UNION ALL
SELECT e.db, e.stay_id, e.max_onceki_aag, elac.max_onceki_lak FROM e LEFT JOIN elac USING (stay_id)
UNION ALL
SELECT 'eICU', elac.stay_id, NULL, elac.max_onceki_lak FROM elac WHERE stay_id NOT IN (SELECT stay_id FROM e);

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v7_flag` AS
SELECT e.db, e.stay_id, e.grup, e.periop, e.kalicilik, e.k_fenotip, e.idrar_ph, e.olum, e.na, e.cl, e.hco3, e.aag, e.laktat,
  e.na0_v7 na0, e.cl0_v7 cl0, e.hco30_v7 hco30, p.max_onceki_aag, p.max_onceki_lak,
  IF(e.b_ishal=1 OR e.b_stoma_cerrahi=1 OR e.b_laktuloz=1,1,0) gis,
  IF(e.d_kbh=1 OR e.d_diger_bobrek=1,1,0) kbh,
  e.f_posthipo ph,
  IF(e.a_salin=1 OR e.a_diger_klorur=1,1,0) cl_kayit,
  e.f_dka dka,
  IF(e.d_aki=1 OR e.aki_evre1=1 OR e.oliguri=1,1,0) aki,
  e.e_ilac ilac, e.c_uro uro,
  IF((p.max_onceki_aag > 12 AND p.max_onceki_aag - e.aag >= 4) OR (p.max_onceki_lak > 4 AND e.laktat IS NOT NULL AND e.laktat <= p.max_onceki_lak - 2), 1, 0) post_yagma
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v7_ek` e
LEFT JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v7_prior` p USING (db, stay_id);

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v7_kaskad` AS
SELECT f.*,
  CASE WHEN aki=1 THEN '01_aki' WHEN post_yagma=1 THEN '02_post_yagma' WHEN kbh=1 THEN '03_kbh' WHEN gis=1 THEN '04_gis'
       WHEN cl_kayit=1 THEN '05_klorur' WHEN ph=1 THEN '06_posthipo' WHEN dka=1 THEN '07_dka' WHEN ilac=1 THEN '08_ilac'
       WHEN uro=1 THEN '09_uro' WHEN periop THEN '10_periop' ELSE '11_ayirt_edilemeyen' END basamak7,
  (periop AND cl0 IS NOT NULL AND cl - cl0 >= 4) periop_cl4,
  CASE WHEN hco30 IS NULL THEN 'C_yok' WHEN hco30 >= 22 THEN 'A_normal' ELSE 'B_dusuk' END onceki7
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v7_flag` f;

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v8_fenotip` AS
SELECT c.*, e.k k0, e.ilk6saat, s.na2, s.cl2, s.hco32, s.k2, s.kr0, s.kr_max72,
  CASE WHEN s.hco32 IS NULL THEN 'P0_olcum_yok'
       WHEN s.hco32 >= 22 AND s.cl2 <= c.cl - 3 THEN 'P1_duzeldi_Cl_dustu'
       WHEN s.hco32 >= 22 THEN 'P2_duzeldi_Cl_dusmeden'
       WHEN s.kr0 IS NOT NULL AND (s.kr_max72 - s.kr0 >= 0.3 OR s.kr_max72 >= 1.5 * s.kr0) THEN 'P3_suruyor_sonradan_AKI'
       WHEN COALESCE(s.k2, e.k) > 5.0 THEN 'P4_suruyor_hiperK'
       WHEN COALESCE(s.k2, e.k) < 3.5 THEN 'P5_suruyor_hipoK'
       ELSE 'P6_suruyor_normoK' END AS seyir,
  CASE WHEN c.basamak7 = '10_periop' AND c.periop_cl4 THEN '10a_Cl_artisi_dogrulanan'
       WHEN c.basamak7 = '10_periop' AND c.cl0 IS NOT NULL THEN '10b_Cl_artmayan'
       WHEN c.basamak7 = '10_periop' THEN '10c_onceki_deger_yok' END AS periop_alt
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v7_kaskad` c
JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v7_ek` e USING (db, stay_id)
LEFT JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v8_seyir` s USING (db, stay_id);
