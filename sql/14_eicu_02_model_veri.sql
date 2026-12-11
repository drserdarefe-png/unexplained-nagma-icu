-- NAGMA eICU: olası katkıda bulunan etmenler + DM + böbrek işlevi; sütunlar MIMIC nagma_v3_model_veri ile aynı. 10.12.2026
-- Uyum farkları: (1) sıvılar intakeoutput etiketinden (Cl mmol/L: 0,9 154; 0,45 77; %3 513; %23,4 4000; LR 109; Plasma-Lyte/Normosol 98),
-- (2) AKI kreatinin kriteri: indeks öncesi 48 sa en yüksek ≥ 2 × indeks öncesi 7 gün en düşük (idrar çıkışı yok),
-- (3) bazal kreatinin: hastane girişinden indekse kadar en düşük kreatinin (yatış öncesi değer yok),
-- (4) tanılar diagnosis + pasthistory metin sözlüğü; ilaçlar medication (iptal edilmemiş, indeksten önce başlamış, son 72 sa aktif).
CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_model_veri` AS
WITH k AS (
  SELECT patientunitstayid, index_t, hospitaladmitoffset, yas, gender, admissionweight, k AS kalium, lactate, grup, yb_gelisen
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_kohort` WHERE akis = '9_analiz'),
io AS (
  SELECT k.patientunitstayid, LOWER(o.cellpath) p, o.cellvaluenumeric v, o.intakeoutputoffset t, k.index_t
  FROM k JOIN `physionet-data.eicu_crd.intakeoutput` o ON o.patientunitstayid = k.patientunitstayid
   AND o.intakeoutputoffset BETWEEN k.index_t - 4320 AND k.index_t + 1440 AND o.cellvaluenumeric IS NOT NULL
),
io2 AS (
  SELECT *,
    CASE WHEN NOT REGEXP_CONTAINS(p, r'intake') THEN 0
      WHEN REGEXP_CONTAINS(p, r'23\.4') THEN 4.0
      WHEN REGEXP_CONTAINS(p, r'3 ?%|hypertonic') THEN 0.513
      WHEN REGEXP_CONTAINS(p, r'0\.45|1/2 ?ns|half') THEN 0.077
      WHEN REGEXP_CONTAINS(p, r'lactated|ringer|\blr\b|d5 ?lr') THEN 0.109
      WHEN REGEXP_CONTAINS(p, r'plasma.?lyte|normosol') THEN 0.098
      WHEN REGEXP_CONTAINS(p, r'0\.9|\bns\b|d5 ?ns|normal saline|sodium chloride|nacl|saline') THEN 0.154
      ELSE 0 END AS cl_kons
  FROM io
),
inp AS (
  SELECT patientunitstayid,
    SUM(IF(t <= index_t, v * cl_kons, 0)) AS cl_mmol_72s,
    SUM(IF(t <= index_t AND t >= index_t - 2880 AND cl_kons = 0.154, v, 0)) AS salin_ml_48s,
    MAX(IF(t <= index_t AND cl_kons IN (0.513, 4.0), 1, 0)) AS hipertonik,
    MAX(IF(t <= index_t AND REGEXP_CONTAINS(p, r'intake') AND REGEXP_CONTAINS(p, r'tpn|parenteral'), 1, 0)) AS tpn,
    MAX(IF(t <= index_t AND REGEXP_CONTAINS(p, r'output') AND REGEXP_CONTAINS(p, r'rectal tube|fecal|liquid stool'), 1, 0)) AS fekal,
    SUM(IF(t <= index_t AND REGEXP_CONTAINS(p, r'output') AND REGEXP_CONTAINS(p, r'stool') AND NOT REGEXP_CONTAINS(p, r'occurrence|urine/stool'), v, 0)) AS gaita_ml,
    MAX(IF(REGEXP_CONTAINS(p, r'output') AND REGEXP_CONTAINS(p, r'colostomy|ileostomy|jejunostomy|\bostomy') , 1, 0)) AS stoma_cikis,
    MAX(IF(REGEXP_CONTAINS(p, r'output') AND REGEXP_CONTAINS(p, r't-tube|t tube|biliary'), 1, 0)) AS t_tup,
    MAX(IF(REGEXP_CONTAINS(p, r'conduit|urostomy'), 1, 0)) AS ileal_konduit
  FROM io2 GROUP BY 1
),
tx AS (
  SELECT k.patientunitstayid, LOWER(d.diagnosisstring) s, IFNULL(d.icd9code,'') c
  FROM k JOIN `physionet-data.eicu_crd.diagnosis` d ON d.patientunitstayid = k.patientunitstayid
  UNION ALL
  SELECT k.patientunitstayid, LOWER(ph.pasthistorypath), ''
  FROM k JOIN `physionet-data.eicu_crd.pasthistory` ph ON ph.patientunitstayid = k.patientunitstayid
),
dx AS (
  SELECT patientunitstayid,
    MAX(IF(REGEXP_CONTAINS(s, r'diarrh|difficile|enteritis|gastroenteritis') OR REGEXP_CONTAINS(c, r'787\.91|008\.45|R19\.7|A04\.7'), 1, 0)) AS ishal,
    MAX(IF(REGEXP_CONTAINS(s, r'inflammatory +bowel|crohn|ulcerative colitis'), 1, 0)) AS iibh,
    MAX(IF(REGEXP_CONTAINS(s, r'ileostomy|colostomy|jejunostomy|enterostomy') OR REGEXP_CONTAINS(c, r'V44\.[23]|Z93\.[23]'), 1, 0)) AS stoma,
    MAX(IF(REGEXP_CONTAINS(s, r'fistula') AND REGEXP_CONTAINS(s, r'intestin|bowel|enteric|pancrea|bili|gastro|duoden'), 1, 0)) AS fistul,
    MAX(IF(REGEXP_CONTAINS(s, r'short bowel|malabsorp|bowel resection|small bowel resection|colectomy'), 1, 0)) AS rezeksiyon,
    MAX(IF(REGEXP_CONTAINS(s, r'whipple|pancreaticoduodenectomy|biliary drain|t-tube|cholecystostomy'), 1, 0)) AS pankreas_safra,
    MAX(IF(REGEXP_CONTAINS(s, r'ileal conduit|urinary diversion|ureterosigmoid|urostomy|neobladder') OR REGEXP_CONTAINS(c, r'V44\.6|Z93\.6'), 1, 0)) AS uro,
    MAX(IF(REGEXP_CONTAINS(s, r'chronic kidney disease|chronic renal insufficiency|renal insufficiency|not currently dialyzed') OR REGEXP_CONTAINS(c, r'585\.[345]|N18\.[345]'), 1, 0)) AS kbh,
    MAX(IF(REGEXP_CONTAINS(s, r'kidney transplant|renal transplant'), 1, 0)) AS nakil,
    MAX(IF(REGEXP_CONTAINS(s, r'obstructive uropathy|hydroneph|medullary sponge|nephrocalcinosis'), 1, 0)) AS obstruktif,
    MAX(IF(REGEXP_CONTAINS(s, r'renal tubular acidosis'), 1, 0)) AS rta,
    MAX(IF(REGEXP_CONTAINS(s, r'myeloma|paraprotein|monoclonal gammopathy|waldenstr'), 1, 0)) AS paraprotein,
    MAX(IF(REGEXP_CONTAINS(s, r'lupus|sjogren|autoimmune hepatitis|primary biliary'), 1, 0)) AS otoimmun,
    MAX(IF(REGEXP_CONTAINS(s, r'adrenal insufficiency|addison|hypoaldosteron'), 1, 0)) AS adrenal,
    MAX(IF(REGEXP_CONTAINS(s, r'sickle cell disease|sickle cell anemia|sickle cell crisis'), 1, 0)) AS orak,
    MAX(IF(REGEXP_CONTAINS(s, r'ketoacidosis|\bdka\b'), 1, 0)) AS dka,
    MAX(IF(REGEXP_CONTAINS(s, r'toluene|solvent'), 1, 0)) AS solvent,
    MAX(IF((REGEXP_CONTAINS(s, r'diabet') AND NOT REGEXP_CONTAINS(s, r'insipidus')) OR REGEXP_CONTAINS(c, r'\b250\.|E1[01]\.'), 1, 0)) AS dm,
    MAX(IF(REGEXP_CONTAINS(s, r'insulin dependent diabetes') AND NOT REGEXP_CONTAINS(s, r'non-insulin'), 1, 0)) AS dm_insulin,
    MAX(IF((REGEXP_CONTAINS(s, r'diabet') AND REGEXP_CONTAINS(s, r'nephropathy|retinopathy|neuropathy|gastroparesis'))
           OR REGEXP_CONTAINS(c, r'250\.[456]|E1[01]\.[234]'), 1, 0)) AS dm_komp
  FROM tx GROUP BY 1
),
rx AS (
  SELECT k.patientunitstayid,
    MAX(IF(REGEXP_CONTAINS(LOWER(m.drugname), r'acetazolamide|methazolamide|topiramate|zonisamide'), 1, 0)) AS ilac_ka,
    MAX(IF(REGEXP_CONTAINS(LOWER(m.drugname), r'ammonium chloride|arginine|lysine hcl|calcium chloride|hydrochloric acid|sevelamer|cholestyramine|colestipol'), 1, 0)) AS ilac_klorur,
    MAX(IF(REGEXP_CONTAINS(LOWER(m.drugname), r'lactulose'), 1, 0)) AS laktuloz,
    MAX(IF(REGEXP_CONTAINS(LOWER(m.drugname), r'spironolactone|eplerenone|amiloride|triamterene|trimethoprim|bactrim|sulfamethoxazole|pentamidine|tacrolimus|cyclosporin'), 1, 0)) AS ilac_tip4,
    MAX(IF(REGEXP_CONTAINS(LOWER(m.drugname), r'amphotericin|lithium|foscarnet|ifosfamide|tenofovir|cidofovir|valpro|deferasirox|streptozocin'), 1, 0)) AS ilac_tubul
  FROM k JOIN `physionet-data.eicu_crd.medication` m ON m.patientunitstayid = k.patientunitstayid
   AND IFNULL(m.drugordercancelled, 'No') != 'Yes'
   AND m.drugstartoffset <= k.index_t AND (m.drugstopoffset IS NULL OR m.drugstopoffset = 0 OR m.drugstopoffset >= k.index_t - 4320)
  GROUP BY 1
),
lb AS (
  SELECT k.patientunitstayid, k.index_t, k.hospitaladmitoffset, LOWER(l.labname) ad, l.labresult v, l.labresultoffset t
  FROM k JOIN `physionet-data.eicu_crd.lab` l ON l.patientunitstayid = k.patientunitstayid
  WHERE l.labname IN ('creatinine','glucose','paCO2') AND l.labresult IS NOT NULL
),
labx AS (
  SELECT patientunitstayid,
    MAX(IF(ad = 'creatinine' AND t BETWEEN index_t - 2880 AND index_t, v, NULL)) AS kr_max48,
    MIN(IF(ad = 'creatinine' AND t BETWEEN index_t - 10080 AND index_t AND v BETWEEN 0.2 AND 20, v, NULL)) AS kr_min7g,
    MIN(IF(ad = 'creatinine' AND t BETWEEN hospitaladmitoffset AND index_t AND v BETWEEN 0.2 AND 20, v, NULL)) AS bazal_kr,
    MIN(IF(ad = 'paco2' AND t >= index_t - 4320 AND t < index_t, v, NULL)) AS onceki_min_pco2
  FROM lb GROUP BY 1
),
nearlab AS (
  SELECT patientunitstayid,
    ARRAY_AGG(IF(ad = 'glucose' AND ABS(t - index_t) <= 120, v, NULL) IGNORE NULLS ORDER BY ABS(t - index_t) LIMIT 1)[SAFE_OFFSET(0)] AS glucose,
    ARRAY_AGG(IF(ad = 'creatinine' AND ABS(t - index_t) <= 720, v, NULL) IGNORE NULLS ORDER BY ABS(t - index_t) LIMIT 1)[SAFE_OFFSET(0)] AS indeks_kr
  FROM lb GROUP BY 1
),
x AS (
  SELECT k.*, inp.* EXCEPT (patientunitstayid), dx.* EXCEPT (patientunitstayid), rx.* EXCEPT (patientunitstayid), labx.* EXCEPT (patientunitstayid),
    nearlab.glucose, nearlab.indeks_kr
  FROM k
  LEFT JOIN inp USING (patientunitstayid) LEFT JOIN dx USING (patientunitstayid) LEFT JOIN rx USING (patientunitstayid)
  LEFT JOIN labx USING (patientunitstayid) LEFT JOIN nearlab USING (patientunitstayid)
)
SELECT patientunitstayid AS stay_id, grup, yb_gelisen,
  IF(grup = 'saf_nagma', 1, 0) AS saf_nagma,
  IF(grup IN ('saf_nagma','yagma_esl_nagma'), 1, 0) AS nagma_bileseni,
  IF(kalium > 5, 1, 0) AS hiperK,
  IF(IFNULL(salin_ml_48s,0) >= 2000, 1, 0) AS a_salin,
  IF(IFNULL(hipertonik,0) = 1 OR IFNULL(tpn,0) = 1 OR IFNULL(ilac_klorur,0) = 1, 1, 0) AS a_diger_klorur,
  IF(IFNULL(ishal,0) = 1 OR IFNULL(fekal,0) = 1 OR IFNULL(gaita_ml,0) >= 500, 1, 0) AS b_ishal,
  IF(IFNULL(stoma,0) = 1 OR IFNULL(stoma_cikis,0) = 1 OR IFNULL(fistul,0) = 1 OR IFNULL(rezeksiyon,0) = 1
     OR IFNULL(pankreas_safra,0) = 1 OR IFNULL(t_tup,0) = 1 OR IFNULL(iibh,0) = 1, 1, 0) AS b_stoma_cerrahi,
  IFNULL(laktuloz,0) AS b_laktuloz,
  IF(IFNULL(uro,0) = 1 OR IFNULL(ileal_konduit,0) = 1, 1, 0) AS c_uro,
  IFNULL(kbh,0) AS d_kbh,
  IF(IFNULL(nakil,0)+IFNULL(obstruktif,0)+IFNULL(rta,0)+IFNULL(paraprotein,0)+IFNULL(otoimmun,0)+IFNULL(adrenal,0)+IFNULL(orak,0) > 0, 1, 0) AS d_diger_bobrek,
  IF(kr_max48 >= 2 * kr_min7g, 1, 0) AS d_aki,
  IF(IFNULL(ilac_ka,0)+IFNULL(ilac_tip4,0)+IFNULL(ilac_tubul,0) > 0, 1, 0) AS e_ilac,
  IFNULL(dka,0) AS f_dka,
  IF(IFNULL(onceki_min_pco2, 99) < 30, 1, 0) AS f_posthipo,
  SAFE_DIVIDE(IFNULL(cl_mmol_72s, 0), admissionweight) AS cl_mmol_kg_72s,
  admissionweight AS kilo,
  IF(index_t < 360, 1, 0) AS ilk6saat,
  yas / 10 AS yas_10, IF(gender = 0, 1, 0) AS kadin,
  CASE WHEN IFNULL(dm,0) = 0 AND IFNULL(dm_insulin,0) = 0 THEN '0_DM_yok'
       WHEN IFNULL(dm_komp,0) = 1 OR IFNULL(dm_insulin,0) = 1 THEN '2_DM_uzun_komplike' ELSE '1_DM_komplikasyonsuz' END AS dm_kat,
  IF((IFNULL(dm,0) = 1 OR IFNULL(dm_insulin,0) = 1) AND NOT (IFNULL(dm_komp,0) = 1 OR IFNULL(dm_insulin,0) = 1), 1, 0) AS dm_komp_siz,
  IF(IFNULL(dm_komp,0) = 1 OR IFNULL(dm_insulin,0) = 1, 1, 0) AS dm_uzun,
  bazal_kr,
  142 * POW(LEAST(bazal_kr / IF(gender = 0, 0.7, 0.9), 1), IF(gender = 0, -0.241, -0.302))
      * POW(GREATEST(bazal_kr / IF(gender = 0, 0.7, 0.9), 1), -1.200) * POW(0.9938, yas) * IF(gender = 0, 1.012, 1) AS bazal_egfr,
  indeks_kr, glucose / 50 AS glukoz_50, lactate AS laktat, index_t
FROM x;
