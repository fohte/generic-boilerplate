#!/usr/bin/env bats

setup() {
  SCRIPT_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
}

@test "standalone Rust web apps include Sentry setup and stdout logging" {
  local project="$REPO_ROOT/generated/rust-web-app"

  run grep -Fq 'fohte-service-kit = {' "$project/Cargo.toml"
  [ "$status" -eq 0 ]

  run grep -Fq 'tracing-subscriber = {' "$project/Cargo.toml"
  [ "$status" -eq 0 ]

  run grep -Fq '.with_writer(std::io::stdout)' "$project/src/main.rs"
  [ "$status" -eq 0 ]
}

@test "standalone Rust web apps omit Node.js container scaffolding" {
  local project="$REPO_ROOT/generated/rust-web-app"

  [ ! -e "$project/Dockerfile" ]
  [ ! -e "$project/.dockerignore" ]
  [ ! -e "$project/.github/workflows/docker-publish.yml" ]
  [ ! -e "$project/.github/actionlint.yaml" ]
  [ ! -e "$project/pnpm-workspace.yaml" ]
}

@test "Rust web apps install the subscriber with log bridging" {
  local root_source="$REPO_ROOT/generated/rust-web-app/src/main.rs"
  local subpackage_source="$REPO_ROOT/generated/monorepo-node-rust-web-app/rust-service/src/main.rs"

  run grep -Fq 'subscriber.try_init()?;' "$root_source"
  [ "$status" -eq 0 ]

  run grep -Fq 'subscriber.try_init()?;' "$subpackage_source"
  [ "$status" -eq 0 ]
}

@test "mixed Node.js and Rust web apps publish only the Node.js package" {
  local project="$REPO_ROOT/generated/monorepo-node-rust-web-app"
  local workflow="$project/.github/workflows/docker-publish.yml"

  [ -e "$project/node-service/Dockerfile" ]
  [ ! -e "$project/rust-service/Dockerfile" ]

  run grep -Fq 'component: node-service' "$workflow"
  [ "$status" -eq 0 ]

  run grep -Fq 'component: rust-service' "$workflow"
  [ "$status" -eq 1 ]
}
