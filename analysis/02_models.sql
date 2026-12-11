-- Logistic models for AAG and hospital mortality in unexplained NAGMA (Supplementary Table S6, Figure 4).
-- Full maximum likelihood (iteratively reweighted least squares) in a JavaScript UDF; BigQuery ML was not used.
-- Returns coefficients, model-based standard errors, log-likelihood, iterations and convergence.
-- Odds ratios, likelihood-ratio and Wald statistics in the manuscript were computed from these coefficients and covariances.
-- Variables: aag; s1, s2 = restricted cubic spline terms of AAG (knots 9.75, 13.25, 15.0, 19.5); h12 = max(AAG - 12, 0);
-- eicu = database indicator; yas = age; siddet_z = standardised severity; lak_i = lactate with median imputation, lak_yok = missing indicator;
-- vaso = vasopressor within 6 h of index; sbe = standard base excess.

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
