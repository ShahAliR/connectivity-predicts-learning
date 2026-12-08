# Resting-state connectivity predicts learning speed (confirmatory, active-arm)

This repository predicts how fast a person learns from their resting-state
functional connectivity, measured before they do the task. We test the idea in two
independent cohorts that learn two different things:

- **OLM**: object-location learning. Seed is right occipito-temporal cortex (**rOTC**), with 9 target ROIs.
- **APPL**: associative picture-pseudoword learning. Seed is left ventral IFG (**lvIFG**), with 7 target ROIs.

The seeds, the target ROIs, and the networks they sit in all come from an earlier
study (Shahbabaie et al., 2026). We did not choose them here; we confirm them. The
learning score is `rt_speedup`: how steeply reaction time falls across learning
stages, where a steeper fall means faster learning. An elastic-net model reads the
seed-to-ROI connectivity and predicts that score, judged by nested cross-validation
and a permutation test. Motor and attention control seeds then ask the key question:
is the prediction specific to the task network, or would any seed do as well?

---

## What you need

**Preprocessing and denoising**

| Tool | Version |
|---|---|
| fMRIPrep | 24.1.1 |
| CONN toolbox | 25.a |
| SPM | 12 |
| MATLAB | R2025a (25.1.0.2943329) |

**Analysis (Python)**

| Package | Version |
|---|---|
| Python | 3.13.13 |
| julearn | 0.3.5 |
| scikit-learn | 1.8.0 |
| numpy | 2.5.2 |
| pandas | 3.0.5 |
| scipy | 1.18.1 |
| statsmodels | 0.14.6 |
| nibabel | 5.4.2 |
| matplotlib | 3.11.1 |

```
pip install julearn==0.3.5 scikit-learn==1.8.0 numpy==2.5.2 pandas==3.0.5 \
    scipy==1.18.1 statsmodels==0.14.6 nibabel==5.4.2 matplotlib==3.11.1
```

---

## MRI acquisition

All data were acquired on a 3 T Siemens MAGNETOM Vida scanner with a 64-channel
head-neck coil (Siemens Healthineers, Germany).

Functional MRI used a multiband EPI sequence (CMRR, University of Minnesota) with
simultaneous multislice (SMS) acceleration for high temporal resolution and
whole-brain coverage (Setsompop et al., 2012). Parameters: 2 x 2 x 2 mm3 voxels,
TR = 1,000 ms, TE = 30 ms, flip angle = 60 deg, FOV = 220 mm, multiband factor = 6,
GRAPPA acceleration = 2, anterior-posterior phase encoding. Each resting-state session
was two 10-min runs of 600 volumes (1,200 volumes per session); task sessions ran
about 30 min (1,800 volumes). Field maps were acquired for distortion correction.

Structural reference used a high-resolution T1-weighted MPRAGE (0.9 mm isotropic;
TR = 2,700 ms, TE = 3.7 ms, TI = 1,090 ms) and a T2-weighted image (0.9 mm isotropic;
TR = 2,500 ms, TE = 349 ms), both used to normalise the functional images.

---

## Where the files live

Everything the analysis touches sits under `code/`:

```
BIDS_active/
|-- derivatives/
|   |-- fmriprep/                         # fMRIPrep output (MNI152NLin6Asym, res-02)
|   `-- Conn_script_based/
|       |-- masks/                        # seed & ROI masks (6 mm spheres, res-2)
|       |-- conn_rsfmri_denoising_APPL/results/preprocessing/   # ROI_Subject*.mat (APPL)
|       `-- conn_rsfmri_denoising_phase2/results/preprocessing/ # ROI_Subject*.mat (OLM)
`-- code/                                 # scripts, derived CSV/TSV, figures
```

All seeds are 6 mm spheres in MNI152NLin6Asym, 2 mm (`res-02`).

---

## Configuration

The scripts read all paths from environment variables, so no absolute paths are
written into the code. Set these to your own locations before running anything:

```bash
export BIDS_ROOT=/path/to/BIDS_active          # BIDS dataset (sub-*/, code/, derivatives/)
export MLPROJ_ROOT=/path/to/ML_project_BIDS    # project derivatives (edges, targets, figures)
export BIDS_RAW_ROOT=/path/to/BIDS             # raw BIDS, used only by the control-seed step
```

The fMRIPrep shell script (step 00) reads `BIDS_ROOT` directly. The notebooks read
whichever of the three they need with `os.environ`. If a variable is unset, a script
either stops with a clear message or falls back to a placeholder path, so you will
notice immediately rather than running against the wrong data.

---

## The pipeline, in order

Scripts come in OLM/APPL pairs, numbered `_1` (OLM) and `_2` (APPL). Run each pair
before moving on.

### 00: Preprocessing

**`00_fMRIPrep_parallel_phase2.sh`** runs fMRIPrep on the anatomical and
resting-state scans, giving MNI152NLin6Asym at 2 mm. This is a standalone shell
script, so it reads the dataset path from the `BIDS_ROOT` environment variable
rather than `config.yaml`. Set it before running:

```bash
export BIDS_ROOT=/path/to/BIDS_active
./00_fMRIPrep_parallel_phase2.sh
```

### 01: Merge confounds

**`01_1_merge_confounds_OLM.ipynb`**, **`01_2_merge_confounds_APPL.ipynb`** gather the
fMRIPrep confound regressors each cohort's CONN denoising will use.

### 01_3 / 01_4: Define target ROIs

**`01_3_split_OLMoverlap_into_ROIs_LgtB.ipynb`**, **`01_4_split_APPLoverlap_into_ROIs_LgtB.ipynb`**
partition the Learning > Baseline group-overlap maps into the 9 OLM and 7 APPL target ROI
masks. The overlap maps were generated in the prior overlap study (Shahbabaie et al., 2026)
and serve here as fixed inputs; these scripts only partition them. The Harvard-Oxford atlas (cortical thr25,
plus subcortical for APPL) labels each overlap voxel, split by hemisphere, so every ROI is
overlap-voxels inside one atlas region on one side (empirical voxels only, never expanded).
One binary mask per ROI, loaded into CONN at step 02. The ROI list and the full method are
in the Methods.

### 02: CONN denoising

**`02_1_conn_denoising_OLM_phase2.m`**, **`02_2_conn_denoising_APPL_phase2.m`** denoise
the resting-state series in CONN with the seed and all target ROIs loaded, and write
one `ROI_Subject###_Condition001.mat` per subject (a separate CONN project per cohort).

