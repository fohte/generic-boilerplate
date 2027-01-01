#!/usr/bin/env bats

setup() {
  SCRIPT_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

  TEST_DIR=$(mktemp -d)
  cd "$TEST_DIR" || exit

  git init -q
  git config user.email "test@example.com"
  git config user.name "Test"

  mkdir -p template generated/base
}

teardown() {
  rm -rf "$TEST_DIR"
}

create_initial_commit() {
  git add .
  git commit -q -m "Initial commit"
}

@test "syncs TOML versions and preserves Jinja syntax" {
  cat > template/.mise.toml.jinja << 'EOF'
[tools]
lefthook = "2.0.12"
actionlint = "1.7.9"
{% if type != 'node' -%}
"npm:@commitlint/cli" = "20.2.0"
{% endif -%}
EOF

  cat > generated/base/.mise.toml << 'EOF'
[tools]
lefthook = "2.0.12"
actionlint = "1.7.9"
"npm:@commitlint/cli" = "20.2.0"
EOF

  create_initial_commit

  cat > generated/base/.mise.toml << 'EOF'
[tools]
lefthook = "2.1.0"
actionlint = "1.8.0"
"npm:@commitlint/cli" = "20.3.1"
EOF

  git add .
  git commit -q -m "chore(deps): update"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]

  diff -u template/.mise.toml.jinja - << 'EOF'
[tools]
lefthook = "2.1.0"
actionlint = "1.8.0"
{% if type != 'node' -%}
"npm:@commitlint/cli" = "20.3.1"
{% endif -%}
EOF
}

@test "syncs JSON versions and preserves Jinja syntax" {
  cat > template/package.json.jinja << 'EOF'
{
  "name": "{{ project_name }}",
  "devDependencies": {
    "eslint": "9.18.0",
    "prettier": "3.4.2",
    "vitest": "3.2.4"
  }
}
EOF

  cat > generated/base/package.json << 'EOF'
{
  "name": "base",
  "devDependencies": {
    "eslint": "9.18.0",
    "prettier": "3.4.2",
    "vitest": "3.2.4"
  }
}
EOF

  create_initial_commit

  # Renovate updates only vitest, others stay the same
  cat > generated/base/package.json << 'EOF'
{
  "name": "base",
  "devDependencies": {
    "eslint": "9.18.0",
    "prettier": "3.4.2",
    "vitest": "3.3.0"
  }
}
EOF

  git add .
  git commit -q -m "chore(deps): update"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]

  diff -u template/package.json.jinja - << 'EOF'
{
  "name": "{{ project_name }}",
  "devDependencies": {
    "eslint": "9.18.0",
    "prettier": "3.4.2",
    "vitest": "3.3.0"
  }
}
EOF
}

@test "reports no changes when generated/ is unchanged" {
  cat > template/.mise.toml.jinja << 'EOF'
[tools]
lefthook = "2.0.12"
EOF

  cat > generated/base/.mise.toml << 'EOF'
[tools]
lefthook = "2.0.12"
EOF

  create_initial_commit

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD
  [ "$status" -eq 0 ]
  [[ "$output" == *"No files changed"* ]]
}

@test "does not count already-synced versions" {
  cat > template/.mise.toml.jinja << 'EOF'
[tools]
lefthook = "2.0.12"
actionlint = "1.7.9"
EOF

  cat > generated/base/.mise.toml << 'EOF'
[tools]
lefthook = "2.0.12"
actionlint = "1.7.9"
EOF

  create_initial_commit

  # Renovate updates only actionlint, lefthook stays the same
  cat > generated/base/.mise.toml << 'EOF'
[tools]
lefthook = "2.0.12"
actionlint = "1.8.0"
EOF

  git add .
  git commit -q -m "chore(deps): update"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]

  # Should report only 1 version synced (actionlint), not 2 (lefthook already matches)
  [[ "$output" == *"Synced 1 version"* ]]
}

