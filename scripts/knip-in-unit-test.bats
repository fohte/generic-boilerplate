#!/usr/bin/env bats

setup() {
  SCRIPT_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
}

node_unit_test_run() {
  awk '
    /^  unit-test-run:$/ { in_job = 1 }
    in_job && /^  [A-Za-z0-9_-]+:$/ && $0 != "  unit-test-run:" { exit }
    in_job { print }
  ' "$1"
}

@test "Node workflows run knip before tests and report knip failures afterward" {
  local workflow="$REPO_ROOT/generated/node/.github/workflows/test.yml"
  local block install_line knip_line production_line test_line result_line

  run node_unit_test_run "$workflow"
  [ "$status" -eq 0 ]
  block="$output"

  install_line=$(printf '%s\n' "$block" | rg -n -F 'pnpm install --frozen-lockfile' | cut -d: -f1)
  knip_line=$(printf '%s\n' "$block" | rg -n -F 'name: Run knip' | head -1 | cut -d: -f1)
  production_line=$(printf '%s\n' "$block" | rg -n -F 'name: Run knip in production mode' | cut -d: -f1)
  test_line=$(printf '%s\n' "$block" | rg -n -F 'name: Run tests' | cut -d: -f1)
  result_line=$(printf '%s\n' "$block" | rg -n -F 'name: Check knip results' | cut -d: -f1)

  [ "$install_line" -lt "$knip_line" ]
  [ "$knip_line" -lt "$production_line" ]
  [ "$production_line" -lt "$test_line" ]
  [ "$test_line" -lt "$result_line" ]
  [ "$(printf '%s\n' "$block" | rg -c -F 'continue-on-error: true')" -eq 2 ]
  printf '%s\n' "$block" | rg -q -F "if: always() && (steps.knip.outcome == 'failure' || steps.knip-production.outcome == 'failure')"
}

@test "Node workflows have no standalone knip job and preserve the unit-test gate" {
  local workflow="$REPO_ROOT/generated/node/.github/workflows/test.yml"

  ! rg -q '^  knip:$' "$workflow"
  rg -q -F 'needs: [unit-test-run]' "$workflow"
}
