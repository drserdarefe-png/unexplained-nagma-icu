-- v4-01: Hasta bazlı yeniden sınıflama (ham AG -> AAG), albümin katsayısı duyarlılığı (2,0 / 2,5 / 3,0),
-- saf YAGMA içinde delta > 2 (eşlik eden metabolik alkaloz olasılığı). 10.12.2026
-- Kural: Kan Gazı 1.4.4+19 (yüksek > 12, düşük < 8, eşlik eden NAGMA delta < 0,8).
-- Tablo adı @T yerine nagma_v3_kohort (MIMIC) veya nagma_eicu_kohort (eICU) yazılarak iki kez çalıştırıldı.
CREATE TEMP FUNCTION sinif(ag FLOAT64, hco3 FLOAT64) AS (
  CASE WHEN ag > 12 AND (ag - 12) / (24 - hco3) < 0.8 THEN '2_eslik_eden'
       WHEN ag > 12 THEN '1_saf_yagma'
       WHEN ag < 8 THEN '4_lagma' ELSE '3_saf_nagma' END);

-- 1) Yeniden sınıflama matrisi
SELECT sinif(ag_ham, hco3) AS ham_ag, sinif(aag, hco3) AS aag_sinif, COUNT(*) n
FROM `YOUR_PROJECT.YOUR_DATASET.@T` WHERE akis = '9_analiz' GROUP BY 1, 2 ORDER BY 1, 2;

-- 2) Albümin katsayısı duyarlılığı
SELECT k, sinif(ag_ham + k * (4.5 - albumin), hco3) AS s, COUNT(*) n
FROM `YOUR_PROJECT.YOUR_DATASET.@T`, UNNEST([2.0, 2.5, 3.0]) k
WHERE akis = '9_analiz' GROUP BY 1, 2 ORDER BY 1, 2;

-- 3) Saf YAGMA içinde delta oranı > 2
SELECT COUNTIF((aag - 12) / (24 - hco3) > 2) n_delta2, COUNT(*) n
FROM `YOUR_PROJECT.YOUR_DATASET.@T` WHERE akis = '9_analiz' AND grup = 'saf_yagma';
