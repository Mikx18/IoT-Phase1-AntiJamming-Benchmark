# IoT-Phase1-AntiJamming-Benchmark

## 1. Purpose

This dataset is the frozen Phase 1 benchmark used for the anti-jamming component of the paper.
It is intended as a **controlled, reproducible benchmark** for few-shot anti-jamming evaluation,
not as a fully realistic wideband RF propagation benchmark.

The benchmark is aligned to the locked paper design:

- Total size: **4000 mixtures**
- Signal model: **BPSK**
- Segment length: **1024 samples**
- Sampling rate: **4 kHz**
- Observation model: **x_jam = s + j + n**
- Noise model: **AWGN only**
- SNR: **20 dB fixed**
- Jammer classes: **MTI, BNI, CSI, SWI**
- Seen jammers: **MTI, BNI, CSI**
- Unseen target jammer: **SWI**

## 2. Benchmark split design

### Seen-jammer pool

- Total: **3000 mixtures**
- Jammer families: **MTI, BNI, CSI**
- Pretraining ISR set: **{0, 2, 4, 6, 8} dB**
- Per jammer-ISR cell: **200 mixtures**
- Per cell split: **160 train + 40 validation**

This yields:

- **Seen_Train = 2400 mixtures**
- **Seen_Val = 600 mixtures**

### SWI adaptation reservoir

- Total: **900 mixtures**
- Intended use: support-set sampling for few-shot adaptation only
- Support shots: **1, 5, 10**
- Support samples must be drawn only from this reservoir

### SWI fixed test bank

- Total: **100 mixtures**
- Intended use: fixed unseen target-jammer evaluation only
- Must remain disjoint from support sampling across all runs

## 3. Folder structure

```text
Phase1_FinalDataset/
    Seen_Pool_Raw/
    Seen_Train/
    Seen_Val/
    SWI_Reservoir_Raw/
    SWI_TestBank_Raw/
    configs/
    manifests/
    validation_reports/
```

Recommended interpretation:

- `Seen_Pool_Raw/` = archived raw per-cell sessions before train/val split
- `Seen_Train/` = seen-jammer training split
- `Seen_Val/` = seen-jammer validation split
- `SWI_Reservoir_Raw/` = support-sampling reservoir
- `SWI_TestBank_Raw/` = fixed unseen test bank
- `configs/` = frozen generation/splitting scripts and saved configs
- `manifests/` = split and generation manifests
- `validation_reports/` = integrity-validation reports

## 4. What has been generated and validated

### Seen split

All 15 seen-jammer cells were generated and validated.
Each cell contains:

- **40 train scenarios = 160 frames**
- **10 validation scenarios = 40 frames**

Total seen split:

- **2400 train frames**
- **600 validation frames**

### SWI reservoir

- **225 scenarios × 4 frames = 900 frames**
- Validation passed

### SWI fixed test bank

- **25 scenarios × 4 frames = 100 frames**
- Validation passed

## 5. Integrity guarantees

The frozen dataset is intended to satisfy the following constraints:

1. No leakage between seen training and seen validation
2. No leakage between seen splits and SWI pools
3. No leakage between SWI adaptation reservoir and SWI fixed test bank
4. SWI fixed test bank remains constant across runs
5. Support samples are drawn only from the SWI adaptation reservoir
6. Generation and split bookkeeping are reproducible via frozen manifests and seeds

## 6. Scope and caveat

This release is structurally complete as a benchmark dataset, with one important caveat:

- The current frozen dataset is a **backbone-driven controlled benchmark**.
- If the paper or repository claims fully exposed aligned triples such as `clean_signal`, `jammer_signal`, and `jammed_signal`, then those exports must either already exist in the archived data or be produced by an explicit post-processing/export script.

In other words:

- The dataset is strong on **split discipline, reproducibility, counts, and integrity**.
- It should not be oversold as a high-realism RF channel benchmark unless further signal-export and semantic documentation are added.


## 7. Release contents

Safe public release contents should include:

- README
- frozen config scripts
- generation scripts
- split scripts
- validation scripts
- manifests
- validation reports
- archived benchmark outputs **only if redistribution rights are confirmed**

If redistribution rights are uncertain, release:

- scripts
- manifests
- validation tools
- instructions to regenerate the data locally

## 8. Citation and provenance

This dataset corresponds to the frozen Phase 1 benchmark used in the paper and should be referenced consistently across:

- manuscript Section 5 / evaluation description
- GitHub README
- any data-availability statement

## 9. Release status

This benchmark has been generated, partitioned, and validated under the frozen release configuration. Public release is appropriate provided that redistribution rights are confirmed and that any claimed aligned-signal exports are either already included or explicitly documented through a post-processing/export pipeline.


## 10. Availability

- GitHub repository: https://github.com/Mikx18/IoT-Phase1-AntiJamming-Benchmark
- Zenodo archive / DOI: [to be added]
- Upstream signal-generation framework provenance: ChangShuo Radio Data (CSRD)