### 03: Blinding check

**`03_1_check_OLM_blinding.ipynb`**, **`03_2_check_APPL_blinding.ipynb`** read the
blinding files and work out which resting-state session is stimulation-free for each
subject, so later steps use the right one.

### 04: Behavioural targets

**`04_1_extract_OLM_task_logs_phase2.ipynb`**,
**`04_2_extract_APPL_task_logs_phase2.ipynb`** turn the task logs into
`desc-{OLM,APPL}_behaviouraltargets_phase2.tsv`. The target `rt_speedup` is the
negated slope of log-RT on learning stage (correct trials only; per subject we drop
RT < 150 ms and anything beyond 3x the MAD of log-RT). The scripts also compute the
secondary measures `learning_rate`, `final_acc` and `final_acc_logit`.

Logs are also checked for truncation. Two subjects fail this check and stay
out of every model: **sub-1140** (OLM) and **sub-3173** (APPL), both with an
incomplete final learning block.

### 05: Seed-to-ROI edges

**`05_1_extract_seed_to_ROI_edges_OLM.ipynb`** (seed `OTC`) writes
`OLM_edges_plus_targets.csv`.
**`05_2_extract_seed_to_ROI_edges_APPL.ipynb`** (seed `IFG`) writes
`APPL_edges_plus_targets.csv`.

Each script reads the CONN `ROI_Subject*.mat`, pulls the seed and ROI series by name,
correlates the seed with each ROI, Fisher-z transforms the correlations, and merges
the result with the targets. The two cohorts pick their session differently, because
their designs differ:

- **OLM** uses each subject's head resting-state session. `head_rs_session` in
  `randomization_77_final.csv` names it; ses-1 maps to Condition001, ses-2 to
  Condition002; `conditionweights` slices the session's 1200 timepoints out of the
  2400 concatenation. `participants_ml_P1_final.csv` cross-checks the CONN order.
- **APPL** uses the sham (stimulation-free) session, which `appl_blinding_by_session.csv`
  marks as `geso`. The two sessions are concatenated, so the script index-slices
  ses-1 as [0:1200] and ses-2 as [1200:2400].

### 06: Inspect the data before modelling

**`06_plot_rt_speedup_scatter.ipynb`** plots each edge against the target, shows the
distributions, and runs the outlier detection that justifies the two exclusions
above. It drops sub-1140 and sub-3173 in memory, so the `*_edges_plus_targets` files
stay untouched.

### 07: Real-seed models

**`07_1_model_OLM_rt_speedup_phase2.ipynb`** (`SEED_TAG="rOTC"`) and
**`07_2_model_APPL_rt_speedup_phase2.ipynb`** (`SEED_TAG="lIFG"`) fit the primary-outcome
(`rt_speedup`) models. The secondary targets (`learning_rate`, `final_acc_logit`) use the same
notebook with a different `TARGET`, and are not shipped separately.

Each model is an elastic-net fit with julearn. Features are z-scored inside each fold.
The outer loop is a repeated continuous-stratified 5-fold (5 repeats, 3 bins); the
inner loop is a 5-fold grid over alpha and L1-ratio; a 1000-run permutation test gives
the p-value. Run every model at `RANDOM_STATE` = 1 and 42. The real-seed notebooks
also run the Haufe transform, which turns the elastic-net weights into an
interpretable activation pattern (which edges actually carry the signal). Outputs
carry both tags:
`model_{TASK}_{RANDOM_STATE}_{SEED}_rt_speedup_{scores.csv, perm.npy, predictions.csv, summary.tsv}`.

