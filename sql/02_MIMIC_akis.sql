-- NAGMA etyoloji çalışması, MIMIC-IV 3.1, yapılabilirlik kohortu v1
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
   AND ABS(TIMESTAMP_DIFF(c.charttime, i.charttime, MINUTE)) <= 1440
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
cohort AS (
  SELECT s.subject_id, s.hadm_id, s.stay_id, s.admission_age, s.first_icu_stay,
    (EXISTS (SELECT 1 FROM gas g WHERE g.stay_id = s.stay_id)) AS has_gas,
    i.charttime AS index_time, i.specimen, i.ph, i.pco2, i.hco3,
    COALESCE(le.sodium, i.na_gas) AS na, COALESCE(le.potassium, i.k_gas) AS k,
    COALESCE(le.chloride, i.cl_gas) AS cl, la.albumin,
    COALESCE(i.lac_gas, ll.lactate) AS lactate,
    (e.hadm_id IS NOT NULL) AS esrd, (r.stay_id IS NOT NULL) AS rrt_before
  FROM stays s
  LEFT JOIN idx i USING (stay_id)
  LEFT JOIN lab_e le USING (stay_id)
  LEFT JOIN lab_a la USING (stay_id)
  LEFT JOIN lab_l ll USING (stay_id)
  LEFT JOIN esrd e ON e.hadm_id = s.hadm_id
  LEFT JOIN rrt_pre r ON r.stay_id = s.stay_id
)
SELECT
  COUNT(*) AS n0_all_stays,
  COUNTIF(admission_age >= 18) AS n1_adult,
  COUNTIF(admission_age >= 18 AND first_icu_stay) AS n2_first_stay,
  COUNTIF(admission_age >= 18 AND first_icu_stay AND has_gas) AS n3_has_gas,
  COUNTIF(admission_age >= 18 AND first_icu_stay AND index_time IS NOT NULL) AS n4_hco3_lt22,
  COUNTIF(admission_age >= 18 AND first_icu_stay AND index_time IS NOT NULL AND NOT esrd) AS n5_no_esrd,
  COUNTIF(admission_age >= 18 AND first_icu_stay AND index_time IS NOT NULL AND NOT esrd AND NOT rrt_before) AS n6_no_rrt,
  COUNTIF(admission_age >= 18 AND first_icu_stay AND index_time IS NOT NULL AND NOT esrd AND NOT rrt_before
          AND na IS NOT NULL AND cl IS NOT NULL AND k IS NOT NULL) AS n7_electrolytes,
  COUNTIF(admission_age >= 18 AND first_icu_stay AND index_time IS NOT NULL AND NOT esrd AND NOT rrt_before
          AND na IS NOT NULL AND cl IS NOT NULL AND k IS NOT NULL AND albumin IS NOT NULL) AS n8_albumin,
  COUNTIF(admission_age >= 18 AND first_icu_stay AND index_time IS NOT NULL AND NOT esrd AND NOT rrt_before
          AND na IS NOT NULL AND cl IS NOT NULL AND k IS NOT NULL AND albumin IS NOT NULL AND lactate IS NOT NULL) AS n9_lactate
FROM cohort
