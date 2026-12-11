-- Step 5: creates nagma_eicu_kohort
-- eICU-CRD cohort, built with the same rules as nagma_v3_kohort.
-- Statement as executed for the analysis, with deterministic tie-breaking added to ROW_NUMBER and LIMIT 1 orderings.

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_kohort` AS
WITH st AS (
  SELECT d.uniquepid, d.patienthealthsystemstayid, d.patientunitstayid, d.hospitalid, d.unittype,
    d.unitdischargeoffset, d.hospitaladmitoffset, d.gender, d.admissionweight,
    SAFE_CAST(REPLACE(CAST(d.age AS STRING), '> 89', '90') AS INT64) AS yas,
    ROW_NUMBER() OVER (PARTITION BY d.uniquepid ORDER BY d.hospitaldischargeyear, d.patienthealthsystemstayid, d.unitvisitnumber, d.patientunitstayid) = 1 AS hasta_ilk_yb
  FROM `physionet-data.eicu_crd_derived.icustay_detail` d
),
lb AS (
  SELECT patientunitstayid, labresultoffset AS t, LOWER(labname) AS ad, labresult AS v
  FROM `physionet-data.eicu_crd.lab`
  WHERE labname IN ('pH','paCO2','HCO3','bicarbonate','sodium','potassium','chloride','albumin','lactate') AND labresult IS NOT NULL
),
ph AS (SELECT patientunitstayid, t, v AS ph FROM lb WHERE ad = 'ph' AND v BETWEEN 6.5 AND 8.0),
gas AS (
  SELECT p.patientunitstayid, p.t, p.ph, c.v AS pco2
  FROM ph p JOIN lb c ON c.patientunitstayid = p.patientunitstayid AND c.ad = 'paco2' AND ABS(c.t - p.t) <= 5 AND c.v BETWEEN 5 AND 200
  QUALIFY ROW_NUMBER() OVER (PARTITION BY p.patientunitstayid, p.t ORDER BY ABS(c.t - p.t), TO_JSON_STRING(c), TO_JSON_STRING(p)) = 1
),
gas_u AS (
  SELECT g.* FROM gas g JOIN st USING (patientunitstayid) WHERE g.t >= 0 AND g.t <= st.unitdischargeoffset
),
gas_h AS (
  SELECT g.*, COALESCE(sb.v, gb.v) AS hco3
  FROM gas_u g
  LEFT JOIN (
    SELECT g2.patientunitstayid, g2.t, b.v
    FROM gas_u g2 JOIN lb b ON b.patientunitstayid = g2.patientunitstayid AND b.ad = 'bicarbonate' AND ABS(b.t - g2.t) <= 120
    QUALIFY ROW_NUMBER() OVER (PARTITION BY g2.patientunitstayid, g2.t ORDER BY ABS(b.t - g2.t), TO_JSON_STRING(b), TO_JSON_STRING(g2)) = 1
  ) sb ON sb.patientunitstayid = g.patientunitstayid AND sb.t = g.t
  LEFT JOIN (
    SELECT g3.patientunitstayid, g3.t, b.v
    FROM gas_u g3 JOIN lb b ON b.patientunitstayid = g3.patientunitstayid AND b.ad = 'hco3' AND ABS(b.t - g3.t) <= 5
    QUALIFY ROW_NUMBER() OVER (PARTITION BY g3.patientunitstayid, g3.t ORDER BY ABS(b.t - g3.t), TO_JSON_STRING(b), TO_JSON_STRING(g3)) = 1
  ) gb ON gb.patientunitstayid = g.patientunitstayid AND gb.t = g.t
),
gstay AS (SELECT DISTINCT patientunitstayid FROM gas_u),
idx AS (
  SELECT patientunitstayid, t AS index_t, ph, pco2, hco3 FROM gas_h WHERE hco3 > 0 AND hco3 < 22
  QUALIFY ROW_NUMBER() OVER (PARTITION BY patientunitstayid ORDER BY t, ph, pco2, hco3) = 1
),
prior_normal AS (
  SELECT DISTINCT i.patientunitstayid FROM idx i JOIN gas_h g ON g.patientunitstayid = i.patientunitstayid
  WHERE g.t < i.index_t AND g.hco3 >= 22
),
near AS (
  SELECT i.patientunitstayid, b.ad, b.v, ABS(b.t - i.index_t) AS dk
  FROM idx i JOIN lb b ON b.patientunitstayid = i.patientunitstayid
   AND b.ad IN ('sodium','potassium','chloride','albumin','lactate')
   AND ABS(b.t - i.index_t) <= IF(b.ad = 'albumin', 4320, 120)
  QUALIFY ROW_NUMBER() OVER (PARTITION BY i.patientunitstayid, b.ad ORDER BY ABS(b.t - i.index_t), TO_JSON_STRING(b), TO_JSON_STRING(i)) = 1
),
nearp AS (
  SELECT patientunitstayid,
    MAX(IF(ad='sodium', v, NULL)) na, MAX(IF(ad='potassium', v, NULL)) k, MAX(IF(ad='chloride', v, NULL)) cl,
    MAX(IF(ad='albumin', v, NULL)) albumin, MAX(IF(ad='albumin', dk, NULL)) alb_dk, MAX(IF(ad='lactate', v, NULL)) lactate
  FROM near GROUP BY 1
),
esrd AS (
  SELECT DISTINCT patientunitstayid FROM `physionet-data.eicu_crd.pasthistory`
  WHERE REGEXP_CONTAINS(LOWER(pasthistorypath), r'hemodialysis|peritoneal dialysis')
  UNION DISTINCT
  SELECT DISTINCT patientunitstayid FROM `physionet-data.eicu_crd.diagnosis`
  WHERE REGEXP_CONTAINS(IFNULL(icd9code,''), r'585\.6|N18\.6') OR REGEXP_CONTAINS(LOWER(diagnosisstring), r'esrd|end stage renal')
),
rrt_pre AS (
  SELECT DISTINCT i.patientunitstayid FROM idx i
  JOIN `physionet-data.eicu_crd.treatment` tr ON tr.patientunitstayid = i.patientunitstayid
  WHERE REGEXP_CONTAINS(LOWER(tr.treatmentstring), r'dialysis|c v v h|cvvh|crrt|ultrafiltration') AND tr.treatmentoffset <= i.index_t
),
c AS (
  SELECT st.*, (gs.patientunitstayid IS NOT NULL) AS gaz_var,
    i.index_t, i.ph, i.pco2, i.hco3, n.na, n.k, n.cl, n.albumin, n.alb_dk, n.lactate,
    (e.patientunitstayid IS NOT NULL) AS esrd, (r.patientunitstayid IS NOT NULL) AS rrt_before,
    (pn.patientunitstayid IS NOT NULL) AS onceki_normal_gaz
  FROM st
  LEFT JOIN gstay gs USING (patientunitstayid)
  LEFT JOIN idx i USING (patientunitstayid)
  LEFT JOIN nearp n USING (patientunitstayid)
  LEFT JOIN esrd e USING (patientunitstayid)
  LEFT JOIN rrt_pre r USING (patientunitstayid)
  LEFT JOIN prior_normal pn USING (patientunitstayid)
),
f AS (
  SELECT c.*,
    CASE
      WHEN yas IS NULL OR yas < 18 THEN '0_yas_lt18'
      WHEN NOT hasta_ilk_yb THEN '1_tekrar_yb'
      WHEN NOT gaz_var THEN '2_gaz_yok'
      WHEN index_t IS NULL THEN '3_hco3_hep_22_ustu'
      WHEN esrd THEN '4_esrd'
      WHEN rrt_before THEN '5_onceki_rrt'
      WHEN na IS NULL OR cl IS NULL OR k IS NULL THEN '6_elektrolit_yok'
      WHEN ph > 7.45 AND pco2 < 35 THEN '7_solunumsal_alkaloz'
      WHEN albumin IS NULL THEN '8_albumin_yok'
      ELSE '9_analiz' END AS akis,
    na - cl - hco3 AS ag_ham,
    na - cl - hco3 + 2.5 * (4.5 - albumin) AS aag
  FROM c
)
SELECT f.*,
  CASE WHEN aag IS NULL THEN NULL
       WHEN aag > 12 AND (aag - 12) / (24 - hco3) < 0.8 THEN 'yagma_esl_nagma'
       WHEN aag > 12 THEN 'saf_yagma'
       WHEN aag < 8 THEN 'lagma' ELSE 'saf_nagma' END AS grup,
  (onceki_normal_gaz AND index_t >= 4320) AS yb_gelisen
FROM f;