@test "skips files with no version keys (out of scope for version sync)" {
  cat > template/tsconfig.json.jinja << 'EOF'
{
  "compilerOptions": {
    "module": "preserve",
    "paths": {
      "@/*": ["./src/*"]
    }
  }
}
EOF

  cat > generated/base/tsconfig.json << 'EOF'
{
  "compilerOptions": {
    "module": "preserve",
    "baseUrl": ".",
    "paths": {
      "@/*": ["src/*"]
    }
  }
}
EOF

  create_initial_commit

  # Structural change (not a version bump): remove baseUrl, add ./ prefix
  cat > generated/base/tsconfig.json << 'EOF'
{
  "compilerOptions": {
    "module": "preserve",
    "paths": {
      "@/*": ["./src/*"]
    }
  }
}
EOF

  git add .
  git commit -q -m "chore: migrate tsconfig"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]

  # Should skip without failing — version sync is out of scope for structural changes
  [[ "$output" == *"No version keys"* ]]
  [[ "$output" != *"requiring manual update"* ]]
}

@test "succeeds when all versions already in sync" {
  cat > template/.mise.toml.jinja << 'EOF'
[tools]
lefthook = "2.0.12"
EOF

  cat > generated/base/.mise.toml << 'EOF'
[tools]
lefthook = "2.0.11"
EOF

  create_initial_commit

  # Renovate updates to same version as template already has
  cat > generated/base/.mise.toml << 'EOF'
[tools]
lefthook = "2.0.12"
EOF

  git add .
  git commit -q -m "chore(deps): update"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]

  # Should succeed with "Already in sync" message, not fail
  [[ "$output" == *"Already in sync"* ]]
}

@test "syncs YAML unquoted versions with v prefix and preserves Jinja syntax" {
  cat > template/lefthook.yml.jinja << 'EOF'
remotes:
  - git_url: https://github.com/fohte/lefthook-config
    ref: v0.1.12 # renovate: datasource=github-tags depName=fohte/lefthook-config
    configs:
      - lefthook.yml
{% if type == 'node' -%}
      - node.yml
{% endif -%}
EOF

  cat > generated/base/lefthook.yml << 'EOF'
remotes:
  - git_url: https://github.com/fohte/lefthook-config
    ref: v0.1.12 # renovate: datasource=github-tags depName=fohte/lefthook-config
    configs:
      - lefthook.yml
      - node.yml
EOF

  create_initial_commit

  cat > generated/base/lefthook.yml << 'EOF'
remotes:
  - git_url: https://github.com/fohte/lefthook-config
    ref: v0.1.13 # renovate: datasource=github-tags depName=fohte/lefthook-config
    configs:
      - lefthook.yml
      - node.yml
EOF

  git add .
  git commit -q -m "chore(deps): update"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]

  diff -u template/lefthook.yml.jinja - << 'EOF'
remotes:
  - git_url: https://github.com/fohte/lefthook-config
    ref: v0.1.13 # renovate: datasource=github-tags depName=fohte/lefthook-config
    configs:
      - lefthook.yml
{% if type == 'node' -%}
      - node.yml
{% endif -%}
EOF
}

@test "syncs YAML unquoted versions without v prefix" {
  cat > template/config.yml.jinja << 'EOF'
version: 1.2.3
name: {{ project_name }}
EOF

  cat > generated/base/config.yml << 'EOF'
version: 1.2.3
name: test
EOF

  create_initial_commit

  cat > generated/base/config.yml << 'EOF'
version: 1.3.0
name: test
EOF

  git add .
  git commit -q -m "chore(deps): update"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]

  diff -u template/config.yml.jinja - << 'EOF'
version: 1.3.0
name: {{ project_name }}
EOF
}

