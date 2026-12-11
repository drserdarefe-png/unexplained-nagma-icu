-- Step 28: creates nagma_a40_v8_seyir
-- Sensitivity analysis with albumin reference 4.0 g/dL: same statement as nagma_v8_seyir.
-- Statement as executed for the analysis, with deterministic tie-breaking added to ROW_NUMBER and LIMIT 1 orderings.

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
  QUALIFY ROW_NUMBER() OVER (PARTITION BY b.stay_id ORDER BY ch.charttime DESC, TO_JSON_STRING(ch)) = 1
),
m_kr AS (
  SELECT b.stay_id,
    ARRAY_AGG(IF(ch.charttime <= b.index_time, ch.creatinine, NULL) IGNORE NULLS ORDER BY ch.charttime DESC, ch.creatinine LIMIT 1)[SAFE_OFFSET(0)] kr0,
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
  QUALIFY ROW_NUMBER() OVER (PARTITION BY eb.stay_id ORDER BY h.t DESC, TO_JSON_STRING(STRUCT(h, c, s, k))) = 1
),
e_kr AS (
  SELECT eb.stay_id,
    ARRAY_AGG(IF(el.t <= eb.index_t, el.v, NULL) IGNORE NULLS ORDER BY el.t DESC, el.v LIMIT 1)[SAFE_OFFSET(0)] kr0,
    MAX(IF(el.t > eb.index_t, el.v, NULL)) kr_max72
  FROM eb JOIN el ON el.stay_id = eb.stay_id AND el.labname = 'creatinine' GROUP BY 1
)
SELECT 'MIMIC' db, b.stay_id, s.na2, s.cl2, s.hco32, s.k2, kr.kr0, kr.kr_max72
FROM b LEFT JOIN m_s s USING (stay_id) LEFT JOIN m_kr kr USING (stay_id)
UNION ALL
SELECT 'eICU', eb.stay_id, s.na2, s.cl2, s.hco32, s.k2, kr.kr0, kr.kr_max72
FROM eb LEFT JOIN e_s s USING (stay_id) LEFT JOIN e_kr kr USING (stay_id);
