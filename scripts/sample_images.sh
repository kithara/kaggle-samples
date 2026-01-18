#!/bin/bash
# =============================================================================
# sample_images.sh - Randomly sample images from Kaggle dataset subdirectories
# =============================================================================
#
# Usage: ./sample_images.sh [options] <source_dir> <dest_dir> <sample_count> [categories...]
#
# Arguments:
#   source_dir    - Path to the dataset directory containing category subdirectories
#   dest_dir      - Path where sampled images will be copied (created if not exists)
#   sample_count  - Number of images to randomly sample from each category
#   categories    - (Optional) Space-separated list of category folder names
#                   If not provided, all subdirectories will be used
#
# Options:
#   --gcs-bucket <gs://bucket/path>  Upload samples to Google Cloud Storage
#   --gsutil-path <path>             Path to gsutil (default: gsutil in PATH)
#   --manifest <filename>            Generate Vertex AI CSV manifest (default: data.csv)
#   --split <train/val/test>         Data split percentages (default: 80/10/10)
#
# Examples:
#   # Sample 100 images from each category in a shoe dataset
#   ./sample_images.sh /path/to/Shoe_Dataset /path/to/samples 100 Boot Sandal Shoe
#
#   # Auto-detect categories (all subdirectories)
#   ./sample_images.sh /path/to/dataset /path/to/samples 50
#
#   # Sample and upload to GCS
#   ./sample_images.sh --gcs-bucket gs://my-bucket/samples /path/to/dataset /path/to/samples 100
#
#   # With custom gsutil path
#   ./sample_images.sh --gsutil-path /opt/google-cloud-sdk/bin/gsutil \
#                      --gcs-bucket gs://my-bucket/samples /path/to/dataset /path/to/samples 100
#
#   # Generate Vertex AI manifest with custom split
#   ./sample_images.sh --gcs-bucket gs://my-bucket/samples --manifest data.csv --split 70/15/15 \
#                      /path/to/dataset /path/to/samples 100
#
# =============================================================================

set -e

# Color output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Default values
GCS_BUCKET=""
GSUTIL_PATH="gsutil"
MANIFEST_FILE=""
SPLIT_TRAIN=80
SPLIT_VAL=10
SPLIT_TEST=10

# Parse options
while [[ $# -gt 0 ]]; do
    case $1 in
        --gcs-bucket)
            GCS_BUCKET="$2"
            shift 2
            ;;
        --gsutil-path)
            GSUTIL_PATH="$2"
            shift 2
            ;;
        --manifest)
            MANIFEST_FILE="$2"
            shift 2
            ;;
        --split)
            IFS='/' read -r SPLIT_TRAIN SPLIT_VAL SPLIT_TEST <<< "$2"
            shift 2
            ;;
        -*)
            echo -e "${RED}Error: Unknown option $1${NC}"
            exit 1
            ;;
        *)
            break
            ;;
    esac
done

