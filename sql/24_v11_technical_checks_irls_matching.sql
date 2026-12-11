-- v11-01: Yayın öncesi teknik kontroller. 10.12.2026

-- K1. Kohort toplamı (akis = '9_analiz'): MIMIC 8.646 + eICU 8.520 = 17.166.
SELECT 'MIMIC' db, COUNT(*) n FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` WHERE akis = '9_analiz'
UNION ALL SELECT 'eICU', COUNT(*) FROM `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_kohort` WHERE akis = '9_analiz';

-- K2. Basamak sırası duyarlılığı: hiyerarşik olmayan yaygınlık; "kayıtlı nedeni yok" ve "ayırt edilemeyen" grupların sıradan bağımsızlığı.
SELECT db, COUNT(*) n, SUM(aki) aki, SUM(post_yagma) post_yagma, SUM(kbh) kbh, SUM(gis) gis, SUM(cl_kayit) cl, SUM(ph) posthipo,
 SUM(dka) dka, SUM(ilac) ilac, SUM(uro) uro, COUNTIF(periop) periop,
 COUNTIF(aki+post_yagma+kbh+gis+cl_kayit+ph+dka+ilac+uro = 0) kayitli_yok,
 COUNTIF(aki+post_yagma+kbh+gis+cl_kayit+ph+dka+ilac+uro = 0 AND NOT periop) kalan,
 COUNTIF(basamak7 = '11_ayirt_edilemeyen') kalan_kaskad,
 COUNTIF(aki+post_yagma+kbh+gis+cl_kayit+ph+dka+ilac+uro >= 2) coklu
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v8_fenotip` GROUP BY 1;

-- K3. Albümin referansı 4,0 g/dL (AAG - 1,25): tüm kohortta yeniden sınıflama ve 4,5 ile yeniden üretim uyumu.
WITH k AS (
 SELECT 'MIMIC' db, stay_id, grup, aag, hco3 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v3_kohort` WHERE akis = '9_analiz'
 UNION ALL SELECT 'eICU', patientunitstayid, grup, aag, hco3 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_eicu_kohort` WHERE akis = '9_analiz')
SELECT db, grup, CASE WHEN aag-1.25 < 8 THEN 'lagma' WHEN aag-1.25 <= 12 THEN 'saf_nagma'
  WHEN SAFE_DIVIDE(aag-1.25-12, 24-hco3) < 0.8 THEN 'yagma_esl_nagma' ELSE 'saf_yagma' END g4, COUNT(*) n
FROM k GROUP BY 1,2,3;
-- Açıklanamayan grupta 4,0 ile yeniden sınıflama ve ölüm:
SELECT db, g, CASE WHEN aag-1.25 < 8 THEN 'lagma' WHEN aag-1.25 <= 12 THEN 'saf'
  WHEN SAFE_DIVIDE(aag-1.25-12, 24-hco3) < 0.8 THEN 'mikst' ELSE 'yagma' END g4, COUNT(*) n, AVG(olum) olum
FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` WHERE g IN ('1_acik_saf','2_acik_mikst') GROUP BY 1,2,3;

-- K4. Fencl-Stewart: tüm bileşenler aynı alt grupta (laktatı ölçülenler).
WITH p AS (
 SELECT db, g, sbe, 0.3*(na-140) be_na, 102 - cl*140/na be_cl, 0.25*(42-10*albumin) be_alb, 1-lak be_lak,
   sbe - (0.3*(na-140) + 102 - cl*140/na + 0.25*(42-10*albumin) + (1-lak)) be_ua
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` WHERE g IN ('1_acik_saf','2_acik_mikst') AND lak IS NOT NULL)
SELECT db, g, COUNT(*) n, AVG(sbe), AVG(be_na), AVG(be_cl), AVG(be_alb), AVG(be_lak), AVG(be_ua) FROM p GROUP BY 1,2;

