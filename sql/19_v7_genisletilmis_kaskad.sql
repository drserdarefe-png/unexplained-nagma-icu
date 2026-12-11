-- v7-01: NAGMA bileşeni hastalarına ek basamak değişkenleri. 10.12.2026
-- post_yagma: indeksten 72 sa ile 1 sa öncesi arasında (YB öncesi dahil) AAG > 12 ve HCO3 < 22 olan bir ölçüm
--             (AAG, o ölçümün Na-Cl-HCO3 değeri + 2,5 x (4,5 - indeks albümini)) VEYA laktat > 4 mmol/L.
-- aki_evre1: MIMIC KDIGO evre >= 1 (kreatinin veya idrar) indeks öncesi 48 sa; eICU 48 sa içinde kreatinin artışı >= 0,3 mg/dL
--            veya en yüksek >= 1,5 x 7 günlük en düşük (eICU'da idrar çıkışı kullanılmadı).
-- cl0 / na0 / hco30: YB girişinden 1-72 sa önceki son değerler (v6 ile aynı pencere).
CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v7_ek` AS
WITH b AS (
  SELECT c.*, k.hadm_id, k.index_time, k.icu_intime FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v6_kaskad2` c
  JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` k USING (stay_id) WHERE c.db = 'MIMIC'
),
m_ch AS (
  SELECT b.stay_id,
    MAX(IF(ch.charttime < DATETIME_SUB(b.index_time, INTERVAL 1 HOUR) AND ch.bicarbonate < 22
           AND ch.sodium - ch.chloride - ch.bicarbonate + 2.5 * (4.5 - b.albumin) > 12, 1, 0)) AS onceki_yagma
  FROM b JOIN `physionet-data.mimiciv_3_1_derived.chemistry` ch ON ch.hadm_id = b.hadm_id
   AND ch.charttime BETWEEN DATETIME_SUB(b.index_time, INTERVAL 72 HOUR) AND b.index_time
   AND ch.sodium IS NOT NULL AND ch.chloride IS NOT NULL AND ch.bicarbonate IS NOT NULL
  GROUP BY 1
),
m_lac AS (
  SELECT b.stay_id, MAX(IF(g.lactate > 4, 1, 0)) AS onceki_laktat4
  FROM b JOIN `physionet-data.mimiciv_3_1_derived.bg` g ON g.hadm_id = b.hadm_id AND g.lactate IS NOT NULL
   AND g.charttime BETWEEN DATETIME_SUB(b.index_time, INTERVAL 72 HOUR) AND DATETIME_SUB(b.index_time, INTERVAL 1 HOUR)
  GROUP BY 1
),
m_kd AS (
  SELECT b.stay_id, MAX(IF(kd.aki_stage >= 1, 1, 0)) AS aki_evre1, MAX(IF(kd.aki_stage_uo >= 1, 1, 0)) AS oliguri
  FROM b JOIN `physionet-data.mimiciv_3_1_derived.kdigo_stages` kd ON kd.stay_id = b.stay_id
   AND kd.charttime BETWEEN DATETIME_SUB(b.index_time, INTERVAL 48 HOUR) AND b.index_time
  GROUP BY 1
),
m_pre AS (
  SELECT b.stay_id, ch.sodium AS na0, ch.chloride AS cl0, ch.bicarbonate AS hco30
  FROM b JOIN `physionet-data.mimiciv_3_1_derived.chemistry` ch ON ch.hadm_id = b.hadm_id
   AND ch.sodium IS NOT NULL AND ch.chloride IS NOT NULL AND ch.bicarbonate IS NOT NULL
   AND ch.charttime BETWEEN DATETIME_SUB(b.icu_intime, INTERVAL 72 HOUR) AND DATETIME_SUB(b.icu_intime, INTERVAL 1 HOUR)
  QUALIFY ROW_NUMBER() OVER (PARTITION BY b.stay_id ORDER BY ch.charttime DESC) = 1
),
mm AS (
  SELECT b.db, b.stay_id, IFNULL(ch.onceki_yagma, 0) onceki_yagma, IFNULL(l.onceki_laktat4, 0) onceki_laktat4,
    IFNULL(kd.aki_evre1, 0) aki_evre1, IFNULL(kd.oliguri, 0) oliguri, p.na0, p.cl0, p.hco30
  FROM b LEFT JOIN m_ch ch USING (stay_id) LEFT JOIN m_lac l USING (stay_id) LEFT JOIN m_kd kd USING (stay_id) LEFT JOIN m_pre p USING (stay_id)
),
eb AS (
  SELECT c.*, k.index_t FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v6_kaskad2` c
  JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_kohort` k ON k.patientunitstayid = c.stay_id WHERE c.db = 'eICU'
),
el AS (
  SELECT l.patientunitstayid, l.labresultoffset t, l.labname, l.labresult v FROM `physionet-data.eicu_crd.lab` l
  JOIN eb ON eb.stay_id = l.patientunitstayid
  WHERE l.labname IN ('sodium', 'chloride', 'bicarbonate', 'lactate', 'creatinine') AND l.labresult IS NOT NULL
    AND l.labresultoffset BETWEEN LEAST(eb.index_t - 10080, -4320) AND eb.index_t
),
e_trip AS (
  SELECT eb.stay_id, s.t, s.v na, c.v cl, h.v hco3
  FROM eb JOIN el s ON s.patientunitstayid = eb.stay_id AND s.labname = 'sodium'
  JOIN el c ON c.patientunitstayid = eb.stay_id AND c.labname = 'chloride' AND c.t = s.t
  JOIN el h ON h.patientunitstayid = eb.stay_id AND h.labname = 'bicarbonate' AND h.t = s.t
),
e_ch AS (
  SELECT eb.stay_id, MAX(IF(tr.t BETWEEN eb.index_t - 4320 AND eb.index_t - 60 AND tr.hco3 < 22
                            AND tr.na - tr.cl - tr.hco3 + 2.5 * (4.5 - eb.albumin) > 12, 1, 0)) onceki_yagma
  FROM eb JOIN e_trip tr USING (stay_id) GROUP BY 1
),
e_lac AS (
  SELECT eb.stay_id, MAX(IF(el.v > 4, 1, 0)) onceki_laktat4 FROM eb JOIN el ON el.patientunitstayid = eb.stay_id
   AND el.labname = 'lactate' AND el.t BETWEEN eb.index_t - 4320 AND eb.index_t - 60 GROUP BY 1
),
e_kr AS (
  SELECT eb.stay_id,
    MAX(IF(el.t >= eb.index_t - 2880, el.v, NULL)) kr_max48, MIN(IF(el.t >= eb.index_t - 2880, el.v, NULL)) kr_min48, MIN(el.v) kr_min7g
  FROM eb JOIN el ON el.patientunitstayid = eb.stay_id AND el.labname = 'creatinine' GROUP BY 1
),
e_pre AS (
  SELECT eb.stay_id, tr.na na0, tr.cl cl0, tr.hco3 hco30 FROM eb JOIN e_trip tr USING (stay_id)
  WHERE tr.t BETWEEN -4320 AND -60
  QUALIFY ROW_NUMBER() OVER (PARTITION BY eb.stay_id ORDER BY tr.t DESC) = 1
),
ee AS (
  SELECT eb.db, eb.stay_id, IFNULL(ch.onceki_yagma, 0), IFNULL(l.onceki_laktat4, 0),
    IF(kr.kr_max48 - kr.kr_min48 >= 0.3 OR kr.kr_max48 >= 1.5 * kr.kr_min7g, 1, 0), 0, p.na0, p.cl0, p.hco30
  FROM eb LEFT JOIN e_ch ch USING (stay_id) LEFT JOIN e_lac l USING (stay_id) LEFT JOIN e_kr kr USING (stay_id) LEFT JOIN e_pre p USING (stay_id)
)
SELECT c.*, x.onceki_yagma, x.onceki_laktat4, x.aki_evre1, x.oliguri, x.na0 AS na0_v7, x.cl0 AS cl0_v7, x.hco30 AS hco30_v7
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v6_kaskad2` c
JOIN (SELECT * FROM mm UNION ALL SELECT * FROM ee) x USING (db, stay_id);

-- v7-02: nagma_v7_prior: indeks öncesi 72-1 sa içindeki en yüksek AAG (HCO3 < 22 ölçümlerde, indeks albümini ile) ve en yüksek laktat.
-- nagma_v7_flag: post_yagma = (önceki en yüksek AAG > 12 ve indeks AAG'ye göre >= 4 düşmüş) veya (önceki laktat > 4 ve indekste >= 2 düşmüş).
--                aki = KDIGO evre 2-3 (v3) veya evre >= 1 veya oligüri (MIMIC); eICU kreatinin ölçütü.
-- Basamak sırası iki veri tabanının toplamında açgözlü seçimle belirlendi (her adımda kalanlardan en çok hastayı ayıran neden):
-- 1 AKI, 2 post-YAGMA, 3 KBH/diğer böbrek, 4 GİS kaybı, 5 kayıtlı klorür yükü, 6 post-hipokapni, 7 DKA, 8 ilaç, 9 üriner diversiyon,
-- 10 olası ameliyat sırası klorlü mayi (perioperatif; duyarlılık: YB öncesi değere göre Cl >= 4 artış ile doğrulananlar), 11 ayırt edilemeyen.
-- Kişisel delta: (AAG_indeks - AAG_YB öncesi) / (HCO3_YB öncesi - HCO3_indeks), HCO3 düşüşü >= 3 olanlarda.
-- İdrar: MIMIC 51100/52047 Na, 51097/52046 K, 51078 Cl, 51093/52044 osmolalite, 51104 üre, 51491/52045 pH (±24 sa). eICU'da idrar K, Cl, pH yok.
