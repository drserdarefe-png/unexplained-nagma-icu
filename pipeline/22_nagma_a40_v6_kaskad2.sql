-- Step 22: creates nagma_a40_v6_kaskad2
-- Sensitivity analysis with albumin reference 4.0 g/dL: same statement as nagma_v6_kaskad2.
-- Statement as executed for the analysis, with deterministic tie-breaking added to ROW_NUMBER and LIMIT 1 orderings.

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v6_kaskad2` AS
WITH ms AS (
  SELECT k.stay_id, s.curr_service
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` k
  JOIN `physionet-data.mimiciv_3_1_hosp.services` s ON s.hadm_id = k.hadm_id AND s.transfertime <= DATETIME_ADD(k.icu_intime, INTERVAL 1 HOUR)
  QUALIFY ROW_NUMBER() OVER (PARTITION BY k.stay_id ORDER BY s.transfertime DESC, TO_JSON_STRING(s)) = 1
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