-- K5. Eşleştirme tablosu (saf - ameliyat Cl >= 4), denge (SMD) ve çift içi farklar; MIMIC sıvı dengesi (YB'nin ilk 24 saati).
CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v11_eslesme` AS
WITH base AS (
 SELECT db, stay_id, g, periop_cl4, ilk6saat, yas, siddet_z, sbe
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` WHERE siddet_z IS NOT NULL),
saf AS (SELECT * FROM base WHERE g = '1_acik_saf'),
kon AS (SELECT * FROM base WHERE g = '3_ameliyat' AND periop_cl4),
sd AS (SELECT STDDEV(yas) s_yas, STDDEV(siddet_z) s_sz, STDDEV(sbe) s_sbe FROM base),
es AS (
 SELECT s.db, s.stay_id sid, ARRAY_AGG(STRUCT(k.stay_id, SQRT(POW((s.yas-k.yas)/sd.s_yas,2)+POW((s.siddet_z-k.siddet_z)/sd.s_sz,2)+POW((s.sbe-k.sbe)/sd.s_sbe,2)) AS dist)
   ORDER BY SQRT(POW((s.yas-k.yas)/sd.s_yas,2)+POW((s.siddet_z-k.siddet_z)/sd.s_sz,2)+POW((s.sbe-k.sbe)/sd.s_sbe,2)) LIMIT 1)[OFFSET(0)] m
 FROM saf s CROSS JOIN sd JOIN kon k ON k.db = s.db AND k.ilk6saat = s.ilk6saat GROUP BY 1,2)
