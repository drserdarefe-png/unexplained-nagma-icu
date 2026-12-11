-- Queries for the numbers in the manuscript tables and figures.
-- Run after every file in pipeline/. Each block is a separate query; run them one at a time.
-- Replace YOUR_PROJECT.YOUR_DATASET with the dataset used for the pipeline.
-- Groups: nagma_v8_fenotip.basamak7 = '11_ayirt_edilemeyen' is the unexplained group;
-- grup = 'saf_nagma' is isolated NAGMA, other values of grup within the NAGMA component are mixed NAGMA.
-- nagma_v10_veri.g: '1_acik_saf' unexplained isolated, '2_acik_mikst' unexplained mixed.

-- Figure 1. Patient flow (akis = exclusion step; '9_analiz' = included)
SELECT 'MIMIC-IV' db, akis, COUNT(*) n FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` GROUP BY akis
UNION ALL
SELECT 'eICU-CRD', akis, COUNT(*) FROM `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_kohort` GROUP BY akis
ORDER BY 1, 2;

-- Figure 1. Acid-base classification of included patients
SELECT 'MIMIC-IV' db, grup, COUNT(*) n FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` WHERE akis = '9_analiz' GROUP BY grup
UNION ALL
SELECT 'eICU-CRD', grup, COUNT(*) FROM `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_kohort` WHERE akis = '9_analiz' GROUP BY grup
ORDER BY 1, 2;