### 08: Prediction figure

**`08_prediction_figure_tagged.ipynb`** draws the predicted-vs-observed scatter with
the r and permutation p on the panel and R2 plus MAE in the caption, next to the
permutation null. Run it per task, seed and random state.

### 09: Control seeds and a second CONN pass

The control seeds are not in the first CONN denoising, so they go through CONN a
second time before their edges can be extracted.

**`09_0_make_control_seeds.ipynb`** builds all five control seeds as 6 mm spheres from
MNI coordinates, on the same res-2 grid as the task seeds. Motor seeds (anatomical
control) sit in primary motor cortex: lM1 [-28, -22, 63], rM1 [28, -22, 63]. Attention
seeds lie outside the task networks: rIPS [27, -63, 54] and rTPJ [52, -50, 28], with
lIPS [-24, -60, 54] available for a hemisphere-matched OLM version. OLM uses lM1 and
APPL uses rM1 as its anatomical control.

Before extracting control edges, add all five control seeds as ROIs to both CONN
projects and re-run `02_1` and `02_2`. CONN only writes timeseries
for the ROIs loaded at denoising time, so without this re-run the control seeds never
reach the `.mat` files.

**`09_1_extract_seed_to_ROI_edges_OLM_control.ipynb`** (`SEED` in {`lM1`,`rIPS`,`rTPJ`})
and **`09_2_extract_seed_to_ROI_edges_APPL_control.ipynb`** (`SEED` in
{`rM1`,`rIPS`,`rTPJ`}) then build the control design matrices. They reuse the same ROIs
and the same session logic as step 05, swap the seed, and tag every output so no
control run overwrites the real files or another seed:
`{TASK}_{SEED}_edges_plus_targets{_phase2}.csv`.

### 10: Control-seed models and specificity table

**`10_1_model_OLM_control_seed_rt_speedup_phase2.ipynb`** (`SEED_TAG` in
{`lM1`,`rIPS`,`rTPJ`}) and **`10_2_model_APPL_control_seed_rt_speedup_phase2.ipynb`**
(`SEED_TAG` in {`rM1`,`rIPS`,`rTPJ`}) run the same model, CV and exclusions as the real
seed, once per control seed and random state. The last cell of each notebook gathers
every tagged `summary.tsv` into one master table per cohort:

- `control_specificity_OLM_rt_speedup.tsv`
- `control_specificity_APPL_rt_speedup.tsv`

One row per seed and random state, holding mean fold-r, R2, MAE and the permutation p.

### 11: Specificity figures

**`11_1_make_specificity_figures_OLM.ipynb`**, **`11_2_make_specificity_figures_APPL.ipynb`**
read the two master tables and draw the grouped bar chart (task seed against each
control), one figure per random state.

---

## Conventions worth knowing

- **Exclusions:** sub-1140 (OLM) and sub-3173 (APPL), both truncated logs. Analysed n = 76 (OLM), 73 (APPL).
- **Random states:** every model runs at 1 and 42; the estimates hold across both.
- **Filename tags:** every model output carries `{RANDOM_STATE}` and `{SEED}`, so a new run never overwrites an old one (for example `model_OLM_1_rOTC_rt_speedup_perm.npy`). Never fall back to untagged names.
- **Target scaling:** `rt_speedup` is multiplied by 1000 inside the model. This is a linear rescaling and leaves r and R2 unchanged.
- **Primary metric:** the mean, across the 25 outer folds, of the predicted-vs-observed Pearson r, reported with its permutation p. R2 and MAE sit alongside it.

---

## Headline result

| Task | Seed (role) | r (rs=1) | perm p | R2 (rs=1) |
|---|---|---|---|---|
| OLM | rOTC (task) | 0.26 | .025 | +0.02 |
| OLM | lM1 / rIPS / rTPJ (control) | 0.04 / 0.08 / 0.14 | n.s. | all < 0 |
| APPL | lvIFG (task) | 0.30 | .017 | +0.03 |
| APPL | rM1 / rIPS / rTPJ (control) | 0.13 / -0.18 / 0.06 | n.s. | all < 0 |

The task seeds predict `rt_speedup` and the control seeds do not. Every control seed
lands at a negative R2 and a non-significant permutation p, in both cohorts and at both
random states. So the effect belongs to the task network. General attention or a
whole-brain confound would have shown up in the control seeds, and it did not.

---

## Citations

Seeds, ROIs and the network definition:

> Shahbabaie A, Abdelmotaleb M, Kocataş H, Niemann F, Antonenko D, Flöel A, Meinzer M (2026).
> *Multimodal imaging-based targeting approach for network-level brain stimulation.*
> Frontiers in Neuroscience 20:1803897. doi:10.3389/fnins.2026.1803897

Control-seed coordinates: Machner et al. (2022, *Front. Hum. Neurosci.*);
Scholz et al. (2009, *PLoS ONE*); Krall et al. (2015, *Brain Struct. Funct.*).