SELECT db, sid saf_id, m.stay_id kon_id, m.dist FROM es WHERE m.dist < 0.5;

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v11_sivi` AS
WITH k AS (
 SELECT v.stay_id, i.intime, m.kilo FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` v
 JOIN `physionet-data.mimiciv_3_1_icu.icustays` i USING (stay_id)
 LEFT JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v3_model_veri` m USING (stay_id) WHERE v.db = 'MIMIC'),
gir AS (SELECT k.stay_id, SUM(ie.amount) ml FROM k JOIN `physionet-data.mimiciv_3_1_icu.inputevents` ie ON ie.stay_id = k.stay_id
  AND LOWER(ie.amountuom) = 'ml' AND ie.starttime >= k.intime AND ie.starttime < DATETIME_ADD(k.intime, INTERVAL 24 HOUR) GROUP BY 1),
cik AS (SELECT k.stay_id, SUM(oe.value) ml FROM k JOIN `physionet-data.mimiciv_3_1_icu.outputevents` oe ON oe.stay_id = k.stay_id
  AND oe.charttime >= k.intime AND oe.charttime < DATETIME_ADD(k.intime, INTERVAL 24 HOUR) GROUP BY 1)
SELECT k.stay_id, k.kilo, gir.ml giren, cik.ml cikan, COALESCE(gir.ml,0) - COALESCE(cik.ml,0) net,
 SAFE_DIVIDE(COALESCE(gir.ml,0) - COALESCE(cik.ml,0), k.kilo) net_kg
FROM k LEFT JOIN gir USING (stay_id) LEFT JOIN cik USING (stay_id);

-- Çift içi farklar (saf eksi kontrol); %95 GA yarıçapı 1,96 x SD / kök(n). Geri koymalı eşleştirmede kontroller tekrarlandığı
-- için bu GA iyimserdir (kümelenme dikkate alınmamıştır).
WITH v AS (SELECT v.*, IF(hco32 IS NULL, NULL, IF(hco32 >= 22,1,0)) duz, hco32-hco3 dhco3, cl2-cl dcl,
  IF(kr0 IS NULL OR kr_max72 IS NULL, NULL, IF(kr_max72-kr0 >= 0.3 OR kr_max72 >= 1.5*kr0,1,0)) sonra_aki, s.net_kg
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` v LEFT JOIN `YOUR_PROJECT.YOUR_DATASET.nagma_v11_sivi` s ON v.db = 'MIMIC' AND s.stay_id = v.stay_id),
p AS (SELECT e.db, a.duz-b.duz d_duz, a.dhco3-b.dhco3 d_hco3, a.dcl-b.dcl d_cl, a.sonra_aki-b.sonra_aki d_aki, a.olum-b.olum d_olum, a.net_kg-b.net_kg d_net
  FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v11_eslesme` e JOIN v a ON a.db = e.db AND a.stay_id = e.saf_id JOIN v b ON b.db = e.db AND b.stay_id = e.kon_id)
SELECT db, COUNT(d_duz) n_duz, AVG(d_duz) d_duz, 1.96*STDDEV(d_duz)/SQRT(COUNT(d_duz)) r_duz,
 AVG(d_hco3) d_hco3, AVG(d_cl) d_cl, AVG(d_aki) d_aki, AVG(d_olum) d_olum, AVG(d_net) d_net FROM p GROUP BY 1;

-- K6. Modeller: BigQuery ML yerine tam en çok olabilirlik (IRLS) ile; aşağıdaki v11-02 ve v11-03 bölümlerine bakınız. BigQuery ML 50 yinelemeyle yakınsamadığı için v10'daki model çıktıları geçersizdir.
-- v11-02: Lojistik regresyon, tam en çok olabilirlik (IRLS, Newton-Raphson) JavaScript UDF ile. BigQuery ML 50 yineleme sınırı ve
-- yakınsama sorunu nedeniyle. Çıktı: katsayı, standart hata, log-olabilirlik, yineleme sayısı, yakınsama.
CREATE TEMP FUNCTION logit_irls(y ARRAY<FLOAT64>, X ARRAY<STRUCT<v ARRAY<FLOAT64>>>)
RETURNS STRUCT<beta ARRAY<FLOAT64>, se ARRAY<FLOAT64>, ll FLOAT64, iter INT64, conv BOOL>
LANGUAGE js AS r"""
  const n = y.length, p = X[0].v.length + 1;
  const row = i => [1].concat(X[i].v);
  let b = new Array(p).fill(0), ll = 0, it = 0, conv = false, H = null;
  function inv(A) {
    const m = A.length, M = A.map((r, i) => r.concat(Array.from({length: m}, (_, j) => (i === j ? 1 : 0))));
    for (let c = 0; c < m; c++) {
      let piv = c; for (let r = c + 1; r < m; r++) if (Math.abs(M[r][c]) > Math.abs(M[piv][c])) piv = r;
      [M[c], M[piv]] = [M[piv], M[c]]; const d = M[c][c];
      for (let j = 0; j < 2 * m; j++) M[c][j] /= d;
      for (let r = 0; r < m; r++) if (r !== c) { const f = M[r][c]; for (let j = 0; j < 2 * m; j++) M[r][j] -= f * M[c][j]; }
    }
    return M.map(r => r.slice(m));
  }
  let llOld = -Infinity;
  for (it = 1; it <= 100; it++) {
    const g = new Array(p).fill(0); H = Array.from({length: p}, () => new Array(p).fill(0)); ll = 0;
    for (let i = 0; i < n; i++) {
      const x = row(i); let eta = 0; for (let j = 0; j < p; j++) eta += x[j] * b[j];
      const mu = 1 / (1 + Math.exp(-eta)), w = mu * (1 - mu);
      ll += y[i] * Math.log(Math.max(mu, 1e-300)) + (1 - y[i]) * Math.log(Math.max(1 - mu, 1e-300));
      for (let j = 0; j < p; j++) { g[j] += (y[i] - mu) * x[j]; for (let k = 0; k < p; k++) H[j][k] += w * x[j] * x[k]; }
    }
    const Hi = inv(H);
    for (let j = 0; j < p; j++) { let s = 0; for (let k = 0; k < p; k++) s += Hi[j][k] * g[k]; b[j] += s; }
    if (Math.abs(ll - llOld) < 1e-10) { conv = true; break; }
    llOld = ll;
  }
  const Hi = inv(H);
  return {beta: b, se: Hi.map((r, j) => Math.sqrt(r[j])), ll: ll, iter: it, conv: conv};
""";

SELECT model, degiskenler, n, olay, r.ll, r.iter, r.conv, r.beta, r.se FROM (
SELECT 'm1' model, 'aag,eicu' degiskenler, COUNT(*) n, SUM(olum) olay,
  logit_irls(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,eicu] AS v))) r
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` 
UNION ALL
SELECT 'm1s' model, 'aag,s1,s2,eicu' degiskenler, COUNT(*) n, SUM(olum) olay,
  logit_irls(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,s1,s2,eicu] AS v))) r
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` 
UNION ALL
SELECT 'm1h' model, 'aag,h12,eicu' degiskenler, COUNT(*) n, SUM(olum) olay,
  logit_irls(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,h12,eicu] AS v))) r
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` 
UNION ALL
SELECT 'm2' model, 'aag,eicu,yas,siddet_z' degiskenler, COUNT(*) n, SUM(olum) olay,
  logit_irls(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,eicu,yas,siddet_z] AS v))) r
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` 
UNION ALL
SELECT 'm3' model, 'aag,eicu,yas,siddet_z,lak_i,lak_yok,vaso' degiskenler, COUNT(*) n, SUM(olum) olay,
  logit_irls(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,eicu,yas,siddet_z,lak_i,lak_yok,vaso] AS v))) r
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` 
UNION ALL
SELECT 'm4' model, 'aag,eicu,yas,siddet_z,lak_i,lak_yok,vaso,sbe' degiskenler, COUNT(*) n, SUM(olum) olay,
  logit_irls(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,eicu,yas,siddet_z,lak_i,lak_yok,vaso,sbe] AS v))) r
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` 
UNION ALL
SELECT 'm4h' model, 'aag,h12,eicu,yas,siddet_z,lak_i,lak_yok,vaso,sbe' degiskenler, COUNT(*) n, SUM(olum) olay,
  logit_irls(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,h12,eicu,yas,siddet_z,lak_i,lak_yok,vaso,sbe] AS v))) r
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` 
UNION ALL
SELECT 'm4s' model, 'aag,s1,s2,eicu,yas,siddet_z,lak_i,lak_yok,vaso,sbe' degiskenler, COUNT(*) n, SUM(olum) olay,
  logit_irls(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,s1,s2,eicu,yas,siddet_z,lak_i,lak_yok,vaso,sbe] AS v))) r
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` 
UNION ALL
SELECT 'm4x' model, 'eicu,yas,siddet_z,lak_i,lak_yok,vaso,sbe' degiskenler, COUNT(*) n, SUM(olum) olay,
  logit_irls(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([eicu,yas,siddet_z,lak_i,lak_yok,vaso,sbe] AS v))) r
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` 
UNION ALL
SELECT 'm4_mimic' model, 'aag,yas,siddet_z,lak_i,lak_yok,vaso,sbe' degiskenler, COUNT(*) n, SUM(olum) olay,
  logit_irls(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,yas,siddet_z,lak_i,lak_yok,vaso,sbe] AS v))) r
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` WHERE eicu=0
UNION ALL
SELECT 'm4_eicu' model, 'aag,yas,siddet_z,lak_i,lak_yok,vaso,sbe' degiskenler, COUNT(*) n, SUM(olum) olay,
  logit_irls(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,yas,siddet_z,lak_i,lak_yok,vaso,sbe] AS v))) r
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` WHERE eicu=1
UNION ALL
SELECT 'm4_laktatli' model, 'aag,eicu,yas,siddet_z,lak,vaso,sbe' degiskenler, COUNT(*) n, SUM(olum) olay,
  logit_irls(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,eicu,yas,siddet_z,lak,vaso,sbe] AS v))) r
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` WHERE lak IS NOT NULL
UNION ALL
SELECT 'm4x_laktatli' model, 'eicu,yas,siddet_z,lak,vaso,sbe' degiskenler, COUNT(*) n, SUM(olum) olay,
  logit_irls(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([eicu,yas,siddet_z,lak,vaso,sbe] AS v))) r
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` WHERE lak IS NOT NULL
) ORDER BY model;
-- v11-03: Spline modelleri laktatı ölçülenlerde ve veri tabanı bazında.
-- v11-02: Lojistik regresyon, tam en çok olabilirlik (IRLS, Newton-Raphson) JavaScript UDF ile. BigQuery ML 50 yineleme sınırı ve
-- yakınsama sorunu nedeniyle. Çıktı: katsayı, standart hata, log-olabilirlik, yineleme sayısı, yakınsama.
CREATE TEMP FUNCTION logit_irls(y ARRAY<FLOAT64>, X ARRAY<STRUCT<v ARRAY<FLOAT64>>>)
RETURNS STRUCT<beta ARRAY<FLOAT64>, se ARRAY<FLOAT64>, ll FLOAT64, iter INT64, conv BOOL>
LANGUAGE js AS r"""
  const n = y.length, p = X[0].v.length + 1;
  const row = i => [1].concat(X[i].v);
  let b = new Array(p).fill(0), ll = 0, it = 0, conv = false, H = null;
  function inv(A) {
    const m = A.length, M = A.map((r, i) => r.concat(Array.from({length: m}, (_, j) => (i === j ? 1 : 0))));
    for (let c = 0; c < m; c++) {
      let piv = c; for (let r = c + 1; r < m; r++) if (Math.abs(M[r][c]) > Math.abs(M[piv][c])) piv = r;
      [M[c], M[piv]] = [M[piv], M[c]]; const d = M[c][c];
      for (let j = 0; j < 2 * m; j++) M[c][j] /= d;
      for (let r = 0; r < m; r++) if (r !== c) { const f = M[r][c]; for (let j = 0; j < 2 * m; j++) M[r][j] -= f * M[c][j]; }
    }
    return M.map(r => r.slice(m));
  }
  let llOld = -Infinity;
  for (it = 1; it <= 100; it++) {
    const g = new Array(p).fill(0); H = Array.from({length: p}, () => new Array(p).fill(0)); ll = 0;
    for (let i = 0; i < n; i++) {
      const x = row(i); let eta = 0; for (let j = 0; j < p; j++) eta += x[j] * b[j];
      const mu = 1 / (1 + Math.exp(-eta)), w = mu * (1 - mu);
      ll += y[i] * Math.log(Math.max(mu, 1e-300)) + (1 - y[i]) * Math.log(Math.max(1 - mu, 1e-300));
      for (let j = 0; j < p; j++) { g[j] += (y[i] - mu) * x[j]; for (let k = 0; k < p; k++) H[j][k] += w * x[j] * x[k]; }
    }
    const Hi = inv(H);
    for (let j = 0; j < p; j++) { let s = 0; for (let k = 0; k < p; k++) s += Hi[j][k] * g[k]; b[j] += s; }
    if (Math.abs(ll - llOld) < 1e-10) { conv = true; break; }
    llOld = ll;
  }
  const Hi = inv(H);
  return {beta: b, se: Hi.map((r, j) => Math.sqrt(r[j])), ll: ll, iter: it, conv: conv};
""";

