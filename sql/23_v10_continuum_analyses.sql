-- v10-01: Dört tamamlayıcı analiz. 10.12.2026
-- Tablolar: nagma_v10_veri (v9 + yaş, ameliyat alt grubu, 48 sa ölüm ve YB çıkışı), nagma_v10_model (açıklanamayan grup, şiddet verisi olanlar, n = 1.420).

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` AS
WITH mk AS (
  SELECT k.stay_id, k.index_time, k.icu_outtime, a.deathtime FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` k
  JOIN `physionet-data.mimiciv_3_1_hosp.admissions` a USING (hadm_id)),
ek AS (
  SELECT k.patientunitstayid stay_id, k.index_t, p.unitdischargeoffset, p.hospitaldischargeoffset, p.hospitaldischargestatus
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_kohort` k JOIN `physionet-data.eicu_crd.patient` p USING (patientunitstayid)),
t AS (
  SELECT 'MIMIC' db, stay_id,
    IF(deathtime IS NOT NULL AND deathtime < DATETIME_ADD(index_time, INTERVAL 48 HOUR), 1, 0) olum48,
    IF(icu_outtime < DATETIME_ADD(index_time, INTERVAL 48 HOUR), 1, 0) cikis48,
    DATETIME_DIFF(icu_outtime, index_time, MINUTE) / 60 yb_kalan_sa FROM mk
  UNION ALL
  SELECT 'eICU', stay_id,
    IF(hospitaldischargestatus = 'Expired' AND hospitaldischargeoffset < index_t + 2880, 1, 0),
    IF(unitdischargeoffset < index_t + 2880, 1, 0), (unitdischargeoffset - index_t) / 60 FROM ek)
SELECT v.*, e.yas, f.periop_cl4, f.periop_alt, t.olum48 AS olum48_, t.cikis48, t.yb_kalan_sa, f.kr_max72
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v9_analiz` v
JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v7_ek` e USING (db, stay_id)
JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v8_fenotip` f USING (db, stay_id)
LEFT JOIN t USING (db, stay_id);

-- A. Fencl-Stewart bileşenleri, hasta düzeyinde (Fencl/Story yaklaşımı):
-- BE_Na = 0,3 x (Na - 140); BE_Cl = 102 - Cl x 140/Na; BE_alb = 0,25 x (42 - albümin g/L); BE_lak = 1 - laktat; BE_UA = SBE - toplam.
-- BE_lak ve BE_UA yalnız laktatı ölçülenlerde. Fark: mikst - saf, Welch %95 GA.
WITH p AS (
 SELECT db, g, sbe, 0.3*(na-140) be_na, 102 - cl*140/na be_cl, 0.25*(42-10*albumin) be_alb, 1-lak be_lak,
   sbe - (0.3*(na-140) + 102 - cl*140/na + 0.25*(42-10*albumin) + (1-lak)) be_ua, lak IS NOT NULL lak_var
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` WHERE g IN ('1_acik_saf','2_acik_mikst')),
u AS (SELECT db, g, 'a_SBE' k, sbe v FROM p UNION ALL SELECT db,g,'b_BE_Na',be_na FROM p UNION ALL SELECT db,g,'c_BE_Cl',be_cl FROM p
 UNION ALL SELECT db,g,'d_BE_alb',be_alb FROM p UNION ALL SELECT db,g,'e_BE_lak',be_lak FROM p WHERE lak_var
 UNION ALL SELECT db,g,'f_BE_UA',be_ua FROM p WHERE lak_var UNION ALL SELECT db,g,'g_SBE_laktatlilar',sbe FROM p WHERE lak_var),
s AS (SELECT db, k, g, COUNT(v) n, AVG(v) m, VAR_SAMP(v) vr FROM u GROUP BY 1,2,3)
SELECT a.db, a.k, a.n n_saf, a.m saf, b.n n_mikst, b.m mikst, b.m-a.m fark,
 b.m-a.m-1.96*SQRT(a.vr/a.n+b.vr/b.n) alt, b.m-a.m+1.96*SQRT(a.vr/a.n+b.vr/b.n) ust
FROM s a JOIN s b ON a.db=b.db AND a.k=b.k AND a.g='1_acik_saf' AND b.g='2_acik_mikst';

-- B. AAG ve ölüm, açıklanamayan grup. Kısıtlı kübik spline (Harrell, 4 düğüm: AAG %5/%35/%65/%95 = 9,75/13,25/15,0/19,5),
-- 12'de kırılma (h12 = max(AAG - 12, 0)), ardışık modeller. Eksik laktat: medyanla (1,9) dolduruldu + eksiklik göstergesi.
CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` AS
WITH b AS (
 SELECT IF(db='eICU',1.0,0.0) eicu, CAST(olum AS INT64) olum, aag, CAST(yas AS FLOAT64) yas, siddet_z, sbe, CAST(vaso AS FLOAT64) vaso,
   COALESCE(lak, 1.9) lak_i, IF(lak IS NULL,1.0,0.0) lak_yok, lak, GREATEST(aag-12,0) h12
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` WHERE g IN ('1_acik_saf','2_acik_mikst') AND siddet_z IS NOT NULL)
SELECT *,
 (POW(GREATEST(aag-9.75,0),3) - POW(GREATEST(aag-15,0),3)*(19.5-9.75)/(19.5-15) + POW(GREATEST(aag-19.5,0),3)*(15-9.75)/(19.5-15))/POW(19.5-9.75,2) s1,
 (POW(GREATEST(aag-13.25,0),3) - POW(GREATEST(aag-15,0),3)*(19.5-13.25)/(19.5-15) + POW(GREATEST(aag-19.5,0),3)*(15-13.25)/(19.5-15))/POW(19.5-9.75,2) s2
FROM b;

DECLARE specs ARRAY<STRUCT<ad STRING, cols STRING>> DEFAULT [
 STRUCT('m1','aag, eicu'), STRUCT('m1s','aag, s1, s2, eicu'), STRUCT('m1h','aag, h12, eicu'),
 STRUCT('m2','aag, eicu, yas, siddet_z'), STRUCT('m3','aag, eicu, yas, siddet_z, lak_i, lak_yok, vaso'),
 STRUCT('m4','aag, eicu, yas, siddet_z, lak_i, lak_yok, vaso, sbe'), STRUCT('m4h','aag, h12, eicu, yas, siddet_z, lak_i, lak_yok, vaso, sbe'),
 STRUCT('m4s','aag, s1, s2, eicu, yas, siddet_z, lak_i, lak_yok, vaso, sbe')];
DECLARE i INT64 DEFAULT 0;
WHILE i < ARRAY_LENGTH(specs) DO
 EXECUTE IMMEDIATE FORMAT("""CREATE OR REPLACE MODEL `YOUR_PROJECT.YOUR_DATASET.nagma_v10_%s`
  OPTIONS(model_type='LOGISTIC_REG', input_label_cols=['olum'], calculate_p_values=TRUE, l1_reg=0, l2_reg=0,
          category_encoding_method='DUMMY_ENCODING', data_split_method='NO_SPLIT', max_iterations=50)
  AS SELECT olum, %s FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model`""", specs[OFFSET(i)].ad, specs[OFFSET(i)].cols);
 SET i = i + 1;
END WHILE;
-- Katsayılar: SELECT * FROM ML.ADVANCED_WEIGHTS(MODEL `YOUR_PROJECT.YOUR_DATASET.nagma_v10_m4`);

-- C. Açıklanamayan saf grup ile Cl artışı doğrulanan ameliyat hastaları (10a). Veri tabanı ve indeks zamanında (ilk 6 sa) tam eşleştirme,
-- yaş, şiddet_z ve SBE üzerinde standardize Öklid uzaklığıyla en yakın komşu, geri koymalı, kaliper 0,5.
WITH base AS (
 SELECT db, stay_id, g, periop_cl4, ilk6saat, yas, siddet_z, sbe, olum, hco3, hco32, cl, cl2, kr0, kr_max72,
  IF(hco32 IS NULL, NULL, IF(hco32>=22,1,0)) duz, hco32-hco3 dhco3, cl2-cl dcl,
  IF(kr0 IS NULL OR kr_max72 IS NULL, NULL, IF(kr_max72-kr0>=0.3 OR kr_max72>=1.5*kr0,1,0)) sonra_aki
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` WHERE siddet_z IS NOT NULL),
saf AS (SELECT * FROM base WHERE g='1_acik_saf'),
kon AS (SELECT * FROM base WHERE g='3_ameliyat' AND periop_cl4),
sd AS (SELECT STDDEV(yas) s_yas, STDDEV(siddet_z) s_sz, STDDEV(sbe) s_sbe FROM base),
es AS (
 SELECT s.db, s.stay_id sid, ARRAY_AGG(STRUCT(k.stay_id, SQRT(POW((s.yas-k.yas)/sd.s_yas,2)+POW((s.siddet_z-k.siddet_z)/sd.s_sz,2)+POW((s.sbe-k.sbe)/sd.s_sbe,2)) AS dist)
   ORDER BY SQRT(POW((s.yas-k.yas)/sd.s_yas,2)+POW((s.siddet_z-k.siddet_z)/sd.s_sz,2)+POW((s.sbe-k.sbe)/sd.s_sbe,2)) LIMIT 1)[OFFSET(0)] m
 FROM saf s CROSS JOIN sd JOIN kon k ON k.db=s.db AND k.ilk6saat=s.ilk6saat GROUP BY 1,2),
ciz AS (
 SELECT e.db, 'saf' kol, s.* EXCEPT(db) FROM es e JOIN saf s ON s.stay_id=e.sid AND s.db=e.db WHERE e.m.dist < 0.5
 UNION ALL
 SELECT e.db, 'ameliyat_cl4', k.* EXCEPT(db) FROM es e JOIN kon k ON k.stay_id=e.m.stay_id AND k.db=e.db WHERE e.m.dist < 0.5)
SELECT db, kol, COUNT(*) n, COUNT(DISTINCT stay_id) tekil, AVG(yas) yas, AVG(siddet_z) sz, AVG(sbe) sbe,
 COUNT(duz) olcumlu, AVG(duz) duzelme, AVG(dhco3) dhco3, AVG(dcl) dcl, AVG(sonra_aki) sonra_aki, AVG(olum) olum
FROM ciz GROUP BY 1,2;

-- D. 48 saatlik durum: düzeldi; sürüyor; ölçümden önce öldü; ölçümsüz, canlı YB'den çıktı; YB'de kaldı ama ölçüm yok.
SELECT db, g, COUNT(*) n, COUNTIF(hco32 >= 22) duzeldi, COUNTIF(hco32 < 22) devam,
 COUNTIF(hco32 IS NULL AND olum48_=1) olcum_oncesi_oldu,
 COUNTIF(hco32 IS NULL AND olum48_=0 AND cikis48=1) olcumsuz_canli_cikti,
 COUNTIF(hco32 IS NULL AND olum48_=0 AND cikis48=0) ybde_kaldi_olcum_yok
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` GROUP BY 1,2;
