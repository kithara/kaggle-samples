#!/bin/bash
# =============================================================================
# test_skill.sh - Validation test for kaggle-samples skill
# =============================================================================
#
# Usage: ./test_skill.sh [options] [test_dir]
#
# Arguments:
#   test_dir - Optional. Directory for test files (default: /tmp/kaggle-samples-test)
#
# Options:
#   --gcs-bucket <gs://...>  Test GCS upload functionality (requires gsutil)
#   --gsutil-path <path>     Path to gsutil binary (default: gsutil in PATH)
#
# This script:
#   1. Creates a temporary test dataset with mock files
#   2. Runs the sample_images.sh script
#   3. Validates the output (correct file counts, randomness)
#   4. Optionally tests GCS upload if --gcs-bucket is provided
#   5. Cleans up test files
#   6. Reports pass/fail status
#
# =============================================================================

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

# Default values
GCS_BUCKET=""
GSUTIL_PATH="gsutil"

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
        -*)
            echo -e "${RED}Error: Unknown option $1${NC}"
            exit 1
            ;;
        *)
            break
            ;;
    esac
done

# Get script directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SAMPLE_SCRIPT="$SCRIPT_DIR/sample_images.sh"

# Test directory
TEST_DIR="${1:-/tmp/kaggle-samples-test}"
SOURCE_DIR="$TEST_DIR/source"
DEST_DIR="$TEST_DIR/output"

# Test parameters
CATEGORIES=("CategoryA" "CategoryB" "CategoryC")
FILES_PER_CATEGORY=50
SAMPLE_COUNT=10

echo -e "${GREEN}=== Kaggle Samples Skill - Validation Test ===${NC}"
echo ""

# Track test results
TESTS_PASSED=0
TESTS_FAILED=0

pass() {
    echo -e "${GREEN}✓ PASS:${NC} $1"
    TESTS_PASSED=$((TESTS_PASSED + 1))
}

fail() {
    echo -e "${RED}✗ FAIL:${NC} $1"
    TESTS_FAILED=$((TESTS_FAILED + 1))
}

# Cleanup function
cleanup() {
    if [ -d "$TEST_DIR" ]; then
        rm -rf "$TEST_DIR"
    fi
}

# Cleanup on exit
trap cleanup EXIT

# =============================================================================
# Test Setup
# =============================================================================
echo -e "${YELLOW}Setting up test environment...${NC}"

# Clean any previous test
cleanup

# Create source directories with test files
for category in "${CATEGORIES[@]}"; do
    mkdir -p "$SOURCE_DIR/$category"
    for i in $(seq 1 $FILES_PER_CATEGORY); do
        touch "$SOURCE_DIR/$category/image_${category}_$(printf "%03d" $i).jpg"
    done
done

echo "Created test dataset: ${#CATEGORIES[@]} categories × $FILES_PER_CATEGORY files"
echo ""

# =============================================================================
# Test 1: Script exists and is executable
# =============================================================================
echo -e "${YELLOW}Test 1: Script accessibility${NC}"

if [ -f "$SAMPLE_SCRIPT" ]; then
    pass "sample_images.sh exists"
else
    fail "sample_images.sh not found at $SAMPLE_SCRIPT"
    exit 1
fi

if [ -x "$SAMPLE_SCRIPT" ]; then
    pass "sample_images.sh is executable"
else
    chmod +x "$SAMPLE_SCRIPT"
    pass "sample_images.sh made executable"
fi
echo ""

# =============================================================================
# Test 2: Run sampling script
# =============================================================================
echo -e "${YELLOW}Test 2: Execute sampling${NC}"

OUTPUT=$("$SAMPLE_SCRIPT" "$SOURCE_DIR" "$DEST_DIR" "$SAMPLE_COUNT" "${CATEGORIES[@]}" 2>&1)

if [ $? -eq 0 ]; then
    pass "Script executed successfully"
