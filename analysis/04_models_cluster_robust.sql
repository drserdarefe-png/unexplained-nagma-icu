-- Logistic models with cluster-robust (sandwich) standard errors (Supplementary Table S6, Figure 4).
-- Cluster: hospital in eICU-CRD; each patient in MIMIC-IV (single centre). Small-sample factor G/(G-1) x (n-1)/(n-p).
-- Returns coefficients, model-based SE, robust SE, flattened robust covariance and log-likelihood.

CREATE TEMP FUNCTION logit_cr(y ARRAY<FLOAT64>, X ARRAY<STRUCT<v ARRAY<FLOAT64>>>, cl ARRAY<STRING>)
RETURNS STRUCT<beta ARRAY<FLOAT64>, se ARRAY<FLOAT64>, se_r ARRAY<FLOAT64>, cov_r ARRAY<FLOAT64>, ll FLOAT64, g INT64, conv BOOL>
LANGUAGE js AS r"""
  const n = y.length, p = X[0].v.length + 1;
  const row = i => [1].concat(X[i].v);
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
  let b = new Array(p).fill(0), ll = 0, llOld = -Infinity, conv = false, H;
  for (let it = 1; it <= 100; it++) {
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
  // H and cluster scores at the final estimate
  H = Array.from({length: p}, () => new Array(p).fill(0)); const sc = {};
  for (let i = 0; i < n; i++) {
    const x = row(i); let eta = 0; for (let j = 0; j < p; j++) eta += x[j] * b[j];
    const mu = 1 / (1 + Math.exp(-eta)), w = mu * (1 - mu);
    for (let j = 0; j < p; j++) for (let k = 0; k < p; k++) H[j][k] += w * x[j] * x[k];
    if (!sc[cl[i]]) sc[cl[i]] = new Array(p).fill(0);
    for (let j = 0; j < p; j++) sc[cl[i]][j] += (y[i] - mu) * x[j];
  }
  const Hi = inv(H), keys = Object.keys(sc), G = keys.length;
  const M = Array.from({length: p}, () => new Array(p).fill(0));
  for (const k of keys) { const s = sc[k]; for (let a = 0; a < p; a++) for (let c = 0; c < p; c++) M[a][c] += s[a] * s[c]; }
  const f = (G / (G - 1)) * ((n - 1) / (n - p));
  const V = Array.from({length: p}, (_, a) => Array.from({length: p}, (_, c) => {
    let s = 0; for (let u = 0; u < p; u++) for (let v = 0; v < p; v++) s += Hi[a][u] * M[u][v] * Hi[v][c]; return f * s; }));
  return {beta: b, se: Hi.map((r, j) => Math.sqrt(r[j])), se_r: V.map((r, j) => Math.sqrt(r[j])), cov_r: [].concat(...V), ll: ll, g: G, conv: conv};
""";
WITH d AS (SELECT *, IF(db = 'eICU', CONCAT('h', CAST(hastane AS STRING)), CONCAT('m', CAST(stay_id AS STRING))) kume
           FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v12_model`)
SELECT model, n, olay, r.ll, r.g, r.conv, r.beta, r.se, r.se_r, r.cov_r FROM (
 SELECT 'm4' model, COUNT(*) n, SUM(olum) olay, logit_cr(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,eicu,yas,siddet_z,lak_i,lak_yok,vaso,sbe] AS v)), ARRAY_AGG(kume)) r FROM d
 UNION ALL
 SELECT 'm4s', COUNT(*), SUM(olum), logit_cr(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,s1,s2,eicu,yas,siddet_z,lak_i,lak_yok,vaso,sbe] AS v)), ARRAY_AGG(kume)) FROM d
 UNION ALL
 SELECT 'm4_eicu', COUNT(*), SUM(olum), logit_cr(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,yas,siddet_z,lak_i,lak_yok,vaso,sbe] AS v)), ARRAY_AGG(kume)) FROM d WHERE db = 'eICU'
 UNION ALL
 SELECT 'm4s_eicu', COUNT(*), SUM(olum), logit_cr(ARRAY_AGG(CAST(olum AS FLOAT64)), ARRAY_AGG(STRUCT([aag,s1,s2,yas,siddet_z,lak_i,lak_yok,vaso,sbe] AS v)), ARRAY_AGG(kume)) FROM d WHERE db = 'eICU'
) ORDER BY model;
