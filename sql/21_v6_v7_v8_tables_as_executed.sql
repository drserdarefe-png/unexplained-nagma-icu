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