@test "syncs Cargo.toml pin version with = specifier" {
  cat > template/Cargo.toml.jinja << 'EOF'
[package]
name = "{{ project_name }}"
version = "0.1.0"

[dependencies]
tokio = "2.0.17"
serde = "1.0.0"
EOF

  cat > generated/base/Cargo.toml << 'EOF'
[package]
name = "test"
version = "0.1.0"

[dependencies]
tokio = "2.0.17"
serde = "1.0.0"
EOF

  create_initial_commit

  # Renovate pins tokio version
  cat > generated/base/Cargo.toml << 'EOF'
[package]
name = "test"
version = "0.1.0"

[dependencies]
tokio = "=2.0.17"
serde = "1.0.0"
EOF

  git add .
  git commit -q -m "chore(deps): pin tokio"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Synced 1 version"* ]]

  diff -u template/Cargo.toml.jinja - << 'EOF'
[package]
name = "{{ project_name }}"
version = "0.1.0"

[dependencies]
tokio = "=2.0.17"
serde = "1.0.0"
EOF
}

@test "syncs Cargo inline table versions and git tags" {
  cat > template/Cargo.toml.jinja << 'EOF'
[dependencies]
example-service-kit = { git = "https://github.com/example/service-kit", tag = "rust-v1.2.3" }
example-tracing-subscriber = { version = "=1.2.3", features = ["fmt"] }
EOF

  cat > generated/base/Cargo.toml << 'EOF'
[dependencies]
example-service-kit = { git = "https://github.com/example/service-kit", tag = "rust-v1.2.3" }
example-tracing-subscriber = { version = "=1.2.3", features = ["fmt"] }
EOF

  create_initial_commit

  cat > generated/base/Cargo.toml << 'EOF'
[dependencies]
example-service-kit = { git = "https://github.com/example/service-kit", tag = "rust-v1.2.4" }
example-tracing-subscriber = { version = "=1.2.4", features = ["fmt"] }
EOF

  git add .
  git commit -q -m "chore(deps): update Rust inline table dependencies"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Synced 2 version(s)"* ]]

  diff -u template/Cargo.toml.jinja - << 'EOF'
[dependencies]
example-service-kit = { git = "https://github.com/example/service-kit", tag = "rust-v1.2.4" }
example-tracing-subscriber = { version = "=1.2.4", features = ["fmt"] }
EOF
}

@test "syncs package.json with caret version specifier" {
  cat > template/package.json.jinja << 'EOF'
{
  "name": "{{ project_name }}",
  "dependencies": {
    "lodash": "4.17.21"
  }
}
EOF

  cat > generated/base/package.json << 'EOF'
{
  "name": "test",
  "dependencies": {
    "lodash": "4.17.21"
  }
}
EOF

  create_initial_commit

  # Renovate adds caret specifier
  cat > generated/base/package.json << 'EOF'
{
  "name": "test",
  "dependencies": {
    "lodash": "^4.17.21"
  }
}
EOF

  git add .
  git commit -q -m "chore(deps): update lodash"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Synced 1 version"* ]]

  diff -u template/package.json.jinja - << 'EOF'
{
  "name": "{{ project_name }}",
  "dependencies": {
    "lodash": "^4.17.21"
  }
}
EOF
}

@test "syncs package.json with tilde version specifier" {
  cat > template/package.json.jinja << 'EOF'
{
  "name": "{{ project_name }}",
  "dependencies": {
    "express": "4.18.0"
  }
}
EOF

  cat > generated/base/package.json << 'EOF'
{
  "name": "test",
  "dependencies": {
    "express": "4.18.0"
  }
}
EOF

  create_initial_commit

  # Renovate adds tilde specifier
  cat > generated/base/package.json << 'EOF'
{
  "name": "test",
  "dependencies": {
    "express": "~4.18.2"
  }
}
EOF

  git add .
  git commit -q -m "chore(deps): update express"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Synced 1 version"* ]]

  diff -u template/package.json.jinja - << 'EOF'
{
  "name": "{{ project_name }}",
  "dependencies": {
    "express": "~4.18.2"
  }
}
EOF
}

