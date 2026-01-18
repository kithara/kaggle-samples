---
name: kaggle-samples
description: Randomly sample images from Kaggle dataset directories, upload to Google Cloud Storage, and generate Vertex AI training manifests. Use when working with large image datasets and need to create smaller balanced subsets for prototyping, testing, or ML training. Handles multi-category datasets like image classification folders.
license: MIT
compatibility: Requires bash, shuf (GNU coreutils). Works in Git Bash on Windows, Linux, and macOS. GCS upload requires gsutil (Google Cloud SDK).
metadata:
  author: kithara
  version: "1.3"
---

# Kaggle Image Sampling

Randomly sample images from Kaggle dataset subdirectories to create balanced subsets.

## When to Use

- Creating smaller sample sets from large Kaggle image datasets
- Quick prototyping and testing with reduced data
- Building balanced validation/test sets
- Sharing smaller dataset subsets with collaborators

## Quick Usage

When the user asks to sample images from a dataset with category subdirectories:

```bash
# Set source and destination paths
SRC="<source_directory>"
DST="<destination_directory>"

# Create destination directories
mkdir -p "$DST/<category1>" "$DST/<category2>" "$DST/<category3>"

# Sample N random images from each category
for category in <category1> <category2> <category3>; do
  ls "$SRC/$category" | shuf -n <count> | while read file; do
    cp "$SRC/$category/$file" "$DST/$category/"
  done
  echo "$category: $(ls "$DST/$category" | wc -l) files copied"
done
```

## Example

**User request:** "Sample 100 random images from each category in the shoe dataset"

```bash
SRC="/path/to/Shoe_vs_Sandal_vs_Boot_Dataset"
DST="/path/to/samples-01"

mkdir -p "$DST/Boot" "$DST/Sandal" "$DST/Shoe"

for category in Boot Sandal Shoe; do
  ls "$SRC/$category" | shuf -n 100 | while read file; do
    cp "$SRC/$category/$file" "$DST/$category/"
  done
  echo "$category: $(ls "$DST/$category" | wc -l) files copied"
done
```

## Reusable Script

A bash script is included at `scripts/sample_images.sh`:

```bash
# Make executable (first time only)
chmod +x scripts/sample_images.sh

# Usage
./scripts/sample_images.sh [options] <source_dir> <dest_dir> <count> [categories...]

# With explicit categories
./scripts/sample_images.sh /path/to/dataset /path/to/samples 100 Boot Sandal Shoe

# Auto-detect categories (uses all subdirectories)
./scripts/sample_images.sh /path/to/dataset /path/to/samples 50
```

### Script Options

| Option | Description |
|--------|-------------|
| `--gcs-bucket <gs://...>` | Upload samples to Google Cloud Storage after local copy |
| `--gsutil-path <path>` | Path to gsutil binary (default: gsutil in PATH) |
| `--manifest <filename>` | Generate Vertex AI CSV manifest (requires --gcs-bucket) |
| `--split <train/val/test>` | Data split percentages (default: 80/10/10) |

## Google Cloud Storage Upload

The script supports uploading sampled images directly to GCS using `gsutil`.

### Prerequisites

- Google Cloud SDK installed with `gsutil`
- Authenticated with `gcloud auth login`
- Write access to target GCS bucket

### Usage with GCS

```bash
# Sample and upload to GCS
./scripts/sample_images.sh \
  --gcs-bucket gs://my-bucket/footwear_samples \
  /path/to/dataset /path/to/local_samples 100 Boot Sandal Shoe

# With custom gsutil path (non-standard installation)
./scripts/sample_images.sh \
  --gsutil-path /opt/google-cloud-sdk/bin/gsutil \
  --gcs-bucket gs://my-bucket/footwear_samples \
  /path/to/dataset /path/to/local_samples 100
```

### Example

**User request:** "Sample 100 images from the shoe dataset and upload to my GCS bucket"

```bash
./scripts/sample_images.sh \
  --gcs-bucket gs://udemy-gcvertex-01-vision-automml-01/footwear_ml_samples-02 \
  "/path/to/Shoe vs Sandal vs Boot Dataset" \
  /path/to/footwear_ml_samples-02 \
  100 Boot Sandal Shoe
```

### Quick Inline Usage (without script)

```bash
# Set variables
SRC="/path/to/dataset"
DST="/path/to/samples"
BUCKET="gs://my-bucket/samples"

# Sample locally
for category in Boot Sandal Shoe; do
  mkdir -p "$DST/$category"
  ls "$SRC/$category" | shuf -n 100 | while read file; do
    cp "$SRC/$category/$file" "$DST/$category/"
  done
done

# Upload to GCS
gsutil -m cp -r "$DST"/* "$BUCKET/"
```

## Vertex AI Training Manifest

