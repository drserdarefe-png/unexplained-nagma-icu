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
,
ix AS (SELECT stay_id, subject_id, hadm_id, index_time, icu_intime, k, pco2, grup FROM classified WHERE grup != 'albumin_yok'),
inp AS (
  SELECT ix.stay_id,
    SUM(IF(ie.itemid = 225158 AND ie.starttime >= TIMESTAMP_SUB(ix.index_time, INTERVAL 48 HOUR), ie.amount, 0)) AS salin_ml_48s,
    MAX(IF(ie.itemid IN (225161, 228341), 1, 0)) AS hipertonik,
    MAX(IF(ie.itemid IN (225916, 225917, 225920), 1, 0)) AS tpn
  FROM ix JOIN `physionet-data.mimiciv_3_1_icu.inputevents` ie ON ie.stay_id = ix.stay_id
   AND ie.starttime <= ix.index_time AND ie.starttime >= TIMESTAMP_SUB(ix.index_time, INTERVAL 72 HOUR)
  GROUP BY 1
),
outp AS (
  SELECT ix.stay_id,
    MAX(IF(oe.itemid IN (226580, 226583, 226582, 226574) AND oe.charttime >= TIMESTAMP_SUB(ix.index_time, INTERVAL 72 HOUR), 1, 0)) AS gis_dren_stoma,
    SUM(IF(oe.itemid IN (226579, 226586) AND oe.charttime >= TIMESTAMP_SUB(ix.index_time, INTERVAL 72 HOUR), oe.value, 0)) AS gaita_ml_72s,
    MAX(IF(oe.itemid = 226584, 1, 0)) AS ileal_conduit_cikis
  FROM ix JOIN `physionet-data.mimiciv_3_1_icu.outputevents` oe ON oe.stay_id = ix.stay_id
   AND oe.charttime <= TIMESTAMP_ADD(ix.index_time, INTERVAL 24 HOUR)
  GROUP BY 1
),
dx AS (
  SELECT ix.stay_id,
    MAX(IF(STARTS_WITH(d.icd_code,'R197') OR STARTS_WITH(d.icd_code,'A047') OR d.icd_code IN ('78791','00845'), 1, 0)) AS ishal_icd,
    MAX(IF(d.icd_code IN ('Z932','Z933','V442','V443'), 1, 0)) AS stoma_icd,
    MAX(IF(d.icd_code IN ('Z936','V446'), 1, 0)) AS uriner_stoma_icd,
    MAX(IF(STARTS_WITH(d.icd_code,'N183') OR STARTS_WITH(d.icd_code,'N184') OR STARTS_WITH(d.icd_code,'N185')
           OR d.icd_code IN ('5853','5854','5855'), 1, 0)) AS kbh_3_5,
    MAX(IF(STARTS_WITH(d.icd_code,'E101') OR STARTS_WITH(d.icd_code,'E111') OR STARTS_WITH(d.icd_code,'E131')
           OR STARTS_WITH(d.icd_code,'2501'), 1, 0)) AS dka,
    MAX(IF(d.icd_code IN ('N2589','58889','N258'), 1, 0)) AS rta_icd
  FROM ix JOIN `physionet-data.mimiciv_3_1_hosp.diagnoses_icd` d ON d.hadm_id = ix.hadm_id
  GROUP BY 1
),
rx AS (
  SELECT ix.stay_id,
    MAX(IF(REGEXP_CONTAINS(LOWER(p.drug), r'acetazolamide|topiramate|zonisamide'), 1, 0)) AS ilac_ka_inh,
    MAX(IF(REGEXP_CONTAINS(LOWER(p.drug), r'spironolactone|eplerenone|amiloride|triamterene|trimethoprim|bactrim|tacrolimus|cyclosporin'), 1, 0)) AS ilac_tip4,
    MAX(IF(REGEXP_CONTAINS(LOWER(p.drug), r'amphotericin|ifosfamide|tenofovir'), 1, 0)) AS ilac_tubul_toks
  FROM ix JOIN `physionet-data.mimiciv_3_1_hosp.prescriptions` p ON p.hadm_id = ix.hadm_id
   AND p.starttime <= ix.index_time
   AND (p.stoptime IS NULL OR p.stoptime >= TIMESTAMP_SUB(ix.index_time, INTERVAL 72 HOUR))
  GROUP BY 1
),
aki AS (
  SELECT ix.stay_id, MAX(k.aki_stage) AS aki_evre
  FROM ix JOIN `physionet-data.mimiciv_3_1_derived.kdigo_stages` k ON k.stay_id = ix.stay_id
   AND k.charttime <= ix.index_time AND k.charttime >= TIMESTAMP_SUB(ix.index_time, INTERVAL 48 HOUR)
  GROUP BY 1
),
hipo AS (
  SELECT ix.stay_id, MIN(b.pco2) AS onceki_min_pco2
  FROM ix JOIN `physionet-data.mimiciv_3_1_derived.bg` b ON b.hadm_id = ix.hadm_id
   AND b.charttime < ix.index_time AND b.charttime >= TIMESTAMP_SUB(ix.index_time, INTERVAL 72 HOUR)
   AND b.pco2 BETWEEN 5 AND 200
  GROUP BY 1
),
f AS (
  SELECT ix.grup,
    IFNULL(inp.salin_ml_48s,0) >= 2000 AS e_salin,
    IFNULL(inp.hipertonik,0) = 1 AS e_hipertonik,
    IFNULL(inp.tpn,0) = 1 AS e_tpn,
    (IFNULL(outp.gis_dren_stoma,0) = 1 OR IFNULL(outp.gaita_ml_72s,0) >= 500 OR IFNULL(dx.ishal_icd,0) = 1 OR IFNULL(dx.stoma_icd,0) = 1) AS e_gis,
    (IFNULL(outp.ileal_conduit_cikis,0) = 1 OR IFNULL(dx.uriner_stoma_icd,0) = 1) AS e_uro,
    IFNULL(dx.kbh_3_5,0) = 1 AS e_kbh,
    IFNULL(aki.aki_evre,0) >= 2 AS e_aki,
    IFNULL(dx.dka,0) = 1 AS e_dka,
    (IFNULL(rx.ilac_ka_inh,0) = 1 OR IFNULL(rx.ilac_tip4,0) = 1 OR IFNULL(rx.ilac_tubul_toks,0) = 1) AS e_ilac,
    IFNULL(rx.ilac_ka_inh,0) = 1 AS e_ilac_ka, IFNULL(rx.ilac_tip4,0) = 1 AS e_ilac_tip4, IFNULL(rx.ilac_tubul_toks,0) = 1 AS e_ilac_toks,
    IFNULL(hipo.onceki_min_pco2, 99) < 30 AS e_posthipokapni,
    IFNULL(dx.rta_icd,0) = 1 AS e_rta_icd,
    ix.k > 5.0 AS hiperkalemi,
    (ix.index_time < TIMESTAMP_ADD(ix.icu_intime, INTERVAL 6 HOUR)) AS ilk6saat,
    inp.salin_ml_48s
  FROM ix
  LEFT JOIN inp USING (stay_id) LEFT JOIN outp USING (stay_id) LEFT JOIN dx USING (stay_id)
  LEFT JOIN rx USING (stay_id) LEFT JOIN aki USING (stay_id) LEFT JOIN hipo USING (stay_id)
)
SELECT grup, COUNT(*) n,
  COUNTIF(e_salin) salin_2L, COUNTIF(e_hipertonik) hipertonik, COUNTIF(e_tpn) tpn,
  COUNTIF(e_gis) gis_kayip, COUNTIF(e_uro) uriner_diversiyon,
  COUNTIF(e_kbh) kbh_3_5, COUNTIF(e_aki) aki_evre2_3, COUNTIF(e_dka) dka,
  COUNTIF(e_ilac) ilac_herhangi, COUNTIF(e_ilac_ka) ilac_ka_inh, COUNTIF(e_ilac_tip4) ilac_tip4, COUNTIF(e_ilac_toks) ilac_tubul_toks,
  COUNTIF(e_posthipokapni) posthipokapni, COUNTIF(e_rta_icd) rta_icd, COUNTIF(hiperkalemi) k_gt5,
  COUNTIF(NOT (e_salin OR e_hipertonik OR e_tpn OR e_gis OR e_uro OR e_kbh OR e_aki OR e_dka OR e_ilac OR e_posthipokapni)) aciklanamayan,
  COUNTIF(NOT (e_salin OR e_hipertonik OR e_tpn OR e_gis OR e_uro OR e_kbh OR e_aki OR e_dka OR e_ilac OR e_posthipokapni) AND hiperkalemi) aciklanamayan_k_gt5,
  COUNTIF(ilk6saat) indeks_ilk6saat,
  APPROX_QUANTILES(salin_ml_48s, 4) salin_ml_q
FROM f GROUP BY 1 ORDER BY 1