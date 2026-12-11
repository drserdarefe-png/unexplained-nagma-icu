-- NAGMA v3 modelleri (BigQuery ML, lojistik, p değerli). 10.12.2026
CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v3_model_veri` AS
SELECT m.stay_id, m.grup, m.yb_gelisen,
  IF(m.grup = 'saf_nagma', 1, 0) AS saf_nagma,
  IF(m.grup IN ('saf_nagma','yagma_esl_nagma'), 1, 0) AS nagma_bileseni,
  IF(m.kalium > 5, 1, 0) AS hiperK,
  CAST(m.a_salin_2L AS INT64) a_salin, CAST(m.a_hipertonik OR m.a_tpn OR m.a_klorur_ilac AS INT64) a_diger_klorur,
  CAST(m.b_ishal AS INT64) b_ishal, CAST(m.b_stoma OR m.b_fistul OR m.b_rezeksiyon_malabs OR m.b_pankreas_safra OR m.b_iibh AS INT64) b_stoma_cerrahi,
  CAST(m.b_laktuloz AS INT64) b_laktuloz, CAST(m.c_uriner_diversiyon AS INT64) c_uro,
  CAST(m.d_kbh AS INT64) d_kbh, CAST(m.d_nakil OR m.d_obstruktif OR m.d_rta_icd OR m.d_paraprotein OR m.d_otoimmun OR m.d_adrenal OR m.d_orak_hucre AS INT64) d_diger_bobrek,
  CAST(m.d_aki AS INT64) d_aki, CAST(m.e_ka_inh OR m.e_tip4 OR m.e_tubul_toks AS INT64) e_ilac,
  CAST(m.f_dka AS INT64) f_dka, CAST(m.f_posthipokapni AS INT64) f_posthipo,
  m.cl_mmol_kg_72s, m.kilo,
  IF(m.index_time < DATETIME_ADD(m.icu_intime, INTERVAL 6 HOUR), 1, 0) AS ilk6saat,
  e.admission_age / 10 AS yas_10, IF(e.gender = 'F', 1, 0) AS kadin,
  e.dm_kat, IF(e.dm_kat = '1_DM_komplikasyonsuz', 1, 0) AS dm_komp_siz, IF(e.dm_kat = '2_DM_uzun_komplike', 1, 0) AS dm_uzun,
  e.bazal_kr, e.bazal_egfr, e.indeks_kr, e.glucose / 50 AS glukoz_50, e.lactate AS laktat
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_maruziyet` m
JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v3_dm_egfr` e USING (stay_id);

-- Model 1: saf NAGMA (1) ile saf YAGMA (0); laktat bilerek yok (AG'nin bileşeni, döngüsel olur)
CREATE OR REPLACE MODEL `YOUR_PROJECT.YOUR_DATASET.nagma_v3_m1_nagma_vs_yagma`
OPTIONS (model_type='LOGISTIC_REG', input_label_cols=['saf_nagma'], calculate_p_values=TRUE, category_encoding_method='DUMMY_ENCODING',
         data_split_method='NO_SPLIT', l1_reg=0, l2_reg=0, max_iterations=49, early_stop=FALSE) AS
SELECT saf_nagma, a_salin, a_diger_klorur, b_ishal, b_stoma_cerrahi, b_laktuloz, c_uro, d_kbh, d_diger_bobrek, d_aki,
  e_ilac, f_dka, f_posthipo, ilk6saat, yas_10, kadin, dm_komp_siz, dm_uzun
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_model_veri` WHERE grup IN ('saf_nagma','saf_yagma');

-- Model 1b: NAGMA bileşeni (saf + eşlik eden) ile saf YAGMA
CREATE OR REPLACE MODEL `YOUR_PROJECT.YOUR_DATASET.nagma_v3_m1b_bilesen_vs_yagma`
OPTIONS (model_type='LOGISTIC_REG', input_label_cols=['nagma_bileseni'], calculate_p_values=TRUE, category_encoding_method='DUMMY_ENCODING',
         data_split_method='NO_SPLIT', l1_reg=0, l2_reg=0, max_iterations=49, early_stop=FALSE) AS
SELECT nagma_bileseni, a_salin, a_diger_klorur, b_ishal, b_stoma_cerrahi, b_laktuloz, c_uro, d_kbh, d_diger_bobrek, d_aki,
  e_ilac, f_dka, f_posthipo, ilk6saat, yas_10, kadin, dm_komp_siz, dm_uzun
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_model_veri` WHERE grup != 'lagma';

-- Model 2: hiperkalemi, havuz (NAGMA bileşeni + saf YAGMA), DM × NAGMA etkileşimi; DKA, AKI, tip 4/tübül ilaç dışlı; bazal eGFR gerekli
CREATE OR REPLACE MODEL `YOUR_PROJECT.YOUR_DATASET.nagma_v3_m2_havuz_etkilesim`
OPTIONS (model_type='LOGISTIC_REG', input_label_cols=['hiperK'], calculate_p_values=TRUE, category_encoding_method='DUMMY_ENCODING',
         data_split_method='NO_SPLIT', l1_reg=0, l2_reg=0, max_iterations=49, early_stop=FALSE) AS
SELECT hiperK, dm_komp_siz, dm_uzun, nagma_bileseni, dm_uzun * nagma_bileseni AS dm_uzun_x_nagma, dm_komp_siz * nagma_bileseni AS dm_komp_x_nagma,
  bazal_egfr / 10 AS egfr_10, glukoz_50, laktat, yas_10
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_model_veri`
WHERE grup != 'lagma' AND f_dka = 0 AND d_aki = 0 AND e_ilac = 0
  AND bazal_egfr IS NOT NULL AND glukoz_50 IS NOT NULL AND laktat IS NOT NULL;
-- Model 2 tabakalı: aynı değişkenler (etkileşimsiz) yalnız NAGMA bileşeninde (nagma_v3_m2_nagma) ve yalnız saf YAGMA'da (nagma_v3_m2_yagma)