@test "syncs Cargo.toml with comparison specifiers" {
  cat > template/Cargo.toml.jinja << 'EOF'
[dependencies]
foo = "1.0.0"
bar = "2.0.0"
EOF

  cat > generated/base/Cargo.toml << 'EOF'
[dependencies]
foo = "1.0.0"
bar = "2.0.0"
EOF

  create_initial_commit

  # Renovate updates with comparison specifiers
  cat > generated/base/Cargo.toml << 'EOF'
[dependencies]
foo = ">=1.2.0"
bar = "^2.1.0"
EOF

  git add .
  git commit -q -m "chore(deps): update deps"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Synced 2 version"* ]]

  diff -u template/Cargo.toml.jinja - << 'EOF'
[dependencies]
foo = ">=1.2.0"
bar = "^2.1.0"
EOF
}

@test "detects already synced version with specifier" {
  cat > template/Cargo.toml.jinja << 'EOF'
[dependencies]
tokio = "=2.0.17"
EOF

  cat > generated/base/Cargo.toml << 'EOF'
[dependencies]
tokio = "2.0.16"
EOF

  create_initial_commit

  # Renovate updates to same pinned version as template already has
  cat > generated/base/Cargo.toml << 'EOF'
[dependencies]
tokio = "=2.0.17"
EOF

  git add .
  git commit -q -m "chore(deps): pin tokio"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Already in sync"* ]]
}

@test "does not match version prefix in YAML unquoted versions" {
  # Regression test: ensure 1.2.3 does not match 1.2.30
  cat > template/config.yml.jinja << 'EOF'
version: 1.2.30
name: {{ project_name }}
EOF

  cat > generated/base/config.yml << 'EOF'
version: 1.2.30
name: test
EOF

  create_initial_commit

  # Renovate updates to 1.2.3 (different from template's 1.2.30)
  cat > generated/base/config.yml << 'EOF'
version: 1.2.3
name: test
EOF

  git add .
  git commit -q -m "chore(deps): update version"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  # Should sync, not report "Already in sync" (1.2.3 != 1.2.30)
  [[ "$output" == *"Synced 1 version"* ]]

  diff -u template/config.yml.jinja - << 'EOF'
version: 1.2.3
name: {{ project_name }}
EOF
}

@test "detects already synced caret version in YAML unquoted versions" {
  # Regression test: ensure ^1.2.3 is correctly escaped and matched
  cat > template/config.yml.jinja << 'EOF'
version: ^1.2.3
name: {{ project_name }}
EOF

  cat > generated/base/config.yml << 'EOF'
version: 1.2.2
name: test
EOF

  create_initial_commit

  # Renovate updates to ^1.2.3 (same as template)
  cat > generated/base/config.yml << 'EOF'
version: ^1.2.3
name: test
EOF

  git add .
  git commit -q -m "chore(deps): update version"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  # Should report "Already in sync" since ^1.2.3 matches template
  [[ "$output" == *"Already in sync"* ]]
}

@test "syncs GitHub Actions uses directive versions" {
  mkdir -p template/.github/workflows generated/base/.github/workflows

  cat > template/.github/workflows/ci.yml.jinja << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: suzuki-shunsuke/commit-action@v0.0.14
{% if enable_node -%}
      - uses: actions/setup-node@v4
{% endif -%}
EOF

  cat > generated/base/.github/workflows/ci.yml << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: suzuki-shunsuke/commit-action@v0.0.14
      - uses: actions/setup-node@v4
EOF

  create_initial_commit

  # Renovate updates commit-action
  cat > generated/base/.github/workflows/ci.yml << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: suzuki-shunsuke/commit-action@v0.1.0
      - uses: actions/setup-node@v4
EOF

  git add .
  git commit -q -m "chore(deps): update commit-action"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Synced 1 version"* ]]

  diff -u template/.github/workflows/ci.yml.jinja - << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: suzuki-shunsuke/commit-action@v0.1.0
{% if enable_node -%}
      - uses: actions/setup-node@v4
{% endif -%}
EOF
}