-- Table 1. Characteristics at the index blood gas (median and interquartile range; counts)
WITH b AS (
  SELECT f.db, f.basamak7 = '11_ayirt_edilemeyen' unexpl,
    CAST(e.yas AS FLOAT64) yas, p.siddet, e.ph, e.pco2, f.hco3, f.na, f.cl, e.k AS kalium, e.albumin, f.aag, f.laktat,
    COALESCE(mm.indeks_kr, em.indeks_kr) kr
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v8_fenotip` f
  JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v7_ek` e USING (db, stay_id)
  LEFT JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v5_prognoz` p USING (db, stay_id)
  LEFT JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v3_model_veri` mm ON f.db = 'MIMIC' AND mm.stay_id = f.stay_id
  LEFT JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_model_veri` em ON f.db = 'eICU' AND em.stay_id = f.stay_id),
g2 AS (SELECT *, 'NAGMA component' kol FROM b UNION ALL SELECT *, 'unexplained' FROM b WHERE unexpl),
l AS (
  SELECT db, kol, v, x FROM g2, UNNEST([
    STRUCT('age' AS v, yas AS x), ('severity', siddet), ('pH', ph), ('PaCO2', pco2), ('bicarbonate', hco3),
    ('sodium', na), ('chloride', cl), ('potassium', kalium), ('albumin', albumin), ('AAG', aag), ('lactate', laktat), ('creatinine', kr)]))
SELECT DISTINCT db, kol, v,
  COUNTIF(x IS NULL) OVER w missing,
  PERCENTILE_CONT(x, 0.25) OVER w q1, PERCENTILE_CONT(x, 0.5) OVER w median, PERCENTILE_CONT(x, 0.75) OVER w q3
FROM l WINDOW w AS (PARTITION BY db, kol, v)
ORDER BY 1 DESC, 2, 3;

WITH b AS (
  SELECT f.*, e.kadin FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v8_fenotip` f
  JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v7_ek` e USING (db, stay_id))
SELECT db, kol, COUNT(*) n, COUNTIF(kadin = 1) female, COUNTIF(grup = 'saf_nagma') isolated,
  COUNTIF(ilk6saat = 1) index_within_6h, COUNTIF(periop) admitted_from_surgery,
  COUNTIF(olum = 1) deaths, COUNTIF(olum IS NOT NULL) known_status
FROM (SELECT *, 'NAGMA component' kol FROM b UNION ALL SELECT *, 'unexplained' FROM b WHERE basamak7 = '11_ayirt_edilemeyen')
GROUP BY 1, 2 ORDER BY 1 DESC, 2;

-- Table 2 and Figure 2 (upper part). Factors present (non-hierarchical) and assigned in the cascade
SELECT f.db, COUNT(*) n,
  COUNTIF(f.aki = 1) aki, COUNTIF(f.post_yagma = 1) resolving_hagma, COUNTIF(f.kbh = 1) ckd_other_kidney,
  COUNTIF(f.gis = 1) gi_loss, COUNTIF(f.cl_kayit = 1) chloride_load, COUNTIF(e.f_posthipo = 1) post_hypocapnia,
  COUNTIF(f.dka = 1) dka, COUNTIF(f.ilac = 1) tubule_active_drugs, COUNTIF(f.uro = 1) urinary_diversion,
  COUNTIF(e.periop) admitted_from_surgery
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v8_fenotip` f JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v7_ek` e USING (db, stay_id)
GROUP BY 1 ORDER BY 1 DESC;

SELECT db, basamak7 cascade_step, COUNT(*) n, COUNTIF(periop_cl4) surgery_with_chloride_rise
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v8_fenotip` GROUP BY 1, 2 ORDER BY 1 DESC, 2;

-- Supplementary Table S2. Number of recorded factors and most frequent pairs
WITH f AS (
  SELECT f.db, [STRUCT('aki' AS k, f.aki = 1 AS x), ('resolving_hagma', f.post_yagma = 1), ('ckd_other', f.kbh = 1),
    ('gi_loss', f.gis = 1), ('chloride_load', f.cl_kayit = 1), ('post_hypocapnia', e.f_posthipo = 1),
    ('dka', f.dka = 1), ('drugs', f.ilac = 1), ('urinary_diversion', f.uro = 1)] a
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v8_fenotip` f JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v7_ek` e USING (db, stay_id))
SELECT db, LEAST((SELECT COUNTIF(x) FROM UNNEST(a)), 3) n_factors_capped_at_3, COUNT(*) n FROM f GROUP BY 1, 2 ORDER BY 1 DESC, 2;

WITH f AS (
  SELECT f.db, f.stay_id, [STRUCT('aki' AS k, f.aki = 1 AS x), ('resolving_hagma', f.post_yagma = 1), ('ckd_other', f.kbh = 1),
    ('gi_loss', f.gis = 1), ('chloride_load', f.cl_kayit = 1), ('post_hypocapnia', e.f_posthipo = 1),
    ('dka', f.dka = 1), ('drugs', f.ilac = 1), ('urinary_diversion', f.uro = 1)] a
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v8_fenotip` f JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v7_ek` e USING (db, stay_id))
SELECT db, x.k f1, y.k f2, COUNT(*) n
FROM f, UNNEST(a) x WITH OFFSET i, UNNEST(a) y WITH OFFSET j
WHERE i < j AND x.x AND y.x GROUP BY 1, 2, 3 ORDER BY 1 DESC, 4 DESC;

-- Table 3. Unexplained isolated and mixed NAGMA
-- BE chloride = 102 - Cl x 140 / Na (Story et al.); BE lactate = 1 - lactate, among patients with a measured lactate.
-- Acute kidney injury within 72 h: creatinine rise of 0.3 mg/dL or more, or to 1.5 times the index value.
WITH v AS (SELECT *, 102 - cl * 140 / na be_cl FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` WHERE g IN ('1_acik_saf', '2_acik_mikst'))
SELECT DISTINCT db, g, COUNT(*) OVER w n, COUNTIF(ilk6saat = 1) OVER w index_within_6h,
  PERCENTILE_CONT(sbe, 0.5) OVER w sbe_median, PERCENTILE_CONT(aag, 0.5) OVER w aag_median, PERCENTILE_CONT(lak, 0.5) OVER w lactate_median,
  AVG(be_cl) OVER w be_chloride_mean, AVG(IF(lak IS NOT NULL, be_lak, NULL)) OVER w be_lactate_mean,
  COUNTIF(hco32 >= 22) OVER w resolved, COUNTIF(hco32 IS NOT NULL) OVER w measured_24_48h,
  COUNTIF(kr0 IS NOT NULL AND kr_max72 IS NOT NULL AND (kr_max72 - kr0 >= 0.3 OR kr_max72 >= 1.5 * kr0)) OVER w aki_72h,
  COUNTIF(kr0 IS NOT NULL AND kr_max72 IS NOT NULL) OVER w aki_assessable,
  COUNTIF(u_na = 1 AND u_k = 1 AND u_cl = 1) OVER w urinary_anion_gap_calculable,
  COUNTIF(olum = 1) OVER w deaths, COUNTIF(olum IS NOT NULL) OVER w known_status
FROM v WINDOW w AS (PARTITION BY db, g) ORDER BY 1 DESC, 2;

-- Figure 3 and Supplementary Table S9. Status at 24 to 48 h (follow-up AAG uses the index albumin)
WITH s AS (
  SELECT db, g, CASE
    WHEN hco32 IS NULL AND olum48_ = 1 THEN '0a_died_before_follow_up'
    WHEN hco32 IS NULL AND cikis48 = 1 THEN '0b_left_icu_alive_not_measured'
    WHEN hco32 IS NULL THEN '0c_in_icu_not_measured'
    WHEN hco32 >= 22 THEN '1_resolved'
    WHEN aag2 <= 12 THEN '2_isolated_nagma'
    WHEN SAFE_DIVIDE(aag2 - 12, 24 - hco32) < 0.8 THEN '3_mixed_nagma'
    ELSE '4_hagma_only' END d
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` WHERE g IN ('1_acik_saf', '2_acik_mikst'))
SELECT db, g, d, COUNT(*) n FROM s GROUP BY 1, 2, 3 ORDER BY 1 DESC, 2, 3;

-- Figure 2 (lower part) and Supplementary Table S8. Unexplained NAGMA by pre-ICU bicarbonate (last value 1 to 72 h before ICU)
WITH b AS (
  SELECT db, grup, hco30, cl0, na0, hco3, cl, na, hco32, seyir, olum,
    CASE WHEN onceki7 = 'A_normal' THEN 'A_normal' WHEN onceki7 = 'B_dusuk' THEN 'B_low' ELSE 'C_not_measured' END k
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v8_fenotip` WHERE basamak7 = '11_ayirt_edilemeyen')
SELECT db, k, COUNT(*) n, COUNTIF(grup = 'saf_nagma') isolated,
  ROUND(AVG(hco30), 1) pre_icu_hco3, ROUND(AVG(hco3), 1) index_hco3, ROUND(AVG(hco3 - hco30), 1) d_hco3,
  ROUND(AVG(cl - cl0), 1) d_cl, ROUND(AVG(na - na0), 1) d_na,
  COUNTIF(cl - cl0 >= 3 AND ABS(na - na0) < 3) cl_rise_na_stable,
  COUNTIF(na - na0 <= -3 AND ABS(cl - cl0) < 3) na_fall_cl_stable,
  COUNTIF(cl - cl0 >= 3 AND na - na0 <= -3) both,
  COUNTIF(cl0 IS NOT NULL AND NOT ((cl - cl0 >= 3 AND ABS(na - na0) < 3) OR (na - na0 <= -3 AND ABS(cl - cl0) < 3) OR (cl - cl0 >= 3 AND na - na0 <= -3))) neither,
  COUNTIF(hco32 IS NOT NULL) measured_24_48h, COUNTIF(hco32 >= 22) resolved, COUNTIF(hco32 < 22) persistent,
  COUNTIF(seyir IN ('P4_suruyor_hiperK', 'P5_suruyor_hipoK')) persistent_abnormal_k_no_aki,
  COUNTIF(seyir = 'P3_suruyor_sonradan_AKI') persistent_later_aki,
  COUNTIF(olum = 1) deaths, COUNTIF(olum IS NOT NULL) known_status
FROM b GROUP BY 1, 2 ORDER BY 1 DESC, 2;

-- Renal tubular candidates: persistent acidosis at 24 to 48 h, potassium below 3.5 or above 5.0, no later acute kidney injury
SELECT 'albumin 4.5' reference, db, COUNTIF(seyir IN ('P4_suruyor_hiperK', 'P5_suruyor_hipoK')) candidates, COUNT(*) unexplained
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v8_fenotip` WHERE basamak7 = '11_ayirt_edilemeyen' GROUP BY 1, 2
UNION ALL
SELECT 'albumin 4.0', db, COUNTIF(seyir IN ('P4_suruyor_hiperK', 'P5_suruyor_hipoK')), COUNT(*)
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v8_fenotip` WHERE basamak7 = '11_ayirt_edilemeyen' GROUP BY 1, 2
ORDER BY 1, 2;

-- Supplementary Table S3. Albumin reference 4.0 g/dL (same queries on the nagma_a40_* tables)
SELECT 'albumin 4.5' reference, db, COUNT(*) nagma_component, COUNTIF(grup = 'saf_nagma') isolated,
  COUNTIF(basamak7 = '10_periop') surgery, COUNTIF(basamak7 = '10_periop' AND periop_cl4) surgery_chloride_rise,
  COUNTIF(basamak7 = '11_ayirt_edilemeyen') unexplained, COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup = 'saf_nagma') unexplained_isolated,
  COUNTIF(basamak7 IN ('10_periop', '11_ayirt_edilemeyen')) no_recorded_factor,
  COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup = 'saf_nagma' AND ilk6saat = 1) isolated_within_6h,
  COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup = 'saf_nagma' AND hco32 >= 22) isolated_resolved,
  COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup = 'saf_nagma' AND hco32 IS NOT NULL) isolated_measured,
  COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup != 'saf_nagma' AND hco32 >= 22) mixed_resolved,
  COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup != 'saf_nagma' AND hco32 IS NOT NULL) mixed_measured,
  COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup = 'saf_nagma' AND olum = 1) isolated_deaths,
  COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup = 'saf_nagma' AND olum IS NOT NULL) isolated_known_status,
  COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup != 'saf_nagma' AND olum = 1) mixed_deaths,
  COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup != 'saf_nagma' AND olum IS NOT NULL) mixed_known_status
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v8_fenotip` GROUP BY 1, 2
UNION ALL
SELECT 'albumin 4.0', db, COUNT(*), COUNTIF(grup = 'saf_nagma'),
  COUNTIF(basamak7 = '10_periop'), COUNTIF(basamak7 = '10_periop' AND periop_cl4),
  COUNTIF(basamak7 = '11_ayirt_edilemeyen'), COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup = 'saf_nagma'),
  COUNTIF(basamak7 IN ('10_periop', '11_ayirt_edilemeyen')),
  COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup = 'saf_nagma' AND ilk6saat = 1),
  COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup = 'saf_nagma' AND hco32 >= 22),
  COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup = 'saf_nagma' AND hco32 IS NOT NULL),
  COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup != 'saf_nagma' AND hco32 >= 22),
  COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup != 'saf_nagma' AND hco32 IS NOT NULL),
  COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup = 'saf_nagma' AND olum = 1),
  COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup = 'saf_nagma' AND olum IS NOT NULL),
  COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup != 'saf_nagma' AND olum = 1),
  COUNTIF(basamak7 = '11_ayirt_edilemeyen' AND grup != 'saf_nagma' AND olum IS NOT NULL)
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v8_fenotip` GROUP BY 1, 2
ORDER BY 1, 2 DESC;

-- Supplementary Table S4. Base excess components (Fencl-Stewart, Story et al.), patients with a measured lactate
-- BE_Na = 0.3 (Na - 140); BE_Cl = 102 - Cl x 140 / Na; BE_alb = 0.25 (42 - albumin g/L); BE_lac = 1 - lactate;
-- BE_UA = SBE - (BE_Na + BE_Cl + BE_alb + BE_lac). Difference = mixed - isolated, Welch 95% CI.
WITH p AS (
  SELECT db, g, sbe, 0.3 * (na - 140) be_na, 102 - cl * 140 / na be_cl, 0.25 * (42 - albumin * 10) be_alb, 1 - lak be_lak
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` WHERE g IN ('1_acik_saf', '2_acik_mikst') AND lak IS NOT NULL AND sbe IS NOT NULL),
q AS (SELECT *, sbe - (be_na + be_cl + be_alb + be_lak) be_ua FROM p),
l AS (SELECT db, g, k, x FROM q, UNNEST([STRUCT('1_sbe' AS k, sbe AS x), ('2_be_na', be_na), ('3_be_cl', be_cl), ('4_be_alb', be_alb), ('5_be_lac', be_lak), ('6_be_ua', be_ua)])),
s AS (SELECT db, g, k, COUNT(*) n, AVG(x) m, VAR_SAMP(x) v FROM l GROUP BY 1, 2, 3)
SELECT a.db, a.k, a.n n_isolated, ROUND(a.m, 2) isolated, b.n n_mixed, ROUND(b.m, 2) mixed, ROUND(b.m - a.m, 2) difference,
  ROUND(b.m - a.m - 1.96 * SQRT(a.v / a.n + b.v / b.n), 2) lower_ci, ROUND(b.m - a.m + 1.96 * SQRT(a.v / a.n + b.v / b.n), 2) upper_ci
