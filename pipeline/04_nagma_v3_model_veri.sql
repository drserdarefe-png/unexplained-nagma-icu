-- Step 4: creates nagma_v3_model_veri
-- MIMIC-IV analysis variables joined from the cohort, exposure and creatinine tables.
-- Statement as executed for the analysis, with deterministic tie-breaking added to ROW_NUMBER and LIMIT 1 orderings.

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v3_model_veri` AS
SELECT m.stay_id, m.grup, m.yb_gelisen,
  IF(m.grup = 'saf_nagma', 1, 0) AS saf_nagma,
  IF(m.grup IN ('saf_nagma','yagma_esl_nagma'), 1, 0) AS nagma_bileseni,
  IF(m.kalium > 5, 1, 0) AS hiperK,
  CAST(m.a_salin_2L AS INT64) a_salin, CAST(m.a_hipertonik OR m.a_tpn OR m.a_klorur_ilac AS INT64) a_diger_klorur,
  CAST(m.b_ishal AS INT64) b_ishal, CAST(m.b_stoma OR m.b_fistul OR m.b_rezeksiyon_malabs OR m.b_pankreas_safra OR m.b_iibh AS INT64) b_stoma_cerrahi,
  CAST(m.b_laktuloz AS INT64) b_laktuloz, CAST(m.c_uriner_diversiyon AS INT64) c_uro,
  CAST(m.d_kbh AS INT64) d_kbh, CAST(m.d_nakil OR m.d_obstruktif OR m.d_rta_icd OR m.d_paraprotein OR m.d_otoimmun OR m.d_adrenal OR m.d_orak_hucre AS INT64) d_diger_bobrek,
  CAST(m.d_aki AS INT64) d_aki,
  CAST(m.e_ka_inh OR m.e_tip4 OR m.e_tubul_toks AS INT64) e_ilac,
  CAST(m.f_dka AS INT64) f_dka, CAST(m.f_posthipokapni AS INT64) f_posthipo,
  m.cl_mmol_kg_72s, m.kilo,
  IF(m.index_time < DATETIME_ADD(m.icu_intime, INTERVAL 6 HOUR), 1, 0) AS ilk6saat,
  e.admission_age / 10 AS yas_10, IF(e.gender = 'F', 1, 0) AS kadin,
  e.dm_kat, IF(e.dm_kat = '1_DM_komplikasyonsuz', 1, 0) AS dm_komp_siz, IF(e.dm_kat = '2_DM_uzun_komplike', 1, 0) AS dm_uzun,
  e.bazal_kr, e.bazal_egfr, e.indeks_kr, e.glucose / 50 AS glukoz_50, e.lactate AS laktat
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_maruziyet` m
JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v3_dm_egfr` e USING (stay_id);
