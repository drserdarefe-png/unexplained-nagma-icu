-- Step 29: creates nagma_a40_v8_fenotip
-- Sensitivity analysis with albumin reference 4.0 g/dL: same statement as nagma_v8_fenotip.
-- Statement as executed for the analysis, with deterministic tie-breaking added to ROW_NUMBER and LIMIT 1 orderings.

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v8_fenotip` AS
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
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_kaskad` c
JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_ek` e USING (db, stay_id)
LEFT JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v8_seyir` s USING (db, stay_id);
