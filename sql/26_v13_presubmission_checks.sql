-- NAGMA v13: gönderim öncesi kontroller (S5 eşleştirilmiş sonuçlar, ölüm paydaları, S8, S9, tübüler aday sayısı)
-- Proje: YOUR_PROJECT, veri kümesi: YOUR_DATASET. Yalnızca toplu sayım üretir; hasta düzeyinde çıktı yok.
-- Ön koşul tablolar: nagma_v8_fenotip, nagma_a40_v8_fenotip, nagma_v10_veri, nagma_v11_eslesme, nagma_v11_sivi, nagma_v12_model

-- 1) Table S5: her sonuç yalnız iki üyesi de ölçülmüş çiftlerde; grup değerleri ve fark aynı çiftlerden.
--    95% CI tekrar kullanılan kontrollere (kon_id) göre kümelenmiş.
WITH v AS (
  SELECT v.*, IF(hco32 IS NULL, NULL, IF(hco32 >= 22, 1, 0)) duz, hco32 - hco3 dhco3, cl2 - cl dcl,
    IF(kr0 IS NULL OR kr_max72 IS NULL, NULL, IF(kr_max72 - kr0 >= 0.3 OR kr_max72 >= 1.5 * kr0, 1, 0)) sonra_aki,
    s.net_kg
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` v
  LEFT JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v11_sivi` s ON v.db = 'MIMIC' AND s.stay_id = v.stay_id),
p0 AS (
  SELECT e.db, e.kon_id, [
    STRUCT('1_duzelme' AS olcut, CAST(a.duz AS FLOAT64) AS x, CAST(b.duz AS FLOAT64) AS c),
    STRUCT('2_dHCO3', a.dhco3, b.dhco3), STRUCT('3_dCl', a.dcl, b.dcl),
    STRUCT('4_sonra_aki', CAST(a.sonra_aki AS FLOAT64), CAST(b.sonra_aki AS FLOAT64)),
    STRUCT('5_olum', CAST(a.olum AS FLOAT64), CAST(b.olum AS FLOAT64)),
    STRUCT('6_net_kg', a.net_kg, b.net_kg)] arr
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v11_eslesme` e
  JOIN v a ON a.db = e.db AND a.stay_id = e.saf_id
  JOIN v b ON b.db = e.db AND b.stay_id = e.kon_id),
p AS (SELECT p0.db, p0.kon_id, z.olcut, z.x, z.c, z.x - z.c d FROM p0, UNNEST(p0.arr) z WHERE z.x IS NOT NULL AND z.c IS NOT NULL),
m AS (SELECT db, olcut, COUNT(*) n, AVG(x) mx, AVG(c) mc, AVG(d) md, COUNT(DISTINCT kon_id) g, SUM(x) sx, SUM(c) sc FROM p GROUP BY 1, 2),
cc AS (SELECT p.db, p.olcut, p.kon_id, SUM(p.d - m.md) r FROM p JOIN m USING (db, olcut) GROUP BY 1, 2, 3)
SELECT m.db, m.olcut, m.n ciftler, m.sx toplam_saf, m.sc toplam_kontrol,
  ROUND(m.mx, 3) saf, ROUND(m.mc, 3) kontrol, ROUND(m.md, 3) fark,
  ROUND(m.md - 1.96 * SQRT(m.g / (m.g - 1) * SUM(cc.r * cc.r)) / m.n, 3) alt,
  ROUND(m.md + 1.96 * SQRT(m.g / (m.g - 1) * SUM(cc.r * cc.r)) / m.n, 3) ust
FROM m JOIN cc USING (db, olcut)
GROUP BY m.db, m.olcut, m.n, m.sx, m.sc, m.mx, m.mc, m.md, m.g
ORDER BY 1 DESC, 2;

-- 2) Ölüm payları ve paydaları (olum NULL = taburculuk durumu bilinmiyor; yalnız eICU-CRD'de var)
WITH f AS (SELECT db, basamak7, grup, olum FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v8_fenotip`)
SELECT db, 'NAGMA_bileseni' g, COUNT(*) n, COUNTIF(olum IS NOT NULL) payda, COUNTIF(olum = 1) olen, COUNTIF(olum IS NULL) bilinmiyor FROM f GROUP BY 1
UNION ALL SELECT db, 'aciklanamayan', COUNT(*), COUNTIF(olum IS NOT NULL), COUNTIF(olum = 1), COUNTIF(olum IS NULL) FROM f WHERE basamak7 = '11_ayirt_edilemeyen' GROUP BY 1
UNION ALL SELECT db, 'aciklanamayan_saf', COUNT(*), COUNTIF(olum IS NOT NULL), COUNTIF(olum = 1), COUNTIF(olum IS NULL) FROM f WHERE basamak7 = '11_ayirt_edilemeyen' AND grup = 'saf_nagma' GROUP BY 1
UNION ALL SELECT db, 'aciklanamayan_mikst', COUNT(*), COUNTIF(olum IS NOT NULL), COUNTIF(olum = 1), COUNTIF(olum IS NULL) FROM f WHERE basamak7 = '11_ayirt_edilemeyen' AND grup != 'saf_nagma' GROUP BY 1
UNION ALL SELECT db, 'a40_aciklanamayan_saf', COUNT(*), COUNTIF(olum IS NOT NULL), COUNTIF(olum = 1), COUNTIF(olum IS NULL) FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v8_fenotip` WHERE basamak7 = '11_ayirt_edilemeyen' AND grup = 'saf_nagma' GROUP BY 1
UNION ALL SELECT db, 'a40_aciklanamayan_mikst', COUNT(*), COUNTIF(olum IS NOT NULL), COUNTIF(olum = 1), COUNTIF(olum IS NULL) FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v8_fenotip` WHERE basamak7 = '11_ayirt_edilemeyen' AND grup != 'saf_nagma' GROUP BY 1
UNION ALL SELECT db, 'model_kohortu', COUNT(*), COUNTIF(olum IS NOT NULL), SUM(olum), 0 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v12_model` GROUP BY 1
ORDER BY 1 DESC, 2;

-- 3) Table S8 ve Figure 2 alt kısmı: YB öncesi bikarbonata göre (son değer, 1-72 sa önce)
WITH b AS (
  SELECT db, grup, hco30, cl0, na0, hco3, cl, na, hco32, seyir, olum,
    CASE WHEN onceki7 = 'A_normal' THEN 'A_normal' WHEN onceki7 = 'B_dusuk' THEN 'B_dusuk' ELSE 'C_yok' END k
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v8_fenotip` WHERE basamak7 = '11_ayirt_edilemeyen')
SELECT db, k, COUNT(*) n, COUNTIF(grup = 'saf_nagma') saf,
  ROUND(AVG(hco30), 1) hco30, ROUND(AVG(hco3), 1) hco3_idx, ROUND(AVG(hco3 - hco30), 1) d_hco3,
  ROUND(AVG(cl - cl0), 1) d_cl, ROUND(AVG(na - na0), 1) d_na,
  COUNTIF(cl - cl0 >= 3 AND ABS(na - na0) < 3) cl_art_na_sabit,
  COUNTIF(na - na0 <= -3 AND ABS(cl - cl0) < 3) na_dus_cl_sabit,
  COUNTIF(cl - cl0 >= 3 AND na - na0 <= -3) ikisi,
  COUNTIF(cl0 IS NOT NULL AND NOT ((cl - cl0 >= 3 AND ABS(na - na0) < 3) OR (na - na0 <= -3 AND ABS(cl - cl0) < 3) OR (cl - cl0 >= 3 AND na - na0 <= -3))) diger,
  COUNTIF(hco32 IS NOT NULL) olculen, COUNTIF(hco32 >= 22) duzeldi, COUNTIF(hco32 < 22) suruyor,
  COUNTIF(seyir IN ('P4_suruyor_hiperK', 'P5_suruyor_hipoK')) suruyor_K_anormal_aki_yok,
  COUNTIF(seyir = 'P3_suruyor_sonradan_AKI') suruyor_sonradan_aki,
  COUNTIF(olum IS NOT NULL) olum_payda, COUNTIF(olum = 1) olen
