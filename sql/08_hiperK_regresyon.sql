-- Hiperkalemik NAGMA lojistik regresyonu, BigQuery ML. Proje YOUR_PROJECT, veri seti YOUR_DATASET. 10.12.2026
-- Veri seti: YOUR_DATASET.nagma_mimic_v2_hiperK_veri (iş: job_Y6PeL3qAPDW3P5jb0QvOLGwvk8Yr)

CREATE OR REPLACE MODEL `YOUR_PROJECT.YOUR_DATASET.nagma_hiperK_model1`
OPTIONS (model_type='LOGISTIC_REG', input_label_cols=['hiperK'], calculate_p_values=TRUE, category_encoding_method='DUMMY_ENCODING',
         data_split_method='NO_SPLIT', l1_reg=0, l2_reg=0, max_iterations=49, early_stop=FALSE) AS
SELECT hiperK, dm_komplikasyonsuz, dm_uzun_komplike, kreatinin, yas_10yil, glukoz_50mg, laktat
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_mimic_v2_hiperK_veri`
WHERE NOT model1_disi AND kreatinin IS NOT NULL AND glukoz_50mg IS NOT NULL AND laktat IS NOT NULL;

CREATE OR REPLACE MODEL `YOUR_PROJECT.YOUR_DATASET.nagma_hiperK_model1b`
OPTIONS (model_type='LOGISTIC_REG', input_label_cols=['hiperK'], calculate_p_values=TRUE, category_encoding_method='DUMMY_ENCODING',
         data_split_method='NO_SPLIT', l1_reg=0, l2_reg=0, max_iterations=49, early_stop=FALSE) AS
SELECT hiperK, dm_komplikasyonsuz, dm_uzun_komplike, kreatinin, kreatinin_ge15, yas_10yil, glukoz_50mg, laktat, kbh_kodu
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_mimic_v2_hiperK_veri`
WHERE NOT model1_disi AND kreatinin IS NOT NULL AND glukoz_50mg IS NOT NULL AND laktat IS NOT NULL;

CREATE OR REPLACE MODEL `YOUR_PROJECT.YOUR_DATASET.nagma_hiperK_model2`
OPTIONS (model_type='LOGISTIC_REG', input_label_cols=['hiperK'], calculate_p_values=TRUE, category_encoding_method='DUMMY_ENCODING',
         data_split_method='NO_SPLIT', l1_reg=0, l2_reg=0, max_iterations=49, early_stop=FALSE) AS
SELECT hiperK, dm_komplikasyonsuz, dm_uzun_komplike, kreatinin_ge15,
  dm_komplikasyonsuz * kreatinin_ge15 AS dm_komp_x_kr15, dm_uzun_komplike * kreatinin_ge15 AS dm_uzun_x_kr15,
  yas_10yil, glukoz_50mg, laktat, aki, ilac_tip4, kbh_kodu
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_mimic_v2_hiperK_veri`
WHERE kreatinin IS NOT NULL AND glukoz_50mg IS NOT NULL AND laktat IS NOT NULL;

-- Sonuçlar:
-- SELECT processed_input, EXP(weight) OR_, EXP(weight-1.96*standard_error) alt, EXP(weight+1.96*standard_error) ust, p_value
-- FROM ML.ADVANCED_WEIGHTS(MODEL `YOUR_PROJECT.YOUR_DATASET.nagma_hiperK_model1`);
