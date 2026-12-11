-- Spline models restricted to patients with a measured lactate (Supplementary Table S6).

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