@test "syncs GitHub Actions uses with version suffix" {
  mkdir -p template/.github/workflows generated/base/.github/workflows

  cat > template/.github/workflows/ci.yml << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: some-org/action@v1.2.3-beta.1
EOF

  cat > generated/base/.github/workflows/ci.yml << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: some-org/action@v1.2.3-beta.1
EOF

  create_initial_commit

  cat > generated/base/.github/workflows/ci.yml << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: some-org/action@v1.2.4-beta.2
EOF

  git add .
  git commit -q -m "chore(deps): update action"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Synced 1 version"* ]]

  diff -u template/.github/workflows/ci.yml - << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: some-org/action@v1.2.4-beta.2
EOF
}

@test "detects already synced GitHub Actions uses version" {
  mkdir -p template/.github/workflows generated/base/.github/workflows

  cat > template/.github/workflows/ci.yml << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4.1.0
EOF

  cat > generated/base/.github/workflows/ci.yml << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4.0.0
EOF

  create_initial_commit

  # Renovate updates to same version as template
  cat > generated/base/.github/workflows/ci.yml << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4.1.0
EOF

  git add .
  git commit -q -m "chore(deps): update checkout"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Already in sync"* ]]
}

@test "syncs GitHub Actions uses with comment" {
  mkdir -p template/.github/workflows generated/base/.github/workflows

  cat > template/.github/workflows/ci.yml << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4.0.0 # some comment
EOF

  cat > generated/base/.github/workflows/ci.yml << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4.0.0 # some comment
EOF

  create_initial_commit

  cat > generated/base/.github/workflows/ci.yml << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4.1.0 # some comment
EOF

  git add .
  git commit -q -m "chore(deps): update checkout"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Synced 1 version"* ]]

  diff -u template/.github/workflows/ci.yml - << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4.1.0 # some comment
EOF
}

@test "syncs GitHub Actions uses with major version only" {
  # Regression test: @v3 style versions (major only) should be matched
  mkdir -p template/.github/workflows generated/base/.github/workflows

  cat > template/.github/workflows/ci.yml.jinja << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v5
      - uses: jdx/mise-action@v2
{% if enable_node -%}
      - uses: actions/setup-node@v4
{% endif -%}
EOF

  cat > generated/base/.github/workflows/ci.yml << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v5
      - uses: jdx/mise-action@v2
      - uses: actions/setup-node@v4
EOF

  create_initial_commit

  # Renovate updates mise-action from v2 to v3
  cat > generated/base/.github/workflows/ci.yml << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v5
      - uses: jdx/mise-action@v3
      - uses: actions/setup-node@v4
EOF

  git add .
  git commit -q -m "chore(deps): update mise-action to v3"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Synced 1 version"* ]]

  diff -u template/.github/workflows/ci.yml.jinja - << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v5
      - uses: jdx/mise-action@v3
{% if enable_node -%}
      - uses: actions/setup-node@v4
{% endif -%}
EOF
}

@test "syncs packageManager field with package-name@version format" {
  cat > template/package.json.jinja << 'EOF'
{
  "name": "{{ project_name }}",
  "packageManager": "pnpm@10.30.3",
  "devDependencies": {
    "vitest": "3.2.4"
  }
}
EOF

  cat > generated/base/package.json << 'EOF'
{
  "name": "base",
  "packageManager": "pnpm@10.30.3",
  "devDependencies": {
    "vitest": "3.2.4"
  }
}
EOF

  create_initial_commit

  # Renovate updates pnpm version in packageManager field
  cat > generated/base/package.json << 'EOF'
{
  "name": "base",
  "packageManager": "pnpm@10.32.1",
  "devDependencies": {
    "vitest": "3.2.4"
  }
}
EOF

  git add .
  git commit -q -m "chore(deps): update pnpm"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Synced 1 version"* ]]

  diff -u template/package.json.jinja - << 'EOF'
{
  "name": "{{ project_name }}",
  "packageManager": "pnpm@10.32.1",
  "devDependencies": {
    "vitest": "3.2.4"
  }
}
EOF
}