Generate CSV manifest files compatible with [Vertex AI AutoML Vision](https://cloud.google.com/vertex-ai/docs/image-data/classification/prepare-data#csv).

### CSV Format

The manifest follows the Vertex AI specification:

| Column | Description |
|--------|-------------|
| ML_USE | Data split: `TRAINING`, `VALIDATION`, or `TEST` |
| GCS_FILE_PATH | Cloud Storage URI (e.g., `gs://bucket/path/image.jpg`) |
| LABEL | Category label (e.g., `Boot`, `Sandal`, `Shoe`) |

Example output:
```csv
TRAINING,gs://my-bucket/samples/Boot/boot_001.jpg,Boot
VALIDATION,gs://my-bucket/samples/Sandal/sandal_042.jpg,Sandal
TEST,gs://my-bucket/samples/Shoe/shoe_099.jpg,Shoe
```

### Usage with Manifest

```bash
# Sample, upload to GCS, and generate manifest with default 80/10/10 split
./scripts/sample_images.sh \
  --gcs-bucket gs://my-bucket/footwear_samples \
  --manifest data.csv \
  /path/to/dataset /path/to/local_samples 100 Boot Sandal Shoe

# Custom split: 70% training, 15% validation, 15% test
./scripts/sample_images.sh \
  --gcs-bucket gs://my-bucket/footwear_samples \
  --manifest data.csv \
  --split 70/15/15 \
  /path/to/dataset /path/to/local_samples 100
```

### Output

The manifest is saved both locally and uploaded to GCS:
- Local: `<dest_dir>/data.csv`
- GCS: `gs://bucket/path/data.csv`

### Using with Vertex AI

1. Navigate to Vertex AI > Datasets in Google Cloud Console
2. Create new dataset (Image classification)
3. Select "Import files from Cloud Storage"
4. Enter the manifest path: `gs://your-bucket/samples/data.csv`

## Key Commands

| Command | Purpose |
|---------|---------|
| `shuf -n 100` | Randomly shuffle and output first 100 lines |
| `ls \| shuf` | List files in random order |
| `while read file` | Process each filename |
| `wc -l` | Count files copied |
| `gsutil -m cp -r` | Parallel recursive copy to GCS |
| `gsutil ls` | List GCS bucket contents |

## Path Conversion (Windows)

| Windows | Git Bash |
|---------|----------|
| `C:\Users\...` | `/c/Users/...` |
| `D:\Data\...` | `/d/Data/...` |

## Validation

A test script is included at `scripts/test_skill.sh` to validate the skill works correctly.

### Running the Test

```bash
# Make executable (first time only)
chmod +x scripts/test_skill.sh

# Run validation (local only)
./scripts/test_skill.sh

# Run validation with GCS upload test
./scripts/test_skill.sh --gcs-bucket gs://my-bucket/test

# With custom gsutil path
./scripts/test_skill.sh --gsutil-path /path/to/gsutil --gcs-bucket gs://my-bucket/test
```

### What It Tests

| Test | Description |
|------|-------------|
| Script accessibility | Verifies sample_images.sh exists and is executable |
| Execute sampling | Runs the script on a mock dataset |
| Output structure | Confirms category directories are created |
| File counts | Validates correct number of files sampled |
| Randomness | Confirms different samples on re-run |
| Edge cases | Tests requesting more files than available |
| GCS upload (optional) | Tests upload to GCS bucket when --gcs-bucket is provided |
| CSV manifest (optional) | Tests Vertex AI manifest generation when --gcs-bucket is provided |

### Expected Output

```
=== Kaggle Samples Skill - Validation Test ===

Setting up test environment...
Created test dataset: 3 categories × 50 files

Test 1: Script accessibility
✓ PASS: sample_images.sh exists
✓ PASS: sample_images.sh is executable

Test 2: Execute sampling
✓ PASS: Script executed successfully

Test 3: Output directory structure
✓ PASS: Directory created: CategoryA/
✓ PASS: Directory created: CategoryB/
✓ PASS: Directory created: CategoryC/

Test 4: File counts
✓ PASS: CategoryA: 10 files (expected 10)
✓ PASS: CategoryB: 10 files (expected 10)
✓ PASS: CategoryC: 10 files (expected 10)

Test 5: Randomness check
✓ PASS: Samples are randomized (different results on re-run)

Test 6: Edge case - oversized sample request
✓ PASS: Gracefully handled oversized request (got 50 of 50 available)

Test 7: GCS Upload (SKIPPED - no --gcs-bucket provided)
Test 8: Vertex AI CSV Manifest (SKIPPED - no --gcs-bucket provided)

=== Test Summary ===
Passed: 12
Failed: 0

All tests passed!
```

With `--gcs-bucket` option, Tests 7-8 will show:

```
Test 7: GCS Upload
✓ PASS: gsutil found at: gsutil
✓ PASS: Script with GCS upload executed successfully
✓ PASS: GCS upload verified: 5 files in bucket
Cleaning up GCS test files...
✓ PASS: GCS test cleanup complete

Test 8: Vertex AI CSV Manifest
✓ PASS: Script with manifest generation executed successfully
✓ PASS: Local manifest file created: data.csv
✓ PASS: Manifest has correct line count: 20
✓ PASS: Manifest CSV format is valid
✓ PASS: Manifest uploaded to GCS
Cleaning up GCS manifest test files...
✓ PASS: GCS manifest test cleanup complete
```
