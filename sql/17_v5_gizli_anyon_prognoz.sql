-- v5-01: Ham AG ile saf NAGMA görünen hastalarda gizli anyon yükü ve hastane mortalitesi. 10.12.2026
-- Soru: albümin düzeltmesi olmadan "basit hiperkloremik" sanılan hastaların AAG ile ortaya çıkan anyon yükü daha kötü prognozla ilişkili mi?
-- Kohort: akis = '9_analiz' ve ham AG 8-12 (ham AG'ye göre saf NAGMA). Gruplar AAG sınıfına göre.
-- Gizli anyon ayrıştırması: AAG - laktat > 12 ise laktat dışı ölçülmemiş anyon (keton, piroglutamat, D-laktat, üremik anyonlar vb.).
-- Sonuç: hastane içi ölüm (MIMIC hospital_expire_flag; eICU hospitaldischargestatus = 'Expired'); MIMIC'te ek olarak 28 gün (dod).
-- Ağırlık: MIMIC ilk gün SOFA; eICU APACHE IVa akut fizyoloji skoru (APS). DB içinde z-skoru.
CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v5_prognoz` AS
WITH m AS (
  SELECT 'MIMIC' db, k.stay_id, k.admission_age yas, IF(k.gender = 'F', 1, 0) kadin, k.ag_ham, k.aag, k.hco3, k.ph, k.lactate, k.albumin, k.grup,
    a.hospital_expire_flag olum_hastane,
    IF(p.dod IS NOT NULL AND DATE_DIFF(p.dod, DATE(k.icu_intime), DAY) <= 28, 1, 0) olum_28g,
    s.sofa siddet, mv.d_aki aki, mv.f_dka dka
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` k
  JOIN `physionet-data.mimiciv_3_1_hosp.admissions` a USING (hadm_id)
  JOIN `physionet-data.mimiciv_3_1_hosp.patients` p ON p.subject_id = k.subject_id
  LEFT JOIN `physionet-data.mimiciv_3_1_derived.first_day_sofa` s ON s.stay_id = k.stay_id
  LEFT JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v3_model_veri` mv ON mv.stay_id = k.stay_id
  WHERE k.akis = '9_analiz'
),
e AS (
  SELECT 'eICU' db, k.patientunitstayid, k.yas, IF(k.gender = 0, 1, 0), k.ag_ham, k.aag, k.hco3, k.ph, k.lactate, k.albumin, k.grup,
    IF(p.hospitaldischargestatus = 'Expired', 1, IF(p.hospitaldischargestatus = 'Alive', 0, NULL)),
    CAST(NULL AS INT64),
    ap.acutephysiologyscore, mv.d_aki, mv.f_dka
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_kohort` k
  JOIN `physionet-data.eicu_crd.patient` p USING (patientunitstayid)
  LEFT JOIN (SELECT patientunitstayid, MAX(acutephysiologyscore) acutephysiologyscore FROM `physionet-data.eicu_crd.apachepatientresult`
             WHERE apacheversion = 'IVa' AND acutephysiologyscore >= 0 GROUP BY 1) ap USING (patientunitstayid)
  LEFT JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_model_veri` mv ON mv.stay_id = k.patientunitstayid
  WHERE k.akis = '9_analiz'
),
u AS (SELECT * FROM m UNION ALL SELECT * FROM e)
SELECT u.*,
  (ag_ham BETWEEN 8 AND 12) AS ham_nagma,
  CASE grup WHEN 'saf_nagma' THEN '1_NAGMA_kalir' WHEN 'yagma_esl_nagma' THEN '2_mikst' WHEN 'saf_yagma' THEN '3_saf_YAGMA' ELSE '4_LAGMA' END AS aag_sinif,
  IF(grup IN ('saf_yagma', 'yagma_esl_nagma'), 1, 0) AS gizli_anyon,
  CASE WHEN grup NOT IN ('saf_yagma', 'yagma_esl_nagma') THEN '0_yok'
       WHEN lactate IS NULL THEN '9_laktat_olculmemis'
       WHEN aag - lactate > 12 THEN '2_laktat_disi_anyon'
       ELSE '1_laktatla_aciklanan' END AS gizli_tip,
  (siddet - AVG(siddet) OVER (PARTITION BY db)) / STDDEV(siddet) OVER (PARTITION BY db) AS siddet_z
FROM u;

-- Model verisi ve modeller (hastane ölümü; ham AG 8-12, LAGMA hariç; şiddet ve yaşı eksik olanlar hariç)
-- nagma_v5_mveri: olum, gizli (AAG ile YAGMA bileşeni), albumin, ag_ham, yas10, kadin, siddet_z, aki, dka, g_lak / g_nonlak / g_lakna
-- m1: olum ~ gizli + yas10 + kadin + siddet_z + aki + dka
-- m2: m1 + albumin
-- m3: olum ~ ag_ham (sürekli, 8-12) + albumin + yas10 + kadin + siddet_z + aki + dka  (aynı albüminde anyon yükü)
-- m4: olum ~ g_lak + g_nonlak + g_lakna + albumin + kovaryatlar
-- BQML: LOGISTIC_REG, calculate_p_values=TRUE, DUMMY_ENCODING, max_iterations=49, early_stop=FALSE; OR = EXP(weight), GA = EXP(weight ± 1,96 SE) (ML.ADVANCED_WEIGHTS)
-- Albümin katmanlı tanımlayıcı tablo: albümin < 2,5 / 2,5-2,9 / 3,0-3,4 / ≥ 3,5 × gizli anyon var/yok, hastane ölüm %.
