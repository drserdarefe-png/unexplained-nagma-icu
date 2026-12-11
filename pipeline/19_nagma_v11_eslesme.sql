-- Step 19: creates nagma_v11_eslesme
-- 1:1 matching with replacement of isolated unexplained NAGMA to surgical patients with a documented chloride rise.
-- Statement as executed for the analysis, with deterministic tie-breaking added to ROW_NUMBER and LIMIT 1 orderings.

CREATE OR REPLACE TABLE `YOUR_PROJECT.YOUR_DATASET.nagma_v11_eslesme` AS
WITH base AS (
 SELECT db, stay_id, g, periop_cl4, ilk6saat, yas, siddet_z, sbe
 FROM `YOUR_PROJECT.YOUR_DATASET.nagma_v10_veri` WHERE siddet_z IS NOT NULL),
saf AS (SELECT * FROM base WHERE g='1_acik_saf'),
kon AS (SELECT * FROM base WHERE g='3_ameliyat' AND periop_cl4),
sd AS (SELECT STDDEV(yas) s_yas, STDDEV(siddet_z) s_sz, STDDEV(sbe) s_sbe FROM base),
es AS (
 SELECT s.db, s.stay_id sid, ARRAY_AGG(STRUCT(k.stay_id, SQRT(POW((s.yas-k.yas)/sd.s_yas,2)+POW((s.siddet_z-k.siddet_z)/sd.s_sz,2)+POW((s.sbe-k.sbe)/sd.s_sbe,2)) AS dist)
   ORDER BY SQRT(POW((s.yas-k.yas)/sd.s_yas,2)+POW((s.siddet_z-k.siddet_z)/sd.s_sz,2)+POW((s.sbe-k.sbe)/sd.s_sbe,2)), k.stay_id LIMIT 1)[OFFSET(0)] m
 FROM saf s CROSS JOIN sd JOIN kon k ON k.db=s.db AND k.ilk6saat=s.ilk6saat GROUP BY 1,2)
SELECT db, sid saf_id, m.stay_id kon_id, m.dist FROM es WHERE m.dist < 0.5;