SELECT model, n, olay, r.ll, r.conv, r.beta[OFFSET(1)] b1, r.beta[OFFSET(2)] b2, r.beta[OFFSET(3)] b3 FROM (
SELECT 'm4s_laktatli' model, COUNT(*) n, SUM(olum) olay, logit_irls(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,s1,s2,eicu,yas,siddet_z,lak,vaso,sbe] AS v))) r
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` WHERE lak IS NOT NULL
UNION ALL
SELECT 'm4x_mimic' model, COUNT(*) n, SUM(olum) olay, logit_irls(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([yas,siddet_z,lak_i,lak_yok,vaso,sbe] AS v))) r
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` WHERE eicu=0
UNION ALL
SELECT 'm4s_mimic' model, COUNT(*) n, SUM(olum) olay, logit_irls(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,s1,s2,yas,siddet_z,lak_i,lak_yok,vaso,sbe] AS v))) r
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` WHERE eicu=0
UNION ALL
SELECT 'm4x_eicu' model, COUNT(*) n, SUM(olum) olay, logit_irls(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([yas,siddet_z,lak_i,lak_yok,vaso,sbe] AS v))) r
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` WHERE eicu=1
UNION ALL
SELECT 'm4s_eicu' model, COUNT(*) n, SUM(olum) olay, logit_irls(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,s1,s2,yas,siddet_z,lak_i,lak_yok,vaso,sbe] AS v))) r
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_model` WHERE eicu=1
) ORDER BY model;
