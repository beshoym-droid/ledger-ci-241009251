#!/usr/bin/env bash

failures=0

check_structure() {
    local path
    for path in batches scripts tests/sample_batches; do
        if [[ -d "$path" ]]; then
            echo "[PASS] Required directory exists: $path"
        else
            echo "[FAIL] Missing directory: $path"
            ((failures += 1))
        fi
    done

    if [[ -f tests/expected_output.txt ]]; then
        echo "[PASS] tests/expected_output.txt exists"
    else
        echo "[FAIL] Missing tests/expected_output.txt"
        ((failures += 1))
    fi
}

check_scripts() {
    local script first_line
    local found=0

    shopt -s nullglob
    local scripts=(scripts/*.sh)

    if (( ${#scripts[@]} == 0 )); then
        echo "[FAIL] No shell scripts found in scripts/"
        ((failures += 1))
        return
    fi

    for script in "${scripts[@]}"; do
        found=1
        IFS= read -r first_line < "$script" || true

        if [[ "$first_line" == "#!/usr/bin/env bash" || "$first_line" == "#!/bin/bash" ]]; then
            echo "[PASS] Valid Bash shebang: $script"
        else
            echo "[FAIL] Invalid Bash shebang: $script"
            ((failures += 1))
        fi

        if [[ -x "$script" ]]; then
            echo "[PASS] Executable: $script"
        else
            echo "[FAIL] Not executable: $script"
            ((failures += 1))
        fi

        if bash -n "$script"; then
            echo "[PASS] Bash syntax: $script"
        else
            echo "[FAIL] Bash syntax error: $script"
            ((failures += 1))
        fi
    done
}

check_secrets() {
    if grep -rnE --exclude="check_ledger.sh" 'CARD_NUMBER=|CVV=|SECRET_KEY=' batches/ scripts/; then
        echo "[FAIL] Possible hard-coded secret detected"
        ((failures += 1))
    else
        local grep_status=$?
        if (( grep_status == 1 )); then
            echo "[PASS] No prohibited credential patterns found"
        else
            echo "[FAIL] Secret scan encountered an error (grep exit: $grep_status)"
            ((failures += 1))
        fi
    fi
}

check_batches() {
    local file line_number tx_id category status amount extra
    local valid_status
    shopt -s nullglob
    local csv_files=(batches/*.csv)

    if (( ${#csv_files[@]} == 0 )); then
        echo "[FAIL] No production CSV files found in batches/"
        ((failures += 1))
        return
    fi

    for file in "${csv_files[@]}"; do
        if [[ ! -s "$file" ]]; then
            echo "[FAIL] CSV is empty: $file"
            ((failures += 1))
            continue
        fi

        echo "[PASS] CSV is non-empty: $file"
        line_number=0
        while IFS=, read -r tx_id category status amount extra || [[ -n "${tx_id:-}${category:-}${status:-}${amount:-}${extra:-}" ]]; do
            ((line_number += 1))

            if [[ -z "$tx_id" || -z "$category" || -n "${extra:-}" ]]; then
                echo "[FAIL] $file:$line_number must contain exactly 4 columns; TX_ID and CATEGORY cannot be empty"
                ((failures += 1))
                continue
            fi

            if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
                echo "[FAIL] $file:$line_number invalid status: $status"
                ((failures += 1))
            fi

            if [[ ! "$amount" =~ ^[0-9]+$ ]] || (( 10#$amount <= 0 )); then
                echo "[FAIL] $file:$line_number amount must be a positive integer: $amount"
                ((failures += 1))
            fi
        done < "$file"
    done
}

check_functional_test() {
    if diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt; then
        echo "[PASS] Functional report matches expected_output.txt"
    else
        echo "[FAIL] Functional test: generated report differs from expected_output.txt"
        ((failures += 1))
    fi
}

check_structure
check_scripts
check_secrets
check_batches
check_functional_test

if (( failures == 0 )); then
    echo "RESULT: ALL CHECKS PASSED!"
    exit 0
else
    echo "RESULT: $failures CHECK(S) FAILED!" >&2
    exit 1
fi