@test "does not rewrite scripts entry that shares a name with a devDependency" {
  # Regression: package.json may use the same key in scripts and dependencies
  # (e.g. storybook). The script value is a shell command, not a version, and
  # must be preserved when the version of the dependency changes.
  cat > template/package.json.jinja << 'EOF'
{
  "name": "{{ project_name }}",
  "scripts": {
    "storybook": "storybook dev -p 6006",
    "storybook:build": "storybook build"
  },
  "devDependencies": {
    "storybook": "10.3.3"
  }
}
EOF

  cat > generated/base/package.json << 'EOF'
{
  "name": "base",
  "scripts": {
    "storybook": "storybook dev -p 6006",
    "storybook:build": "storybook build"
  },
  "devDependencies": {
    "storybook": "10.3.3"
  }
}
EOF

  create_initial_commit

  cat > generated/base/package.json << 'EOF'
{
  "name": "base",
  "scripts": {
    "storybook": "storybook dev -p 6006",
    "storybook:build": "storybook build"
  },
  "devDependencies": {
    "storybook": "10.3.5"
  }
}
EOF

  git add .
  git commit -q -m "chore(deps): update storybook"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Synced 1 version"* ]]

  diff -u template/package.json.jinja - << 'EOF'
{
  "name": "{{ project_name }}",
  "scripts": {
    "storybook": "storybook dev -p 6006",
    "storybook:build": "storybook build"
  },
  "devDependencies": {
    "storybook": "10.3.5"
  }
}
EOF
}

# ========================================
# Monorepo subpackage tests
# ========================================

setup_monorepo() {
  # Create yield directory structure
  local yield_dir="template/{% yield pkg from subpackages %}{{ pkg.name }}{% endyield %}"
  mkdir -p "$yield_dir"
  mkdir -p generated/monorepo/frontend generated/monorepo/backend
  mkdir -p tests/fixtures

  # Create fixture YAML with subpackages
  cat > tests/fixtures/monorepo.yml << 'FIXTURE'
type: base
project_name: monorepo
subpackages:
  - name: frontend
    type: node
  - name: backend
    type: rust
FIXTURE
}

@test "syncs monorepo subpackage JSON versions to yield template" {
  setup_monorepo

  local yield_dir="template/{% yield pkg from subpackages %}{{ pkg.name }}{% endyield %}"

  cat > "${yield_dir}/{% if pkg.type == 'node' %}package.json{% endif %}.jinja" << 'EOF'
{
  "name": "{{ pkg.name }}",
  "devDependencies": {
    "vitest": "3.2.4"
  }
}
EOF

  cat > generated/monorepo/frontend/package.json << 'EOF'
{
  "name": "frontend",
  "devDependencies": {
    "vitest": "3.2.4"
  }
}
EOF

  create_initial_commit

  # Renovate updates vitest in frontend subpackage
  cat > generated/monorepo/frontend/package.json << 'EOF'
{
  "name": "frontend",
  "devDependencies": {
    "vitest": "3.3.0"
  }
}
EOF

  git add .
  git commit -q -m "chore(deps): update vitest in monorepo frontend"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Synced 1 version"* ]]

  diff -u "${yield_dir}/{% if pkg.type == 'node' %}package.json{% endif %}.jinja" - << 'EOF'
{
  "name": "{{ pkg.name }}",
  "devDependencies": {
    "vitest": "3.3.0"
  }
}
EOF
}

