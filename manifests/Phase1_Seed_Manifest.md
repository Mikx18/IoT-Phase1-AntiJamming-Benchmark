# Phase 1 Seed Manifest

This file freezes the randomization plan for the Phase 1 benchmark so the dataset and the 5-run adaptation protocol are reproducible.

## Frozen dataset-generation seeds

- Seen-pool generation base seed: **31000**
  - Cell seed rule: `31000 + (cell_index - 1)`
- Seen train/validation split base seed: **41000**
  - Cell split seed rule: `41000 + (cell_index - 1)`
- SWI adaptation reservoir generation seed: **51000**
- SWI fixed test-bank generation seed: **52000**

## Frozen 5-run adaptation seeds

| Run | Support-sampling seed | Model-init seed |
|---|---:|---:|
| Run 1 | 61001 | 62001 |
| Run 2 | 61002 | 62002 |
| Run 3 | 61003 | 62003 |
| Run 4 | 61004 | 62004 |
| Run 5 | 61005 | 62005 |

## Support-sampling rule

Within each run, use the **same support-sampling seed** to draw support samples from the **900-sample SWI adaptation reservoir only**.

For fair shot-count comparison, do **nested support sets** inside each run:

- 1-shot subset is contained in the 5-shot subset
- 5-shot subset is contained in the 10-shot subset

So the run-specific support identity is held constant as shot count increases, reducing confounding from random support replacement.

## Leakage rule

- Seen train/validation data must never be used as SWI support or SWI test data.
- SWI support samples must come only from the **900-sample SWI reservoir**.
- The **100-sample SWI fixed test bank** must remain unchanged and disjoint from all support samples in every run.

## Recommended repository placement

Place both of these files under:

`Phase1_FinalDataset/manifests/`

- `Phase1_Seed_Manifest.csv`
- `Phase1_Seed_Manifest.md`