else
    fail "Script execution failed"
    echo "$OUTPUT"
fi
echo ""

# =============================================================================
# Test 3: Validate output directories created
# =============================================================================
echo -e "${YELLOW}Test 3: Output directory structure${NC}"

for category in "${CATEGORIES[@]}"; do
    if [ -d "$DEST_DIR/$category" ]; then
        pass "Directory created: $category/"
    else
        fail "Missing directory: $category/"
    fi
done
echo ""

# =============================================================================
# Test 4: Validate file counts
# =============================================================================
echo -e "${YELLOW}Test 4: File counts${NC}"

for category in "${CATEGORIES[@]}"; do
    count=$(ls "$DEST_DIR/$category" 2>/dev/null | wc -l)
    if [ "$count" -eq "$SAMPLE_COUNT" ]; then
        pass "$category: $count files (expected $SAMPLE_COUNT)"
    else
        fail "$category: $count files (expected $SAMPLE_COUNT)"
    fi
done
echo ""

# =============================================================================
# Test 5: Validate randomness (run twice, compare)
# =============================================================================
echo -e "${YELLOW}Test 5: Randomness check${NC}"

# Get first sample
first_sample=$(ls "$DEST_DIR/CategoryA" | sort | head -5 | tr '\n' ' ')

# Run again to a different destination
DEST_DIR2="$TEST_DIR/output2"
"$SAMPLE_SCRIPT" "$SOURCE_DIR" "$DEST_DIR2" "$SAMPLE_COUNT" "${CATEGORIES[@]}" > /dev/null 2>&1

# Get second sample
second_sample=$(ls "$DEST_DIR2/CategoryA" | sort | head -5 | tr '\n' ' ')

if [ "$first_sample" != "$second_sample" ]; then
    pass "Samples are randomized (different results on re-run)"
else
    # Could be coincidence with small samples, warn but don't fail
    echo -e "${YELLOW}⚠ WARN:${NC} Samples identical (may be coincidence with small dataset)"
fi
echo ""

# =============================================================================
# Test 6: Edge case - sample more than available
# =============================================================================
echo -e "${YELLOW}Test 6: Edge case - oversized sample request${NC}"

DEST_DIR3="$TEST_DIR/output3"
OUTPUT=$("$SAMPLE_SCRIPT" "$SOURCE_DIR" "$DEST_DIR3" 999 "CategoryA" 2>&1)

count=$(ls "$DEST_DIR3/CategoryA" 2>/dev/null | wc -l)
if [ "$count" -eq "$FILES_PER_CATEGORY" ]; then
    pass "Gracefully handled oversized request (got $count of $FILES_PER_CATEGORY available)"
else
    fail "Expected $FILES_PER_CATEGORY files, got $count"
fi
echo ""

