-- v8-01: NAGMA bileşenindeki tüm hastalarda indeks sonrası seyir. 10.12.2026
-- 24-48 sa penceresindeki son Na, Cl, HCO3, K; indeks kreatinini (indeksten önceki 24 sa içindeki son değer)
-- ve indeksten sonraki 72 sa içindeki en yüksek kreatinin (sonradan AKI: >= 0,3 mg/dL veya >= 1,5 kat artış).
CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v8_seyir` AS
WITH b AS (
  SELECT c.db, c.stay_id, k.hadm_id, k.index_time FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v7_kaskad` c
  JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` k USING (stay_id) WHERE c.db = 'MIMIC'
),
m_s AS (
  SELECT b.stay_id, ch.sodium na2, ch.chloride cl2, ch.bicarbonate hco32, ch.potassium k2
  FROM b JOIN `physionet-data.mimiciv_3_1_derived.chemistry` ch ON ch.hadm_id = b.hadm_id
   AND ch.bicarbonate IS NOT NULL AND ch.chloride IS NOT NULL AND ch.sodium IS NOT NULL
   AND ch.charttime BETWEEN DATETIME_ADD(b.index_time, INTERVAL 24 HOUR) AND DATETIME_ADD(b.index_time, INTERVAL 48 HOUR)
  QUALIFY ROW_NUMBER() OVER (PARTITION BY b.stay_id ORDER BY ch.charttime DESC) = 1
),
m_kr AS (
  SELECT b.stay_id,
    ARRAY_AGG(IF(ch.charttime <= b.index_time, ch.creatinine, NULL) IGNORE NULLS ORDER BY ch.charttime DESC LIMIT 1)[SAFE_OFFSET(0)] kr0,
    MAX(IF(ch.charttime > b.index_time, ch.creatinine, NULL)) kr_max72
  FROM b JOIN `physionet-data.mimiciv_3_1_derived.chemistry` ch ON ch.hadm_id = b.hadm_id AND ch.creatinine IS NOT NULL
   AND ch.charttime BETWEEN DATETIME_SUB(b.index_time, INTERVAL 24 HOUR) AND DATETIME_ADD(b.index_time, INTERVAL 72 HOUR)
  GROUP BY 1
),
eb AS (
  SELECT c.db, c.stay_id, k.index_t FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v7_kaskad` c
  JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_kohort` k ON k.patientunitstayid = c.stay_id WHERE c.db = 'eICU'
),
el AS (
  SELECT eb.stay_id, l.labresultoffset t, l.labname, l.labresult v FROM eb JOIN `physionet-data.eicu_crd.lab` l
   ON l.patientunitstayid = eb.stay_id AND l.labname IN ('sodium', 'chloride', 'bicarbonate', 'potassium', 'creatinine')
   AND l.labresult IS NOT NULL AND l.labresultoffset BETWEEN eb.index_t - 1440 AND eb.index_t + 4320
),
e_s AS (
  SELECT eb.stay_id, s.v na2, c.v cl2, h.v hco32, k.v k2
  FROM eb JOIN el h ON h.stay_id = eb.stay_id AND h.labname = 'bicarbonate' AND h.t BETWEEN eb.index_t + 1440 AND eb.index_t + 2880
  JOIN el c ON c.stay_id = eb.stay_id AND c.labname = 'chloride' AND c.t = h.t
  JOIN el s ON s.stay_id = eb.stay_id AND s.labname = 'sodium' AND s.t = h.t
  LEFT JOIN el k ON k.stay_id = eb.stay_id AND k.labname = 'potassium' AND k.t = h.t
  QUALIFY ROW_NUMBER() OVER (PARTITION BY eb.stay_id ORDER BY h.t DESC) = 1
),
e_kr AS (
  SELECT eb.stay_id,
    ARRAY_AGG(IF(el.t <= eb.index_t, el.v, NULL) IGNORE NULLS ORDER BY el.t DESC LIMIT 1)[SAFE_OFFSET(0)] kr0,
    MAX(IF(el.t > eb.index_t, el.v, NULL)) kr_max72
  FROM eb JOIN el ON el.stay_id = eb.stay_id AND el.labname = 'creatinine' GROUP BY 1
)
SELECT 'MIMIC' db, b.stay_id, s.na2, s.cl2, s.hco32, s.k2, kr.kr0, kr.kr_max72
FROM b LEFT JOIN m_s s USING (stay_id) LEFT JOIN m_kr kr USING (stay_id)
UNION ALL
SELECT 'eICU', eb.stay_id, s.na2, s.cl2, s.hco32, s.k2, kr.kr0, kr.kr_max72
FROM eb LEFT JOIN e_s s USING (stay_id) LEFT JOIN e_kr kr USING (stay_id);

-- v8-02: nagma_v8_fenotip (v7 kaskad + seyir). Seyir fenotipleri, hiyerarşik:
-- P0 24-48 sa ölçüm yok; P1 HCO3 >= 22 ve Cl indekse göre >= 3 düştü; P2 HCO3 >= 22, Cl düşmeden;
-- P3 HCO3 < 22 sürüyor ve 72 sa içinde sonradan AKI (kreatinin >= 0,3 veya >= 1,5 kat); P4 sürüyor, K > 5 (24-48 sa K, yoksa indeks K);
-- P5 sürüyor, K < 3,5; P6 sürüyor, K normal.
-- Ameliyat basamağı alt grupları: 10a YB öncesi değere göre Cl >= 4 artışı doğrulanan; 10b önceki değeri olup Cl artmayan; 10c önceki değer yok.
-- Belgelenmiş klorürlü sıvı alan ameliyat hastaları 5. basamakta ayrıldığı için 10. basamakta bu alt grup boştur.
-- Gizli klorür yükü (MIMIC): indeksi YB'nin ilk 6 saatinden sonra olanlarda v3 maruziyet tablosundaki cl_mmol_kg_72s (indeks öncesi 72 sa).
-- Üç senaryolu açıklanamayan oran: kayıtlı nedeni yok; + yalnız Cl artışı doğrulanan ameliyat hastaları ayrılır; + tüm ameliyat hastaları ayrılır.