FROM s a JOIN s b ON a.db = b.db AND a.k = b.k AND a.g = '1_acik_saf' AND b.g = '2_acik_mikst'
ORDER BY 1 DESC, 2;

-- Supplementary Table S5, balance. Standardised mean difference (isolated minus control) before and after matching
WITH base AS (SELECT db, stay_id, g, periop_cl4, CAST(ilk6saat AS FLOAT64) ilk6, CAST(yas AS FLOAT64) yas, siddet_z, sbe
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` WHERE siddet_z IS NOT NULL),
before_m AS (SELECT db, IF(g = '1_acik_saf', 'iso', 'ctl') k, b.* EXCEPT (db) FROM base b WHERE g = '1_acik_saf' OR (g = '3_ameliyat' AND periop_cl4)),
after_m AS (
  SELECT e.db, 'iso' k, a.* EXCEPT (db) FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v11_eslesme` e JOIN base a ON a.db = e.db AND a.stay_id = e.saf_id
  UNION ALL
  SELECT e.db, 'ctl', b.* EXCEPT (db) FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v11_eslesme` e JOIN base b ON b.db = e.db AND b.stay_id = e.kon_id),
l AS (
  SELECT 'before' t, db, k, v, x FROM before_m, UNNEST([STRUCT('age' AS v, yas AS x), ('severity_z', siddet_z), ('sbe', sbe), ('index_6h', ilk6)])
  UNION ALL
  SELECT 'after', db, k, v, x FROM after_m, UNNEST([STRUCT('age' AS v, yas AS x), ('severity_z', siddet_z), ('sbe', sbe), ('index_6h', ilk6)])),
s AS (SELECT t, db, v, k, COUNT(*) n, AVG(x) m, VAR_SAMP(x) var FROM l GROUP BY 1, 2, 3, 4)
SELECT a.t, a.db, a.v, a.n n_isolated, c.n n_control, ROUND((a.m - c.m) / SQRT((a.var + c.var) / 2), 3) smd
FROM s a JOIN s c ON a.t = c.t AND a.db = c.db AND a.v = c.v AND a.k = 'iso' AND c.k = 'ctl'
ORDER BY 1 DESC, 2 DESC, 3;

SELECT db, COUNT(*) pairs, COUNT(DISTINCT kon_id) unique_controls, MAX(c) largest_reuse
FROM (SELECT db, kon_id, COUNT(*) OVER (PARTITION BY db, kon_id) c FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v11_eslesme`) GROUP BY 1;