@test "syncs monorepo subpackage Cargo inline table git tags to yield template" {
  setup_monorepo

  local yield_dir="template/{% yield pkg from subpackages %}{{ pkg.name }}{% endyield %}"

  cat > "${yield_dir}/{% if pkg.type == 'rust' %}Cargo.toml{% endif %}.jinja" << 'EOF'
[package]
name = "{{ pkg.name }}"
version = "0.1.0"

[dependencies]
example-service-kit = { git = "https://github.com/example/service-kit", tag = "rust-v1.2.3" }
EOF

  cat > generated/monorepo/backend/Cargo.toml << 'EOF'
[package]
name = "backend"
version = "0.1.0"

[dependencies]
example-service-kit = { git = "https://github.com/example/service-kit", tag = "rust-v1.2.3" }
EOF

  create_initial_commit

  # Renovate updates the backend git tag.
  cat > generated/monorepo/backend/Cargo.toml << 'EOF'
[package]
name = "backend"
version = "0.1.0"

[dependencies]
example-service-kit = { git = "https://github.com/example/service-kit", tag = "rust-v1.2.4" }
EOF

  git add .
  git commit -q -m "chore(deps): update Rust tag in monorepo backend"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Synced 1 version"* ]]

  diff -u "${yield_dir}/{% if pkg.type == 'rust' %}Cargo.toml{% endif %}.jinja" - << 'EOF'
[package]
name = "{{ pkg.name }}"
version = "0.1.0"

[dependencies]
example-service-kit = { git = "https://github.com/example/service-kit", tag = "rust-v1.2.4" }
EOF
}

@test "syncs GitHub Actions uses pinned to SHA with version comment" {
  # Renovate's helpers:pinGitHubActionDigests rewrites @v3 into
  # @<sha> # v3 — make sure that pin format propagates into template/.
  mkdir -p template/.github/workflows generated/base/.github/workflows

  cat > template/.github/workflows/ci.yml.jinja << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v6
      - uses: jdx/mise-action@v4
EOF

  cat > generated/base/.github/workflows/ci.yml << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v6
      - uses: jdx/mise-action@v4
EOF

  create_initial_commit

  # Renovate pins both actions to a SHA with the original tag in a trailing comment
  cat > generated/base/.github/workflows/ci.yml << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@de0fac2e4500dabe0009e67214ff5f5447ce83dd # v6
      - uses: jdx/mise-action@1648a7812b9aeae629881980618f079932869151 # v4
EOF

  git add .
  git commit -q -m "deps(ci): pin dependencies"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Synced 2 version"* ]]

  diff -u template/.github/workflows/ci.yml.jinja - << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@de0fac2e4500dabe0009e67214ff5f5447ce83dd # v6
      - uses: jdx/mise-action@1648a7812b9aeae629881980618f079932869151 # v4
EOF
}

@test "syncs Dockerfile FROM version and preserves stage aliases" {
  cat > template/Dockerfile.jinja << 'EOF'
FROM node:24.18.0-slim AS base
WORKDIR /app

FROM base AS deps
COPY package.json ./
EOF

  cat > generated/base/Dockerfile << 'EOF'
FROM node:24.18.0-slim AS base
WORKDIR /app

FROM base AS deps
COPY package.json ./
EOF

  create_initial_commit

  # Renovate bumps the base image version
  cat > generated/base/Dockerfile << 'EOF'
FROM node:24.19.0-slim AS base
WORKDIR /app

FROM base AS deps
COPY package.json ./
EOF

  git add .
  git commit -q -m "chore(deps): update node docker tag"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Synced 1 version"* ]]

  diff -u template/Dockerfile.jinja - << 'EOF'
FROM node:24.19.0-slim AS base
WORKDIR /app

FROM base AS deps
COPY package.json ./
EOF
}

@test "detects already synced Dockerfile FROM version" {
  cat > template/Dockerfile.jinja << 'EOF'
FROM node:24.19.0-slim AS base
EOF

  cat > generated/base/Dockerfile << 'EOF'
FROM node:24.18.0-slim AS base
EOF

  create_initial_commit

  # Renovate updates to the same version the template already has
  cat > generated/base/Dockerfile << 'EOF'
FROM node:24.19.0-slim AS base
EOF

  git add .
  git commit -q -m "chore(deps): update node docker tag"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Already in sync"* ]]
}

