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
  local expected_condition="if: always() && (steps.knip.outcome == 'failure' || steps.knip-production.outcome == 'failure')"

  run node_unit_test_run "$workflow"
  [ "$status" -eq 0 ]
  block="$output"

  install_line=$(printf '%s\n' "$block" | awk 'index($0, "pnpm install --frozen-lockfile") { print NR; exit }')
  knip_line=$(printf '%s\n' "$block" | awk 'index($0, "name: Run knip") { print NR; exit }')
  production_line=$(printf '%s\n' "$block" | awk 'index($0, "name: Run knip in production mode") { print NR; exit }')
  test_line=$(printf '%s\n' "$block" | awk 'index($0, "name: Run tests") { print NR; exit }')
  result_line=$(printf '%s\n' "$block" | awk 'index($0, "name: Check knip results") { print NR; exit }')

  [ "$install_line" -lt "$knip_line" ]
  [ "$knip_line" -lt "$production_line" ]
  [ "$production_line" -lt "$test_line" ]
  [ "$test_line" -lt "$result_line" ]
  [ "$(printf '%s\n' "$block" | awk '$0 == "        continue-on-error: true" { count++ } END { print count + 0 }')" -eq 2 ]
  printf '%s\n' "$block" | awk -v condition="$expected_condition" 'index($0, condition) { found = 1 } END { exit !found }'
}

@test "Node workflows have no standalone knip job and preserve the unit-test gate" {
  local workflow="$REPO_ROOT/generated/node/.github/workflows/test.yml"

  run awk '$0 == "  knip:" { found = 1 } END { exit !found }' "$workflow"
  [ "$status" -eq 1 ]
  run awk '$0 == "    needs: [unit-test-run]" { found = 1 } END { exit !found }' "$workflow"
  [ "$status" -eq 0 ]
}

@test "workspace and Node subpackage workflows keep the standalone knip job" {
  local workflow

  for workflow in \
    "$REPO_ROOT/generated/monorepo-node-workspace/.github/workflows/test.yml" \
    "$REPO_ROOT/generated/monorepo/.github/workflows/test.yml"; do
    run awk '$0 == "  knip:" { found = 1 } END { exit !found }' "$workflow"
    [ "$status" -eq 0 ]
  done
}
