-- Step 24: creates nagma_a40_v7_prior
-- Sensitivity analysis with albumin reference 4.0 g/dL: same statement as nagma_v7_prior.
-- Statement as executed for the analysis, with deterministic tie-breaking added to ROW_NUMBER and LIMIT 1 orderings.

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