@test "syncs Compose image tags and digests with registry ports, list items, and comments" {
  cat > template/compose.yaml.jinja << 'EOF'
x-image-list:
  - image: fixture/redis:7.3@sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
services:
  db:
    image: registry.example:5000/fixture/postgres:15.8@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa # database image
EOF

  cat > generated/base/compose.yaml << 'EOF'
x-image-list:
  - image: fixture/redis:7.3@sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
services:
  db:
    image: registry.example:5000/fixture/postgres:15.8@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa # database image
EOF

  create_initial_commit

  cat > generated/base/compose.yaml << 'EOF'
x-image-list:
  - image: fixture/redis:7.4@sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd
services:
  db:
    image: registry.example:5000/fixture/postgres:16.2@sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc # database image
EOF

  git add .
  git commit -q -m "chore(deps): update postgres image"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Synced 2 version"* ]]

  diff -u template/compose.yaml.jinja - << 'EOF'
x-image-list:
  - image: fixture/redis:7.4@sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd
services:
  db:
    image: registry.example:5000/fixture/postgres:16.2@sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc # database image
EOF
}

@test "syncs transitively included partials and keeps trailing Jinja syntax" {
  mkdir -p template/_partials

  cat > template/ci.yml.jinja << 'EOF'
{% include 'template/_partials/jobs.yml.jinja' %}
EOF
  cat > template/_partials/jobs.yml.jinja << 'EOF'
{%- include "template/_partials/steps.yml.jinja" -%}
EOF
  cat > template/_partials/steps.yml.jinja << 'EOF'
version: 1.0.0{{ '\n  args: lint' if lint else '' }}
version: 1.0.0{% if lint %} # lint{% endif %}
EOF
  echo 'version: 1.0.0' > generated/base/ci.yml

  create_initial_commit

  echo 'version: 1.1.0' > generated/base/ci.yml
  git add .
  git commit -q -m "chore(deps): update"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]

  diff -u template/_partials/steps.yml.jinja - << 'EOF'
version: 1.1.0{{ '\n  args: lint' if lint else '' }}
version: 1.1.0{% if lint %} # lint{% endif %}
EOF
}

@test "keeps an expression that follows the version in both generated and template" {
  cat > template/ci.yml.jinja << 'EOF'
tag: 1.2.3-${{ github.sha }}
EOF
  echo 'tag: 1.2.3-${{ github.sha }}' > generated/base/ci.yml

  create_initial_commit

  echo 'tag: 1.3.0-${{ github.sha }}' > generated/base/ci.yml
  git add .
  git commit -q -m "chore(deps): update"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]

  diff -u template/ci.yml.jinja - << 'EOF'
tag: 1.3.0-${{ github.sha }}
EOF
}

@test "is idempotent when template is already pinned to the same SHA" {
  mkdir -p template/.github/workflows generated/base/.github/workflows

  cat > template/.github/workflows/ci.yml.jinja << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@de0fac2e4500dabe0009e67214ff5f5447ce83dd # v6
EOF

  cat > generated/base/.github/workflows/ci.yml << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v6
EOF

  create_initial_commit

  # Renovate pins to the same SHA the template already uses
  cat > generated/base/.github/workflows/ci.yml << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@de0fac2e4500dabe0009e67214ff5f5447ce83dd # v6
EOF

  git add .
  git commit -q -m "deps(ci): pin dependencies"

  run "$REPO_ROOT/scripts/apply-renovate-patch" HEAD~1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Already in sync"* ]]

  diff -u template/.github/workflows/ci.yml.jinja - << 'EOF'
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@de0fac2e4500dabe0009e67214ff5f5447ce83dd # v6
EOF
}
