# Unexplained normal anion gap metabolic acidosis in critical illness

Analysis code for the manuscript "Unexplained Normal Anion Gap Metabolic Acidosis in Critical Illness: Clinical Course and Potential Underlying Mechanisms".

The repository contains the Google BigQuery SQL used to build the cohorts, classify the acid-base disorder, run the hierarchical cascade of contributing factors and produce every table and figure of the manuscript and its supplementary material. It contains no patient-level data.

## Data sources

The queries run against the PhysioNet BigQuery copies of:

- MIMIC-IV version 3.1 (`physionet-data.mimiciv_3_1_*`)
- eICU Collaborative Research Database version 2.0 (`physionet-data.eicu_crd*`)

Access requires PhysioNet credentialing, completion of the required human-subjects training and signing of each database's data use agreement. This repository is published to meet the code-sharing requirement of those agreements.

## How to run

1. Obtain credentialed access to both databases on PhysioNet and link them to Google BigQuery.
2. Replace `YOUR_PROJECT.YOUR_DATASET` in every file with your own project and dataset for intermediate tables.
3. Run the files in `sql/` in numerical order. Each file creates the intermediate tables that later files read.

Notes:

- File `21_v6_v7_v8_tables_as_executed.sql` holds the CREATE statements of the cascade tables exactly as they were executed. Where it differs from files 18 to 20, file 21 is authoritative.
- Logistic models are fitted with a JavaScript user-defined function (iteratively reweighted least squares, cluster-robust sandwich standard errors) defined in files 24 and 25, not with BigQuery ML.
- Comments in the code are in Turkish.

## Key definitions

- Anion gap (AG) = Na − Cl − HCO3. Albumin-corrected anion gap (AAG) = AG + 2.5 × (4.5 − albumin, g/dL); 4.0 g/dL in the sensitivity analysis.
- Index: first ICU blood gas with bicarbonate below 22 mmol/L in adults (first ICU stay).
- Isolated NAGMA: AAG 8 to 12 mmol/L. Mixed NAGMA: AAG above 12 mmol/L with (AAG − 12)/(24 − HCO3) below 0.8.
- Unexplained: no recorded contributing factor in the hierarchical cascade (acute kidney injury, resolving high anion gap acidosis, chronic or other kidney disease, gastrointestinal loss, recorded chloride load, recovery from hypocapnia, diabetic ketoacidosis, tubule-active drugs, urinary diversion), after removal of patients admitted from surgery.

Full definitions are given in Supplementary Table S1 of the manuscript.

## Citation

If you use this code, please cite the manuscript (reference to be added on publication) and the data sources:

- Johnson A, Bulgarelli L, Pollard T, Gow B, Moody B, Horng S, Celi LA, Mark R. MIMIC-IV (version 3.1). PhysioNet. 2024. RRID:SCR_007345. https://doi.org/10.13026/kpb9-mt58
- Johnson AEW, Bulgarelli L, Shen L, et al. MIMIC-IV, a freely accessible electronic health record dataset. Sci Data. 2023;10:1. https://doi.org/10.1038/s41597-022-01899-x
- Pollard T, Johnson A, Raffa J, Celi LA, Badawi O, Mark R. eICU Collaborative Research Database (version 2.0). PhysioNet. 2019. RRID:SCR_007345. https://doi.org/10.13026/C2WM1R
- Pollard TJ, Johnson AEW, Raffa JD, Celi LA, Mark RG, Badawi O. The eICU Collaborative Research Database, a freely available multi-center database for critical care research. Sci Data. 2018;5:180178. https://doi.org/10.1038/sdata.2018.178
- Pollard T, Moody BE, Lehman L, Gow B, Fernandes C, Xie C, Johnson A, Mark RG, Heldt T. PhysioNet as a global platform for biomedical research. Nature Health. 2026. https://doi.org/10.1038/s44360-026-00096-z

## Licence

MIT. See `LICENSE`.
