#!/usr/bin/env bats

setup() {
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
}

@test "Rust Clippy runs in CI and stays out of pre-commit" {
  local lefthook="$REPO_ROOT/generated/rust/lefthook.yml"
  local workflow="$REPO_ROOT/generated/rust/.github/workflows/test.yml"
  local nested_workflow="$REPO_ROOT/generated/node-rust-subpackage-db/.github/workflows/test.yml"
  local unstage_line commit_line fail_line clippy_line

  ! grep -q '^    cargo-clippy:' "$lefthook"
  grep -q '^    cargo-fmt:' "$lefthook"
  grep -qF 'run: cargo clippy --all-targets -- -D warnings' "$workflow"
  grep -A 1 '^      - name: Run Rust Clippy$' "$workflow" | grep -qF 'steps.cargo_fetch_root.outcome'
  grep -A 3 '^      - name: Run Rust Clippy$' "$nested_workflow" | grep -q 'working-directory: service'
  grep -A 3 '^      - name: Run Rust Clippy$' "$nested_workflow" | grep -qF 'steps.cargo_fetch_first_rust_pkg.outcome'
  grep -A 3 '^      - name: Run Rust Clippy$' "$nested_workflow" | grep -q 'run: cargo clippy --all-targets -- -D warnings'

  unstage_line="$(grep -nF 'name: Unstage changes for commit-action' "$workflow" | cut -d: -f1)"
  commit_line="$(grep -nF 'name: Commit formatted files' "$workflow" | cut -d: -f1)"
  fail_line="$(grep -nF 'name: Fail if lefthook failed' "$workflow" | cut -d: -f1)"
  clippy_line="$(grep -nF 'name: Run Rust Clippy' "$workflow" | cut -d: -f1)"
  [ "$unstage_line" -lt "$commit_line" ]
  [ "$commit_line" -lt "$fail_line" ]
  [ "$fail_line" -lt "$clippy_line" ]
}

@test "Go vet runs in CI and stays out of pre-commit" {
  local lefthook="$REPO_ROOT/generated/monorepo-go-release/lefthook.yml"
  local workflow="$REPO_ROOT/generated/monorepo-go-release/.github/workflows/test.yml"

  ! grep -q '^    go-vet:' "$lefthook"
  grep -q '^    go-fmt:' "$lefthook"
  ! grep -q -- '--command go-vet' "$workflow"
  grep -qF 'run: go vet ./...' "$workflow"
}

@test "multi-package Go vet runs without a pre-commit hook" {
  local lefthook="$REPO_ROOT/generated/monorepo-multiple-go/lefthook.yml"
  local workflow="$REPO_ROOT/generated/monorepo-multiple-go/.github/workflows/test.yml"

  ! grep -q '^    go-vet-' "$lefthook"
  grep -q '^    go-fmt-' "$lefthook"
  ! grep -q -- '--command go-vet-' "$workflow"
  [ "$(grep -A 2 '^      - name: Run Go vet$' "$workflow" | grep -c 'working-directory: core')" -eq 1 ]
  [ "$(grep -A 2 '^      - name: Run Go vet$' "$workflow" | grep -c 'working-directory: tools')" -eq 1 ]
}
