# Data policy

Three layers. Every dataset follows the same rule.

| Layer | What | Where | When |
|---|---|---|---|
| 1. Manifest | per-run `SHA256SUMS`, run metadata, small summaries (`*.txt`), image package lists | **git**: `data/manifests/<run>/`, `data/manifests/images/` | always |
| 2. Raw data | CSVs, pcaps, logs | **GitHub Release**, one tag per milestone (`data-m2`), assets are `.tar.gz` | during development |
| 3. Publication | the same assets | **Zenodo** (GitHub release integration, citable DOI) | when the thesis or an artifact is submitted |

Not used, on purpose: a separate data repository (extra upkeep) and Git LFS (quotas).

`results/` is git-ignored. Raw data never enters git history.

## Workflow after a measurement

```bash
tools/hash-results.sh <run>                       # data/manifests/<run>/SHA256SUMS + small summaries
tools/pack-data.sh <run> <asset-name>             # results/_release/<asset-name>.tar.gz (+ .sha256)
git add data/manifests && git commit              # then push
```

Record the run, the date, the commit and the tarball SHA-256 in `logbook.md`. Publishing the release needs an authenticated person:

```bash
gh release create data-m2 --title "data-m2" \
  --notes "Raw data for M2. Manifests: data/manifests/. Tarball hashes: see logbook.md" \
  results/_release/data-m2-baseline.tar.gz        results/_release/data-m2-baseline.tar.gz.sha256 \
  results/_release/data-m2-crosscheck.tar.gz      results/_release/data-m2-crosscheck.tar.gz.sha256 \
  results/_release/data-m2-etapa1-historico.tar.gz results/_release/data-m2-etapa1-historico.tar.gz.sha256 \
  results/_release/data-m2-invalido-rajada.tar.gz  results/_release/data-m2-invalido-rajada.tar.gz.sha256
```

To check a download: `tar -xzf <asset>.tar.gz` and compare with `data/manifests/<run>/SHA256SUMS` (`cd <run> && sha256sum -c <path-to>/SHA256SUMS`).

## Datasets of M2

| Run | Content | Status |
|---|---|---|
| `m2_baseline_2026-12-04` | 25 Hz × 200 s baselines (100 B, 24 B), loopback calibration, real-time factor | **valid** |
| `m2_crosscheck_2026-12-04` | c2probe vs MAVLink TIMESYNC (phases A and B), `gtp_mavlink.pcap`, MAVLink decode | **valid** |
| `etapa1_historico` | stage-1 ICMP ping, single-network topology | **historical**, not comparable |
| `INVALIDO_rajada_2026-12-04` | first M2 baseline, measured as a burst (<2 s) because of a probe defect | **invalid**, kept as evidence |

`compose/baseline_rtt_etapa1.txt` was removed from the working tree and now lives in `etapa1_historico`. It remains in git history before commit of this change; history is not rewritten.

## Image contents

`tools/image-manifest.sh` writes `dpkg-query -W` and `pip freeze` of each locally built image to `data/manifests/images/`. Base images are pinned by digest; apt packages are not pinned, so these lists are what you compare if a rebuild behaves differently.
