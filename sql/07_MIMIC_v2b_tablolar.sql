-- NAGMA etyoloji v2b: tablo oluşturma
-- 1) YOUR_DATASET.nagma_mimic_v2_kohort  : kohort + Kan Gazı 1.4.4+19 sınıflaması + yb_gelisen bayrağı
-- 2) YOUR_DATASET.nagma_mimic_v2_maruziyet: neden bayrakları (A klorür yükü, B GİS kaybı, C üriner diversiyon,
--    D böbrek/tübül, E ilaç, F diğer, x bağlam). Tam metin BigQuery iş kayıtlarında:
--    job_YkXr9WJcn0YSwodPi4_bM_5OuKps (kohort), job_1hWbTBj1ovC_2nbhm8J_iaJMAyPT (maruziyet), proje YOUR_PROJECT.
-- Kohort tanımı aşağıdaki CTE zinciriyle aynıdır (albümin ±72 sa).
-- NAGMA etyoloji çalışması, MIMIC-IV 3.1, yapılabilirlik kohortu v2
-- Tanım: Kan Gazı 1.4.4+19; metabolik asidoz = HCO3 < 22 (pH şartı yok)
-- İndeks gaz: ilk YB yatışında HCO3 < 22 olan ilk kan gazı
-- Elektrolitler ±2 sa (laboratuvar öncelikli, yoksa gaz), albümin ±24 sa, laktat ±2 sa
-- Dışlama: <18 yaş, ilk YB yatışı dışı, ESRD (ICD), indeks öncesi/anındaki RRT
WITH stays AS (
  SELECT subject_id, hadm_id, stay_id, icu_intime, icu_outtime, admission_age, first_icu_stay
  FROM `physionet-data.mimiciv_3_1_derived.icustay_detail`
),
gas AS (
  SELECT s.stay_id, s.hadm_id, b.charttime, b.specimen, b.ph, b.pco2,
         b.bicarbonate AS hco3_gas, b.sodium AS na_gas, b.potassium AS k_gas,
         b.chloride AS cl_gas, b.lactate AS lac_gas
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
   AND ABS(TIMESTAMP_DIFF(c.charttime, g.charttime, MINUTE)) <= 120
  QUALIFY ROW_NUMBER() OVER (PARTITION BY g.stay_id, g.charttime
           ORDER BY ABS(TIMESTAMP_DIFF(c.charttime, g.charttime, MINUTE))) = 1
),
idx AS (
  SELECT * FROM gas_hco3 WHERE hco3 > 0 AND hco3 < 22
  QUALIFY ROW_NUMBER() OVER (PARTITION BY stay_id ORDER BY charttime) = 1
),
lab_e AS (
  SELECT i.stay_id, c.sodium, c.chloride, c.potassium
  FROM idx i JOIN chem c ON c.hadm_id = i.hadm_id
   AND c.sodium IS NOT NULL AND c.chloride IS NOT NULL
   AND ABS(TIMESTAMP_DIFF(c.charttime, i.charttime, MINUTE)) <= 120
  QUALIFY ROW_NUMBER() OVER (PARTITION BY i.stay_id ORDER BY ABS(TIMESTAMP_DIFF(c.charttime, i.charttime, MINUTE))) = 1
),
lab_a AS (
  SELECT i.stay_id, c.albumin
  FROM idx i JOIN chem c ON c.hadm_id = i.hadm_id AND c.albumin IS NOT NULL
   AND ABS(TIMESTAMP_DIFF(c.charttime, i.charttime, MINUTE)) <= 4320
  QUALIFY ROW_NUMBER() OVER (PARTITION BY i.stay_id ORDER BY ABS(TIMESTAMP_DIFF(c.charttime, i.charttime, MINUTE))) = 1
),
lab_l AS (
  SELECT i.stay_id, b.lactate
  FROM idx i JOIN `physionet-data.mimiciv_3_1_derived.bg` b ON b.hadm_id = i.hadm_id
   AND b.lactate IS NOT NULL AND ABS(TIMESTAMP_DIFF(b.charttime, i.charttime, MINUTE)) <= 120
  QUALIFY ROW_NUMBER() OVER (PARTITION BY i.stay_id ORDER BY ABS(TIMESTAMP_DIFF(b.charttime, i.charttime, MINUTE))) = 1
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
gstay AS (SELECT DISTINCT stay_id FROM gas),
cohort AS (
  SELECT s.subject_id, s.hadm_id, s.stay_id, s.icu_intime, s.admission_age, s.first_icu_stay,
    (gs.stay_id IS NOT NULL) AS has_gas,
    i.charttime AS index_time, i.specimen, i.ph, i.pco2, i.hco3,
    COALESCE(le.sodium, i.na_gas) AS na, COALESCE(le.potassium, i.k_gas) AS k,
    COALESCE(le.chloride, i.cl_gas) AS cl, la.albumin,
    COALESCE(i.lac_gas, ll.lactate) AS lactate,
    (e.hadm_id IS NOT NULL) AS esrd, (r.stay_id IS NOT NULL) AS rrt_before
  FROM stays s
  LEFT JOIN gstay gs USING (stay_id)
  LEFT JOIN idx i USING (stay_id)
  LEFT JOIN lab_e le USING (stay_id)
  LEFT JOIN lab_a la USING (stay_id)
  LEFT JOIN lab_l ll USING (stay_id)
  LEFT JOIN esrd e ON e.hadm_id = s.hadm_id
  LEFT JOIN rrt_pre r ON r.stay_id = s.stay_id
),
analytic AS (
  SELECT *, na - cl - hco3 AS ag_ham, na - cl - hco3 + 2.5 * (4.5 - albumin) AS aag
  FROM cohort
  WHERE admission_age >= 18 AND first_icu_stay AND index_time IS NOT NULL
    AND NOT esrd AND NOT rrt_before
    AND na IS NOT NULL AND cl IS NOT NULL AND k IS NOT NULL
),
classified AS (
  -- Kan Gazı 1.4.4+19 kuralı (motorla 34.560 girdide birebir doğrulandı)
  SELECT *,
    CASE WHEN albumin IS NULL THEN 'albumin_yok'
         WHEN aag > 12 AND hco3 < 24 AND (aag-12)/(24-hco3) < 0.8 THEN 'yagma_esl_nagma'
         WHEN aag > 12 THEN 'saf_yagma'
         WHEN aag < 8 THEN 'lagma' ELSE 'saf_nagma' END AS grup
  FROM analytic
)