# =============================================================================
# Test 7: GCS Upload (optional - only if --gcs-bucket provided)
# =============================================================================
if [ -n "$GCS_BUCKET" ]; then
    echo -e "${YELLOW}Test 7: GCS Upload${NC}"

    # Check if gsutil is available
    if ! command -v "$GSUTIL_PATH" &> /dev/null; then
        fail "gsutil not found at: $GSUTIL_PATH"
    else
        pass "gsutil found at: $GSUTIL_PATH"

        # Create a unique test path in the bucket
        GCS_TEST_PATH="$GCS_BUCKET/test_skill_$(date +%s)"
        DEST_DIR4="$TEST_DIR/output4"

        # Run sampling with GCS upload
        OUTPUT=$("$SAMPLE_SCRIPT" \
            --gsutil-path "$GSUTIL_PATH" \
            --gcs-bucket "$GCS_TEST_PATH" \
            "$SOURCE_DIR" "$DEST_DIR4" 5 "CategoryA" 2>&1)

        if [ $? -eq 0 ]; then
            pass "Script with GCS upload executed successfully"
        else
            fail "Script with GCS upload failed"
            echo "$OUTPUT"
        fi

        # Verify files in GCS
        gcs_count=$("$GSUTIL_PATH" ls "$GCS_TEST_PATH/CategoryA/" 2>/dev/null | wc -l)
        if [ "$gcs_count" -eq 5 ]; then
            pass "GCS upload verified: $gcs_count files in bucket"
        else
            fail "GCS upload verification failed: expected 5 files, got $gcs_count"
        fi

        # Cleanup GCS test files
        echo "Cleaning up GCS test files..."
        "$GSUTIL_PATH" -m rm -r "$GCS_TEST_PATH" 2>/dev/null || true
        pass "GCS test cleanup complete"
    fi
    echo ""

    # =========================================================================
    # Test 8: Vertex AI CSV Manifest Generation
    # =========================================================================
    echo -e "${YELLOW}Test 8: Vertex AI CSV Manifest${NC}"

    # Create a unique test path for manifest test
    GCS_TEST_PATH2="$GCS_BUCKET/test_manifest_$(date +%s)"
    DEST_DIR5="$TEST_DIR/output5"

    # Run sampling with GCS upload and manifest generation
    OUTPUT=$("$SAMPLE_SCRIPT" \
        --gsutil-path "$GSUTIL_PATH" \
        --gcs-bucket "$GCS_TEST_PATH2" \
        --manifest "data.csv" \
        --split "80/10/10" \
        "$SOURCE_DIR" "$DEST_DIR5" 10 "CategoryA" "CategoryB" 2>&1)

    if [ $? -eq 0 ]; then
        pass "Script with manifest generation executed successfully"
    else
        fail "Script with manifest generation failed"
        echo "$OUTPUT"
    fi

    # Check local manifest exists
    if [ -f "$DEST_DIR5/data.csv" ]; then
        pass "Local manifest file created: data.csv"
    else
        fail "Local manifest file not found"
    fi

    # Validate CSV format (should have 20 lines: 10 per category)
    line_count=$(wc -l < "$DEST_DIR5/data.csv" 2>/dev/null || echo 0)
    if [ "$line_count" -eq 20 ]; then
        pass "Manifest has correct line count: $line_count"
    else
        fail "Manifest line count incorrect: expected 20, got $line_count"
    fi

    # Validate CSV structure (ML_USE,GCS_PATH,LABEL)
    if head -1 "$DEST_DIR5/data.csv" | grep -qE "^(TRAINING|VALIDATION|TEST),gs://.*,Category[AB]$"; then
        pass "Manifest CSV format is valid"
    else
        fail "Manifest CSV format is invalid"
        echo "First line: $(head -1 "$DEST_DIR5/data.csv")"
    fi

    # Check manifest uploaded to GCS
    if "$GSUTIL_PATH" ls "$GCS_TEST_PATH2/data.csv" &>/dev/null; then
        pass "Manifest uploaded to GCS"
    else
        fail "Manifest not found in GCS"
    fi

    # Cleanup GCS test files
    echo "Cleaning up GCS manifest test files..."
    "$GSUTIL_PATH" -m rm -r "$GCS_TEST_PATH2" 2>/dev/null || true
    pass "GCS manifest test cleanup complete"
    echo ""

else
    echo -e "${YELLOW}Test 7: GCS Upload (SKIPPED - no --gcs-bucket provided)${NC}"
    echo -e "${YELLOW}Test 8: Vertex AI CSV Manifest (SKIPPED - no --gcs-bucket provided)${NC}"
    echo ""
fi

# =============================================================================
# Summary
# =============================================================================
echo -e "${GREEN}=== Test Summary ===${NC}"
echo "Passed: $TESTS_PASSED"
echo "Failed: $TESTS_FAILED"
echo ""

if [ $TESTS_FAILED -eq 0 ]; then
    echo -e "${GREEN}All tests passed!${NC}"
    exit 0
else
    echo -e "${RED}Some tests failed.${NC}"
    exit 1
fi