FROM b GROUP BY 1, 2 ORDER BY 1 DESC, 2;

-- 4) Table S9: 24-48 sa sınıf geçişleri (izlem AAG'si indeks albüminiyle)
WITH s AS (
  SELECT db, g, CASE
    WHEN hco32 IS NULL AND olum48_ = 1 THEN '0a_olcum_oncesi_olum'
    WHEN hco32 IS NULL AND cikis48 = 1 THEN '0b_olcumsuz_canli_cikis'
    WHEN hco32 IS NULL THEN '0c_ybde_olcumsuz'
    WHEN hco32 >= 22 THEN '1_duzeldi'
    WHEN aag2 <= 12 THEN '2_izole_NAGMA'
    WHEN SAFE_DIVIDE(aag2 - 12, 24 - hco32) < 0.8 THEN '3_mikst'
    ELSE '4_yalniz_YAGMA' END d
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` WHERE g IN ('1_acik_saf', '2_acik_mikst'))
SELECT db, g, d, COUNT(*) n FROM s GROUP BY 1, 2, 3 ORDER BY 1 DESC, 2, 3;

-- 5) Tübüler aday sayısı (süren asidoz, K <3.5 veya >5.0, sonradan AKI yok): albümin 4.5 ve 4.0
SELECT 'a45' ref, db, COUNTIF(seyir IN ('P4_suruyor_hiperK', 'P5_suruyor_hipoK')) tubuler, COUNT(*) n
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v8_fenotip` WHERE basamak7 = '11_ayirt_edilemeyen' GROUP BY 1, 2
UNION ALL
SELECT 'a40', db, COUNTIF(seyir IN ('P4_suruyor_hiperK', 'P5_suruyor_hipoK')), COUNT(*)
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v8_fenotip` WHERE basamak7 = '11_ayirt_edilemeyen' GROUP BY 1, 2
ORDER BY 1, 2;