-- Supplementary Table S5, outcomes. Each outcome uses only pairs in which both members had it recorded;
-- 95% CI clustered on reused controls (kon_id).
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

-- Hospital mortality numerators and denominators (olum NULL = discharge status unknown; eICU-CRD only)
WITH f AS (SELECT db, basamak7, grup, olum FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v8_fenotip`)
SELECT db, 'NAGMA_bileseni' g, COUNT(*) n, COUNTIF(olum IS NOT NULL) payda, COUNTIF(olum = 1) olen, COUNTIF(olum IS NULL) bilinmiyor FROM f GROUP BY 1
UNION ALL SELECT db, 'aciklanamayan', COUNT(*), COUNTIF(olum IS NOT NULL), COUNTIF(olum = 1), COUNTIF(olum IS NULL) FROM f WHERE basamak7 = '11_ayirt_edilemeyen' GROUP BY 1
UNION ALL SELECT db, 'aciklanamayan_saf', COUNT(*), COUNTIF(olum IS NOT NULL), COUNTIF(olum = 1), COUNTIF(olum IS NULL) FROM f WHERE basamak7 = '11_ayirt_edilemeyen' AND grup = 'saf_nagma' GROUP BY 1
UNION ALL SELECT db, 'aciklanamayan_mikst', COUNT(*), COUNTIF(olum IS NOT NULL), COUNTIF(olum = 1), COUNTIF(olum IS NULL) FROM f WHERE basamak7 = '11_ayirt_edilemeyen' AND grup != 'saf_nagma' GROUP BY 1
UNION ALL SELECT db, 'a40_aciklanamayan_saf', COUNT(*), COUNTIF(olum IS NOT NULL), COUNTIF(olum = 1), COUNTIF(olum IS NULL) FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v8_fenotip` WHERE basamak7 = '11_ayirt_edilemeyen' AND grup = 'saf_nagma' GROUP BY 1
UNION ALL SELECT db, 'a40_aciklanamayan_mikst', COUNT(*), COUNTIF(olum IS NOT NULL), COUNTIF(olum = 1), COUNTIF(olum IS NULL) FROM `YOUR_PROJECT.YOUR_DATASET.nagma_a40_v8_fenotip` WHERE basamak7 = '11_ayirt_edilemeyen' AND grup != 'saf_nagma' GROUP BY 1
UNION ALL SELECT db, 'model_kohortu', COUNT(*), COUNTIF(olum IS NOT NULL), SUM(olum), 0 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v12_model` GROUP BY 1
ORDER BY 1 DESC, 2;

-- Supplementary Table S7. Availability of urinary measurements (flags are 1 when measured)
SELECT db, g, COUNT(*) n, SUM(u_na) sodium, SUM(u_k) potassium, SUM(u_cl) chloride,
  SUM(IF(u_na = 1 AND u_k = 1 AND u_cl = 1, 1, 0)) urinary_anion_gap_calculable, SUM(u_osm) osmolality,
  SUM(IF(u_osm = 1 AND u_na = 1 AND u_k = 1 AND u_ure = 1, 1, 0)) urinary_osmolal_gap_calculable, SUM(u_ph) ph
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` GROUP BY 1, 2 ORDER BY 1 DESC, 2;

-- Supplementary Figure S1. Distribution of AAG in unexplained patients with a severity score (0.5 mmol/L bands)
SELECT db, FLOOR(aag * 2) / 2 aag_band, COUNT(*) n, ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY db), 2) pct
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v12_model` GROUP BY 1, 2 ORDER BY 1 DESC, 2;
