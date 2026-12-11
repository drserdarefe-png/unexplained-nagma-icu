# Unexplained normal anion gap metabolic acidosis in critical illness

Analysis code for the manuscript "Unexplained Normal Anion Gap Metabolic Acidosis in Critical Illness: Clinical Course and Potential Underlying Mechanisms".

The repository contains the Google BigQuery SQL that builds the cohorts, classifies the acid-base disorder, runs the hierarchical cascade of contributing factors, and produces the numbers in the manuscript tables, figures and supplementary material. It contains no patient-level data.

## Data sources

The queries run against the PhysioNet BigQuery copies of:

- MIMIC-IV version 3.1 (`physionet-data.mimiciv_3_1_*`)
- eICU Collaborative Research Database version 2.0 (`physionet-data.eicu_crd`, `physionet-data.eicu_crd_derived`)

Access requires PhysioNet credentialing, completion of the required human-subjects training and signing of each database's data use agreement. This repository is published to meet the code-sharing requirement of those agreements.

## Structure

```
pipeline/   29 statements that create the analysis tables, in the order they must run
analysis/   queries for the tables and figures, and the regression models
```

`pipeline/` holds every table-building statement that the final analysis depends on, retrieved from the BigQuery job history of the analysis, with one change described below. Exploratory tables that no reported result uses are not included.

`analysis/01_tables_and_figures.sql` gives, section by section, the queries for Figure 1, Tables 1 to 3, Figures 2 and 3, and Supplementary Tables S2 to S5, S7 to S9 and Figure S1. `analysis/02` to `04` fit the logistic models of Supplementary Table S6 and Figure 4 by maximum likelihood (iteratively reweighted least squares) in JavaScript user-defined functions, with model-based and cluster-robust standard errors. Odds ratios at given AAG values and the likelihood-ratio and Wald tests were computed from the returned coefficients and covariance matrices.

## How to run

1. Obtain credentialed access to both databases on PhysioNet and link them to Google BigQuery.
2. Create a dataset for the intermediate tables and replace `YOUR_PROJECT.YOUR_DATASET` in every file with it.
3. Run the files in `pipeline/` in numerical order. Each creates one table that later files read.
4. Run the queries in `analysis/`, one statement at a time for `01`; files `02` to `04` are scripts and run whole.

Column and table names, and some comments inside the pipeline statements, are in Turkish. The analysis files explain the names they use.

## Deterministic tie-breaking

Several steps keep one row per patient with `ROW_NUMBER()` or `ARRAY_AGG(... LIMIT 1)`, for example the laboratory value closest in time to the index blood gas. When two rows tie on the ordering (two values charted at the same minute), BigQuery may keep either one, and the choice can change between runs. The statements as originally executed had no tie-breaker. In this repository a final tie-breaking key (the full row) is added to each such ordering, the baseline creatinine median is computed exactly instead of with `APPROX_QUANTILES`, and matching ties are broken by control identifier. Nothing else in the statements was changed.

With these changes, two independent runs of the whole pipeline gave identical tables, apart from floating-point rounding in summed fluid volumes. Compared with the original run, the deterministic run assigns a small number of patients differently, mostly in eICU-CRD; see the note on reported numbers below.

## Key definitions

- Anion gap (AG) = Na − Cl − HCO3. Albumin-corrected anion gap (AAG) = AG + 2.5 × (4.5 − albumin, g/dL); 4.0 g/dL in the sensitivity analysis.
- Index: first ICU blood gas with bicarbonate below 22 mmol/L in adults (first ICU stay).
- Isolated NAGMA: AAG 8 to 12 mmol/L. Mixed NAGMA: AAG above 12 mmol/L with (AAG − 12)/(24 − HCO3) below 0.8.
- Unexplained: no recorded contributing factor in the hierarchical cascade (acute kidney injury, resolving high anion gap acidosis, chronic or other kidney disease, gastrointestinal loss, recorded chloride load, recovery from hypocapnia, diabetic ketoacidosis, tubule-active drugs, urinary diversion), after removal of patients admitted from surgery.

Full definitions are given in Supplementary Table S1 of the manuscript.

## Reported numbers

The numbers in the submitted manuscript come from the original run of these statements, before tie-breaking was added. Running this repository reproduces them, except for the following differences caused by the ties described above:

| Quantity | Manuscript | This code |
|---|---|---|
| eICU-CRD, patients included | 8,520 | 8,524 |
| MIMIC-IV, NAGMA component | 3,249 | 3,248 (one fewer acute kidney injury) |
| eICU-CRD, NAGMA component | 3,686 | 3,682 |
| eICU-CRD, unexplained (isolated / mixed) | 937 (203 / 734) | 935 (202 / 733) |
| eICU-CRD, unexplained hospital deaths | 212 | 213 |
| eICU-CRD, unexplained patients in the mortality models | 807 | 806 |
| eICU-CRD, matched pairs | 119 | 118 |

All other cascade steps, the MIMIC-IV unexplained group (613: 119 isolated, 494 mixed) and the counts not listed here are identical. Any change to the manuscript numbers after revision will be reflected here.

## Citation

If you use this code, please cite the manuscript (reference to be added on publication) and the data sources:

- Johnson A, Bulgarelli L, Pollard T, Gow B, Moody B, Horng S, Celi LA, Mark R. MIMIC-IV (version 3.1). PhysioNet. 2024. RRID:SCR_007345. https://doi.org/10.13026/kpb9-mt58
- Johnson AEW, Bulgarelli L, Shen L, et al. MIMIC-IV, a freely accessible electronic health record dataset. Sci Data. 2023;10:1. https://doi.org/10.1038/s41597-022-01899-x
- Pollard T, Johnson A, Raffa J, Celi LA, Badawi O, Mark R. eICU Collaborative Research Database (version 2.0). PhysioNet. 2019. RRID:SCR_007345. https://doi.org/10.13026/C2WM1R
- Pollard TJ, Johnson AEW, Raffa JD, Celi LA, Mark RG, Badawi O. The eICU Collaborative Research Database, a freely available multi-center database for critical care research. Sci Data. 2018;5:180178. https://doi.org/10.1038/sdata.2018.178
- Pollard T, Moody BE, Lehman L, Gow B, Fernandes C, Xie C, Johnson A, Mark RG, Heldt T. PhysioNet as a global platform for biomedical research. Nature Health. 2026. https://doi.org/10.1038/s44360-026-00096-z

## Licence

MIT. See `LICENSE`.
