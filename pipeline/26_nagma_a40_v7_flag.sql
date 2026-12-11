-- Step 26: creates nagma_a40_v7_flag
-- Sensitivity analysis with albumin reference 4.0 g/dL: same statement as nagma_v7_flag.
-- Statement as executed for the analysis, with deterministic tie-breaking added to ROW_NUMBER and LIMIT 1 orderings.

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_flag` AS
SELECT e.db, e.stay_id, e.grup, e.periop, e.kalicilik, e.k_fenotip, e.idrar_ph, e.olum, e.na, e.cl, e.hco3, e.aag, e.laktat,
  e.na0_v7 na0, e.cl0_v7 cl0, e.hco30_v7 hco30, p.max_onceki_aag, p.max_onceki_lak,
  IF(e.b_ishal=1 OR e.b_stoma_cerrahi=1 OR e.b_laktuloz=1,1,0) gis,
  IF(e.d_kbh=1 OR e.d_diger_bobrek=1,1,0) kbh,
  e.f_posthipo ph,
  IF(e.a_salin=1 OR e.a_diger_klorur=1,1,0) cl_kayit,
  e.f_dka dka,
  IF(e.d_aki=1 OR e.aki_evre1=1 OR e.oliguri=1,1,0) aki,
  e.e_ilac ilac, e.c_uro uro,
  IF((p.max_onceki_aag > 12 AND p.max_onceki_aag - e.aag >= 4) OR (p.max_onceki_lak > 4 AND e.laktat IS NOT NULL AND e.laktat <= p.max_onceki_lak - 2), 1, 0) post_yagma
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_ek` e
LEFT JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v7_prior` p USING (db, stay_id);
