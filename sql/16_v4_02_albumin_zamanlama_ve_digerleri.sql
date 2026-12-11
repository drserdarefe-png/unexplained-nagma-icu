-- v4-02: Aynı hastada albümin zamanlaması (referans: indeks ±2 sa albümini), albümin ölçülen/ölçülmeyen ve
-- solunumsal alkaloz duyarlılığı, ishal × laktat × AKI ayrıştırması, YB'de gelişen (214) ve ≥72 sa (297) farkı. 10.12.2026
CREATE TEMP FUNCTION sinif(ag FLOAT64, hco3 FLOAT64) AS (
  CASE WHEN ag > 12 AND (ag - 12) / (24 - hco3) < 0.8 THEN 'E'
       WHEN ag > 12 THEN 'Y' WHEN ag < 8 THEN 'L' ELSE 'N' END);

-- A) MIMIC: aynı hastada zaman dilimlerine göre albümin
WITH k AS (SELECT stay_id, hadm_id, index_time, ag_ham, hco3 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` WHERE akis IN ('8_albumin_yok','9_analiz')),
al AS (
  SELECT k.stay_id, c.albumin, DATETIME_DIFF(c.charttime, k.index_time, MINUTE)/60 AS h, k.ag_ham, k.hco3
  FROM k JOIN `physionet-data.mimiciv_3_1_derived.chemistry` c ON c.hadm_id=k.hadm_id AND c.albumin IS NOT NULL
   AND ABS(DATETIME_DIFF(c.charttime, k.index_time, MINUTE)) <= 4320),
b AS (
  SELECT *, CASE WHEN ABS(h)<=2 THEN '0_ref'
    ELSE CONCAT(IF(h<0,'once_','sonra_'), CASE WHEN ABS(h)<=6 THEN '2-6' WHEN ABS(h)<=12 THEN '6-12' WHEN ABS(h)<=24 THEN '12-24' WHEN ABS(h)<=48 THEN '24-48' ELSE '48-72' END) END bin
  FROM al QUALIFY ROW_NUMBER() OVER (PARTITION BY stay_id, bin ORDER BY ABS(h))=1),
r AS (SELECT stay_id, albumin ra, sinif(ag_ham+2.5*(4.5-albumin),hco3) rs FROM b WHERE bin='0_ref')
SELECT b.bin, COUNT(*) n, ROUND(AVG(b.albumin-r.ra),2) ort_fark,
  ROUND(100*COUNTIF(sinif(b.ag_ham+2.5*(4.5-b.albumin),b.hco3)!=r.rs)/COUNT(*),1) sinif_degisim_yuzde,
  ROUND(100*COUNTIF(r.rs='N')/COUNT(*),1) ref_safN,
  ROUND(100*COUNTIF(sinif(b.ag_ham+2.5*(4.5-b.albumin),b.hco3)='N')/COUNT(*),1) bin_safN
FROM b JOIN r USING(stay_id) WHERE b.bin!='0_ref' GROUP BY 1 ORDER BY 1;
-- eICU: aynı sorgu; kaynak eicu_crd.lab (labname='albumin'), zaman = labresultoffset - index_t (dakika).

-- B) Albümin ölçülen / ölçülmeyen ve solunumsal alkaloz grubu (akis 7, 8, 9): yaş, HCO3, pH, laktat, ham AG, sınıf dağılımı
-- C) ishal × laktat (≤2 / >2 / ölçülmemiş) × AKI hücrelerinde NAGMA bileşeni ve saf NAGMA yüzdesi (model_veri tabloları)
-- D) MIMIC: indeks ≥ 72 sa (297) ile YB'de gelişen (214) farkı = öncesinde HCO3 ≥ 22 gaz şartı (83 hasta)