# Validate arguments
if [ $# -lt 3 ]; then
    echo -e "${RED}Error: Missing required arguments${NC}"
    echo "Usage: $0 [options] <source_dir> <dest_dir> <sample_count> [categories...]"
    echo "Options:"
    echo "  --gcs-bucket <gs://bucket/path>  Upload to Google Cloud Storage"
    echo "  --gsutil-path <path>             Path to gsutil binary"
    echo "  --manifest <filename>            Generate Vertex AI CSV manifest (requires --gcs-bucket)"
    echo "  --split <train/val/test>         Data split percentages (default: 80/10/10)"
    exit 1
fi

SOURCE_DIR="$1"
DEST_DIR="$2"
SAMPLE_COUNT="$3"
shift 3

# Check if source directory exists
if [ ! -d "$SOURCE_DIR" ]; then
    echo -e "${RED}Error: Source directory does not exist: $SOURCE_DIR${NC}"
    exit 1
fi

# Get categories from arguments or auto-detect from subdirectories
if [ $# -gt 0 ]; then
    CATEGORIES=("$@")
else
    echo -e "${YELLOW}Auto-detecting categories from subdirectories...${NC}"
    CATEGORIES=()
    for dir in "$SOURCE_DIR"/*/; do
        if [ -d "$dir" ]; then
            CATEGORIES+=("$(basename "$dir")")
        fi
    done
fi

if [ ${#CATEGORIES[@]} -eq 0 ]; then
    echo -e "${RED}Error: No categories found in source directory${NC}"
    exit 1
fi

echo -e "${GREEN}=== Image Sampling Script ===${NC}"
echo "Source:      $SOURCE_DIR"
echo "Destination: $DEST_DIR"
echo "Sample size: $SAMPLE_COUNT per category"
echo "Categories:  ${CATEGORIES[*]}"
echo ""

# Create destination directories
for category in "${CATEGORIES[@]}"; do
    mkdir -p "$DEST_DIR/$category"
done

# Sample images from each category
total_copied=0
for category in "${CATEGORIES[@]}"; do
    src_path="$SOURCE_DIR/$category"
    dst_path="$DEST_DIR/$category"

    if [ ! -d "$src_path" ]; then
        echo -e "${YELLOW}Warning: Category directory not found: $src_path${NC}"
        continue
    fi

    # Count available files
    available=$(ls "$src_path" 2>/dev/null | wc -l)

    if [ "$available" -eq 0 ]; then
        echo -e "${YELLOW}Warning: No files in $category${NC}"
        continue
    fi

    # Adjust sample count if not enough files
    actual_sample=$SAMPLE_COUNT
    if [ "$available" -lt "$SAMPLE_COUNT" ]; then
        actual_sample=$available
        echo -e "${YELLOW}Note: Only $available files available in $category${NC}"
    fi

    # Random sample and copy
    ls "$src_path" | shuf -n "$actual_sample" | while read -r file; do
        cp "$src_path/$file" "$dst_path/"
    done

    copied=$(ls "$dst_path" | wc -l)
    total_copied=$((total_copied + copied))
    echo -e "${GREEN}✓${NC} $category: $copied files copied"
done

echo ""
echo -e "${GREEN}Local sampling complete! Total files copied: $total_copied${NC}"

# =============================================================================
# GCS Upload (if bucket specified)
# =============================================================================
if [ -n "$GCS_BUCKET" ]; then
    echo ""
    echo -e "${YELLOW}Uploading to Google Cloud Storage...${NC}"
    echo "Bucket: $GCS_BUCKET"

    # Validate gsutil is available
    if ! command -v "$GSUTIL_PATH" &> /dev/null; then
        echo -e "${RED}Error: gsutil not found at: $GSUTIL_PATH${NC}"
        echo "Install Google Cloud SDK or specify path with --gsutil-path"
        exit 1
    fi

    # Upload with parallel transfers
    if "$GSUTIL_PATH" -m cp -r "$DEST_DIR"/* "$GCS_BUCKET/"; then
        echo ""
        echo -e "${GREEN}✓ GCS upload complete${NC}"

        # Verify upload by listing
        echo ""
        echo "Verifying upload..."
        for category in "${CATEGORIES[@]}"; do
            gcs_count=$("$GSUTIL_PATH" ls "$GCS_BUCKET/$category/" 2>/dev/null | wc -l)
            echo -e "${GREEN}✓${NC} $category: $gcs_count files in GCS"
        done
    else
        echo -e "${RED}Error: GCS upload failed${NC}"
        exit 1
    fi

    # =========================================================================
    # Generate Vertex AI CSV Manifest (if --manifest specified)
    # =========================================================================
    if [ -n "$MANIFEST_FILE" ]; then
        echo ""
        echo -e "${YELLOW}Generating Vertex AI CSV manifest...${NC}"
        echo "Split: TRAINING=$SPLIT_TRAIN% / VALIDATION=$SPLIT_VAL% / TEST=$SPLIT_TEST%"

        # Create manifest file path
        MANIFEST_PATH="$DEST_DIR/$MANIFEST_FILE"

        # Clear/create the manifest file (no header per Vertex AI spec)
        > "$MANIFEST_PATH"

        # Track counts for summary
        train_count=0
        val_count=0
        test_count=0

        # Process each category
        for category in "${CATEGORIES[@]}"; do
            # List all files in the GCS bucket for this category
            files=$("$GSUTIL_PATH" ls "$GCS_BUCKET/$category/" 2>/dev/null)

            # Process each file
            while IFS= read -r gcs_path; do
                [ -z "$gcs_path" ] && continue

                # Generate random number 1-100 for split assignment
                rand=$((RANDOM % 100 + 1))

                # Assign ML_USE based on split percentages
                if [ "$rand" -le "$SPLIT_TRAIN" ]; then
                    ml_use="TRAINING"
                    train_count=$((train_count + 1))
                elif [ "$rand" -le "$((SPLIT_TRAIN + SPLIT_VAL))" ]; then
                    ml_use="VALIDATION"
                    val_count=$((val_count + 1))
                else
                    ml_use="TEST"
                    test_count=$((test_count + 1))
                fi

                # Write CSV line: ML_USE,GCS_FILE_PATH,LABEL
                echo "$ml_use,$gcs_path,$category" >> "$MANIFEST_PATH"

            done <<< "$files"
        done

        echo -e "${GREEN}✓${NC} Manifest generated: $MANIFEST_PATH"
        echo "  TRAINING:   $train_count files"
        echo "  VALIDATION: $val_count files"
        echo "  TEST:       $test_count files"

        # Upload manifest to GCS
        echo ""
        echo "Uploading manifest to GCS..."
        if "$GSUTIL_PATH" cp "$MANIFEST_PATH" "$GCS_BUCKET/"; then
            echo -e "${GREEN}✓${NC} Manifest uploaded: $GCS_BUCKET/$MANIFEST_FILE"
        else
            echo -e "${RED}Error: Failed to upload manifest${NC}"
            exit 1
        fi
    fi
fi

echo ""
echo -e "${GREEN}Done!${NC}"
