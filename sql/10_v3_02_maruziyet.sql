-- NAGMA etyoloji v3: olası katkıda bulunan etmenler (Cl ve HCO3 kullanmaz) + klorür yükü (mmol/kg). 10.12.2026
-- Klorür içeriği (mmol/L): %0,9 NaCl ve türevleri 154, %0,45 77, %3 513, %23,4 4000, LR/D5LR 109, Ringer 156, Normosol 98;
-- KCl (225166) mEq doğrudan; CaCl2 (229618) mg/73,5. OR kristaloidi (226364) içerik bilinmediği için alınmadı.
CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v3_maruziyet` AS
WITH k AS (
  SELECT subject_id, hadm_id, stay_id, index_time, icu_intime, k AS kalium, grup, yb_gelisen
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` WHERE akis = '9_analiz'),
inp AS (
  SELECT k.stay_id,
    SUM(IF(ie.itemid = 225158 AND ie.starttime >= DATETIME_SUB(k.index_time, INTERVAL 48 HOUR), ie.amount, 0)) AS salin_ml_48s,
    MAX(IF(ie.itemid IN (225161, 228341), 1, 0)) AS hipertonik,
    MAX(IF(ie.itemid IN (225916, 225917, 225920), 1, 0)) AS tpn,
    SUM(CASE
      WHEN ie.itemid IN (225158, 220954, 225825, 220964, 221001, 221003, 220979, 221195) THEN ie.amount * 0.154
      WHEN ie.itemid IN (225159, 220960, 220965, 225823, 220966) THEN ie.amount * 0.077
      WHEN ie.itemid IN (225161, 220962) THEN ie.amount * 0.513
      WHEN ie.itemid = 228341 THEN ie.amount * 4.0
      WHEN ie.itemid IN (225828, 225827, 220955, 220967, 220968) THEN ie.amount * 0.109
      WHEN ie.itemid = 220953 THEN ie.amount * 0.156
      WHEN ie.itemid = 221208 THEN ie.amount * 0.098
      WHEN ie.itemid = 225166 THEN ie.amount
      WHEN ie.itemid = 229618 THEN ie.amount / 73.5
      ELSE 0 END) AS cl_mmol_72s
  FROM k JOIN `physionet-data.mimiciv_3_1_icu.inputevents` ie ON ie.stay_id = k.stay_id
   AND ie.starttime <= k.index_time AND ie.starttime >= DATETIME_SUB(k.index_time, INTERVAL 72 HOUR)
  GROUP BY 1
),
wt AS (
  SELECT stay_id, COALESCE(weight_admit, weight) AS kilo FROM `physionet-data.mimiciv_3_1_derived.first_day_weight`
),
outp AS (
  SELECT k.stay_id,
    MAX(IF(oe.itemid IN (226580, 226583) AND oe.charttime >= DATETIME_SUB(k.index_time, INTERVAL 72 HOUR), 1, 0)) AS fekal_kateter,
    SUM(IF(oe.itemid IN (226579, 226586) AND oe.charttime >= DATETIME_SUB(k.index_time, INTERVAL 72 HOUR), oe.value, 0)) AS gaita_ml_72s,
    MAX(IF(oe.itemid IN (226582, 226574), 1, 0)) AS stoma_cikis,
    MAX(IF(oe.itemid = 226603, 1, 0)) AS t_tup,
    MAX(IF(oe.itemid = 226584, 1, 0)) AS ileal_konduit
  FROM k JOIN `physionet-data.mimiciv_3_1_icu.outputevents` oe ON oe.stay_id = k.stay_id
   AND oe.charttime <= DATETIME_ADD(k.index_time, INTERVAL 24 HOUR)
  GROUP BY 1
),
dxr AS (
  SELECT k.stay_id, LOWER(dd.long_title) t, di.icd_code c
  FROM k JOIN `physionet-data.mimiciv_3_1_hosp.diagnoses_icd` di ON di.hadm_id = k.hadm_id
  JOIN `physionet-data.mimiciv_3_1_hosp.d_icd_diagnoses` dd ON dd.icd_code = di.icd_code AND dd.icd_version = di.icd_version
),
dx AS (
  SELECT stay_id,
    MAX(IF(REGEXP_CONTAINS(t, r'diarrh|clostridi(um|oides) difficile|infectious (colitis|gastroenteritis|diarrhea)|toxic gastroenteritis|noninfective gastroenteritis|gastroenteritis and colitis|salmonella|cholera') AND NOT REGEXP_CONTAINS(t, r'without diarrh|antidiarrh'), 1, 0)) AS ishal,
    MAX(IF(REGEXP_CONTAINS(t, r"crohn|ulcerative (pan)?colitis|ulcerative proctitis|other ulcerative colitis"), 1, 0)) AS iibh,
    MAX(IF(REGEXP_CONTAINS(t, r'ileostomy|colostomy|enterostomy|jejunostomy|cecostomy'), 1, 0)) AS stoma_icd,
    MAX(IF(REGEXP_CONTAINS(t, r'fistula') AND REGEXP_CONTAINS(t, r'intestin|stomach|duoden|pancrea|bili'), 1, 0)) AS gis_fistul,
    MAX(IF(REGEXP_CONTAINS(t, r'short bowel|malabsorption'), 1, 0)) AS malabsorpsiyon,
    MAX(IF(c IN ('V446','Z936','V556','N321','5961') OR REGEXP_CONTAINS(t, r'ureterosigmoid|ileal conduit|urinary diversion'), 1, 0)) AS uriner_icd,
    MAX(IF(STARTS_WITH(c,'N183') OR STARTS_WITH(c,'N184') OR STARTS_WITH(c,'N185') OR c IN ('5853','5854','5855'), 1, 0)) AS kbh,
    MAX(IF(c = 'Z940' OR STARTS_WITH(c,'T861') OR c IN ('V420','99681'), 1, 0)) AS nakil_icd,
    MAX(IF(REGEXP_CONTAINS(t, r'hydronephrosis|obstructive (and reflux )?uropathy|ureteral stricture|medullary sponge|nephrocalcinosis'), 1, 0)) AS obstruktif,
    MAX(IF(c IN ('N2589','58889'), 1, 0)) AS rta_icd,
    MAX(IF(REGEXP_CONTAINS(t, r'multiple myeloma|plasma cell leuk|monoclonal|paraprotein|light chain|waldenstr'), 1, 0)) AS paraprotein,
    MAX(IF(REGEXP_CONTAINS(t, r"sj[oö]gren|sicca syndrome|systemic lupus|autoimmune hepatitis|primary biliary"), 1, 0)) AS otoimmun,
    MAX(IF(REGEXP_CONTAINS(t, r'hypoaldosteron|adrenocortical insufficiency|addison|adrenal hypofunction'), 1, 0)) AS adrenal,
    MAX(IF(REGEXP_CONTAINS(t, r'sickle-cell (disease|thalassemia|/hb)|sickle-cell anemia'), 1, 0)) AS orak_hucre,
    MAX(IF(REGEXP_CONTAINS(t, r'diabet.*ketoacidosis'), 1, 0)) AS dka,
    MAX(IF(REGEXP_CONTAINS(t, r'toluene|glue|solvent'), 1, 0)) AS solvent,
    MAX(IF(STARTS_WITH(c,'250') OR STARTS_WITH(c,'249') OR REGEXP_CONTAINS(c, r'^E(08|09|10|11|13)'), 1, 0)) AS dm_bu_yatis
  FROM dxr GROUP BY 1
),
prr AS (
  SELECT k.stay_id, LOWER(dp.long_title) t
  FROM k JOIN `physionet-data.mimiciv_3_1_hosp.procedures_icd` pr ON pr.subject_id = k.subject_id
  JOIN `physionet-data.mimiciv_3_1_hosp.admissions` a ON a.hadm_id = pr.hadm_id
  JOIN `physionet-data.mimiciv_3_1_hosp.d_icd_procedures` dp ON dp.icd_code = pr.icd_code AND dp.icd_version = pr.icd_version
  WHERE (pr.hadm_id = k.hadm_id AND DATETIME(pr.chartdate) <= k.index_time) OR (pr.hadm_id != k.hadm_id AND a.admittime < k.index_time)
),
pr AS (
  SELECT stay_id,
    MAX(IF(REGEXP_CONTAINS(t, r'ureterosigmoid|ureteroenterostom|urinary diversion to intestine|uretero-ileostomy|ureteroileostomy|ileal conduit|ileal loop|neobladder|augmentation|ureterocolostomy|replacement of bladder with|supplement bladder with')
           OR REGEXP_CONTAINS(t, r'bypass .*ureter.* to (ileum|colon|ileocutaneous|colocutaneous|jejunum|rectum|cecum|sigmoid)'), 1, 0)) AS uriner_proc,
    MAX(IF((REGEXP_CONTAINS(t, r'ileostomy|jejunostomy|colostomy|cecostomy')
            OR REGEXP_CONTAINS(t, r'bypass (ileum|jejunum|duodenum|large intestine|transverse colon|ascending colon|descending colon|sigmoid colon|cecum|small intestine).* to cutaneous'))
           AND NOT REGEXP_CONTAINS(t, r'gastroenterostomy|gastrojejunostomy|esophagoenterostomy|choledochoenterostomy|enteroenterostomy|cholecystoenterostomy|closure of|takedown'), 1, 0)) AS stoma_proc,
    MAX(IF(REGEXP_CONTAINS(t, r'total colectomy|total abdominal colectomy|resection of large intestine|excision of small intestine|resection of small intestine|resection of ileum|resection of jejunum|segmental resection of small intestine|partial resection of small intestine'), 1, 0)) AS barsak_rezeksiyon,
    MAX(IF(REGEXP_CONTAINS(t, r'pancreaticoduodenectomy|drainage of pancrea|pancreatic cyst|biliary drain|t-tube|drainage of common bile|cholecystostomy'), 1, 0)) AS pankreas_safra,
    MAX(IF(REGEXP_CONTAINS(t, r'transplant.*kidney|kidney.*transplant|renal transplant'), 1, 0)) AS nakil_proc
  FROM prr GROUP BY 1
),
rx AS (
  SELECT k.stay_id,
    MAX(IF(REGEXP_CONTAINS(LOWER(p.drug), r'acetazolamide|methazolamide|topiramate|zonisamide'), 1, 0)) AS ilac_ka,
    MAX(IF(REGEXP_CONTAINS(LOWER(p.drug), r'ammonium chloride|arginine|lysine hcl|calcium chloride|hydrochloric acid|sevelamer|cholestyramine|colestipol'), 1, 0)) AS ilac_klorur,
    MAX(IF(REGEXP_CONTAINS(LOWER(p.drug), r'lactulose'), 1, 0)) AS laktuloz,
    MAX(IF(REGEXP_CONTAINS(LOWER(p.drug), r'spironolactone|eplerenone|amiloride|triamterene|trimethoprim|bactrim|sulfamethoxazole|pentamidine|tacrolimus|cyclosporin'), 1, 0)) AS ilac_tip4,
    MAX(IF(REGEXP_CONTAINS(LOWER(p.drug), r'amphotericin|lithium|foscarnet|ifosfamide|tenofovir|cidofovir|valpro|deferasirox|streptozocin'), 1, 0)) AS ilac_tubul
  FROM k JOIN `physionet-data.mimiciv_3_1_hosp.prescriptions` p ON p.hadm_id = k.hadm_id
   AND p.starttime <= k.index_time AND (p.stoptime IS NULL OR p.stoptime >= DATETIME_SUB(k.index_time, INTERVAL 72 HOUR))
  GROUP BY 1
),
aki AS (
  SELECT k.stay_id, MAX(s.aki_stage) AS aki_evre
  FROM k JOIN `physionet-data.mimiciv_3_1_derived.kdigo_stages` s ON s.stay_id = k.stay_id
   AND s.charttime <= k.index_time AND s.charttime >= DATETIME_SUB(k.index_time, INTERVAL 48 HOUR)
  GROUP BY 1
),
hipo AS (
  SELECT k.stay_id, MIN(b.pco2) AS onceki_min_pco2
  FROM k JOIN `physionet-data.mimiciv_3_1_derived.bg` b ON b.hadm_id = k.hadm_id
   AND b.charttime < k.index_time AND b.charttime >= DATETIME_SUB(k.index_time, INTERVAL 72 HOUR)
   AND b.pco2 BETWEEN 5 AND 200
  GROUP BY 1
)
SELECT k.stay_id, k.hadm_id, k.subject_id, k.grup, k.yb_gelisen, k.kalium, k.index_time, k.icu_intime,
  wt.kilo, IFNULL(inp.cl_mmol_72s, 0) AS cl_mmol_72s,
  SAFE_DIVIDE(IFNULL(inp.cl_mmol_72s, 0), wt.kilo) AS cl_mmol_kg_72s,
  IFNULL(inp.salin_ml_48s,0) >= 2000 AS a_salin_2L,
  IFNULL(inp.hipertonik,0) = 1 AS a_hipertonik,
  IFNULL(inp.tpn,0) = 1 AS a_tpn,
  IFNULL(rx.ilac_klorur,0) = 1 AS a_klorur_ilac,
  (IFNULL(dx.ishal,0) = 1 OR IFNULL(outp.fekal_kateter,0) = 1 OR IFNULL(outp.gaita_ml_72s,0) >= 500) AS b_ishal,
  IFNULL(dx.iibh,0) = 1 AS b_iibh,
  (IFNULL(dx.stoma_icd,0) = 1 OR IFNULL(pr.stoma_proc,0) = 1 OR IFNULL(outp.stoma_cikis,0) = 1) AS b_stoma,
  IFNULL(dx.gis_fistul,0) = 1 AS b_fistul,
  (IFNULL(dx.malabsorpsiyon,0) = 1 OR IFNULL(pr.barsak_rezeksiyon,0) = 1) AS b_rezeksiyon_malabs,
  (IFNULL(pr.pankreas_safra,0) = 1 OR IFNULL(outp.t_tup,0) = 1) AS b_pankreas_safra,
  IFNULL(rx.laktuloz,0) = 1 AS b_laktuloz,
  (IFNULL(outp.ileal_konduit,0) = 1 OR IFNULL(pr.uriner_proc,0) = 1 OR IFNULL(dx.uriner_icd,0) = 1) AS c_uriner_diversiyon,
  IFNULL(dx.kbh,0) = 1 AS d_kbh,
  IFNULL(aki.aki_evre,0) >= 2 AS d_aki,
  (IFNULL(dx.nakil_icd,0) = 1 OR IFNULL(pr.nakil_proc,0) = 1) AS d_nakil,
  IFNULL(dx.obstruktif,0) = 1 AS d_obstruktif,
  IFNULL(dx.rta_icd,0) = 1 AS d_rta_icd,
  IFNULL(dx.paraprotein,0) = 1 AS d_paraprotein,
  IFNULL(dx.otoimmun,0) = 1 AS d_otoimmun,
  IFNULL(dx.adrenal,0) = 1 AS d_adrenal,
  IFNULL(dx.orak_hucre,0) = 1 AS d_orak_hucre,
  IFNULL(rx.ilac_ka,0) = 1 AS e_ka_inh,
  IFNULL(rx.ilac_tip4,0) = 1 AS e_tip4,
  IFNULL(rx.ilac_tubul,0) = 1 AS e_tubul_toks,
  IFNULL(dx.dka,0) = 1 AS f_dka,
  IFNULL(hipo.onceki_min_pco2, 99) < 30 AS f_posthipokapni,
  IFNULL(dx.solvent,0) = 1 AS f_solvent,
  IFNULL(dx.dm_bu_yatis,0) = 1 AS dm_bu_yatis
FROM k
LEFT JOIN inp USING (stay_id) LEFT JOIN wt USING (stay_id) LEFT JOIN outp USING (stay_id) LEFT JOIN dx USING (stay_id)
LEFT JOIN pr USING (stay_id) LEFT JOIN rx USING (stay_id) LEFT JOIN aki USING (stay_id) LEFT JOIN hipo USING (stay_id);
