-- Step 27: creates nagma_a40_v7_kaskad
-- Sensitivity analysis with albumin reference 4.0 g/dL: same statement as nagma_v7_kaskad.
-- Statement as executed for the analysis, with deterministic tie-breaking added to ROW_NUMBER and LIMIT 1 orderings.

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_kaskad` AS
SELECT f.*,
  CASE WHEN aki=1 THEN '01_aki' WHEN post_yagma=1 THEN '02_post_yagma' WHEN kbh=1 THEN '03_kbh' WHEN gis=1 THEN '04_gis'
       WHEN cl_kayit=1 THEN '05_klorur' WHEN ph=1 THEN '06_posthipo' WHEN dka=1 THEN '07_dka' WHEN ilac=1 THEN '08_ilac'
       WHEN uro=1 THEN '09_uro' WHEN periop THEN '10_periop' ELSE '11_ayirt_edilemeyen' END basamak7,
  (periop AND cl0 IS NOT NULL AND cl - cl0 >= 4) periop_cl4,
  CASE WHEN hco30 IS NULL THEN 'C_yok' WHEN hco30 >= 22 THEN 'A_normal' ELSE 'B_dusuk' END onceki7
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_flag` f;
