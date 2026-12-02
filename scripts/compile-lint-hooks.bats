#!/usr/bin/env bats

setup() {
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
}

@test "Rust Clippy runs in CI and stays out of pre-commit" {
  local lefthook="$REPO_ROOT/generated/rust/lefthook.yml"
  local workflow="$REPO_ROOT/generated/rust/.github/workflows/test.yml"
  local nested_workflow="$REPO_ROOT/generated/node-rust-subpackage-db/.github/workflows/test.yml"

  ! grep -q '^    cargo-clippy:' "$lefthook"
  grep -q '^    cargo-fmt:' "$lefthook"
  grep -qF 'run: cargo clippy --all-targets -- -D warnings' "$workflow"
  grep -A 2 '^      - name: Run Rust Clippy (service)$' "$nested_workflow" | grep -q 'working-directory: service'
  grep -A 2 '^      - name: Run Rust Clippy (service)$' "$nested_workflow" | grep -q 'run: cargo clippy --all-targets -- -D warnings'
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
