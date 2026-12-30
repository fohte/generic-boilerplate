#!/usr/bin/env bats

rewrite_legacy_names() {
  local source=$1
  local destination=$2

  awk '
    {
      gsub(/has_node_web_app_pkg/, "has_web_app_pkg")
      gsub(/has_node_web_app/, "has_web_app")
      print
    }
  ' "$source" > "$destination"
}

write_template_ref() {
  local copier_config=$1
  local workflow=$2
  local actionlint=$3
  local message=$4

  cp "$copier_config" "$TEMPLATE_REPO/copier.yml"
  cp "$workflow" "$TEMPLATE_REPO/template/.github/workflows/docker-publish.yml.jinja"
  cp "$actionlint" "$TEMPLATE_REPO/template/.github/actionlint.yaml.jinja"
  git -C "$TEMPLATE_REPO" add copier.yml \
    template/.github/workflows/docker-publish.yml.jinja \
    template/.github/actionlint.yaml.jinja
  git -C "$TEMPLATE_REPO" commit --quiet -m "$message"
  git -C "$TEMPLATE_REPO" rev-parse HEAD
}

setup_file() {
  SCRIPT_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
  TEST_ROOT=$(mktemp -d)
  TEST_ROOT="$(cd "$TEST_ROOT" && pwd -P)"
  TEMPLATE_REPO="$TEST_ROOT/template"

  git clone --quiet --shared "$REPO_ROOT" "$TEMPLATE_REPO"
  git -C "$TEMPLATE_REPO" config user.name "Bats"
  git -C "$TEMPLATE_REPO" config user.email "bats@example.invalid"

  rewrite_legacy_names "$REPO_ROOT/copier.yml" "$TEST_ROOT/legacy-copier.yml"
  rewrite_legacy_names \
    "$REPO_ROOT/template/.github/workflows/docker-publish.yml.jinja" \
    "$TEST_ROOT/legacy-docker-publish.yml.jinja"
  rewrite_legacy_names \
    "$REPO_ROOT/template/.github/actionlint.yaml.jinja" \
    "$TEST_ROOT/legacy-actionlint.yaml.jinja"

  if grep -Eq 'has_node_web_app(_pkg)?' "$TEST_ROOT/legacy-copier.yml"; then
    printf 'legacy copier config still defines renamed Node.js web-app variables\n' >&2
    return 1
  fi
  if ! grep -Eq '^has_web_app_pkg:$' "$TEST_ROOT/legacy-copier.yml" ||
    ! grep -Eq '^has_web_app:$' "$TEST_ROOT/legacy-copier.yml"; then
    printf 'legacy copier config is missing its previous Node.js web-app variables\n' >&2
    return 1
  fi

  LEGACY_REF=$(write_template_ref \
    "$TEST_ROOT/legacy-copier.yml" \
    "$TEST_ROOT/legacy-docker-publish.yml.jinja" \
    "$TEST_ROOT/legacy-actionlint.yaml.jinja" \
    "test: model legacy web-app variable names")
  CURRENT_REF=$(write_template_ref \
    "$REPO_ROOT/copier.yml" \
    "$REPO_ROOT/template/.github/workflows/docker-publish.yml.jinja" \
    "$REPO_ROOT/template/.github/actionlint.yaml.jinja" \
    "test: use current web-app variable names")

  export REPO_ROOT TEST_ROOT TEMPLATE_REPO LEGACY_REF CURRENT_REF
}

teardown_file() {
  rm -rf "$TEST_ROOT"
}

setup() {
  TEST_DIR=$(mktemp -d "$TEST_ROOT/case.XXXXXX")
}

teardown() {
  rm -rf "$TEST_DIR"
}

run_copier() {
  if command -v copier > /dev/null 2>&1; then
    copier "$@"
  else
    pipx run copier "$@"
  fi
}

copy_legacy_project() {
  run_copier copy --trust --defaults --vcs-ref "$LEGACY_REF" \
    --data-file "$REPO_ROOT/tests/fixtures/monorepo-node-workspace.yml" \
    "$TEMPLATE_REPO" "$1"
}

update_project() {
  run_copier update --trust --defaults --vcs-ref "$CURRENT_REF" "$1"
}

assert_copier_succeeded() {
  if [ "$status" -ne 0 ]; then
    printf '%s\n' "$output" >&2
    return 1
  fi
}

initialize_project_repo() {
  local project=$1
  git -C "$project" init --quiet
  git -C "$project" config user.name "Bats"
  git -C "$project" config user.email "bats@example.invalid"
  git -C "$project" add --all
  git -C "$project" commit --quiet -m "test: initialize generated project"
}

append_customization() {
  local project=$1
  local file=$2

  printf '\n# local customization marker\n' >> "$project/$file"
  git -C "$project" add -- "$file"
}

assert_no_conflict_markers() {
  local file=$1

  if grep -Eq '^(<<<<<<<|=======|>>>>>>>)' "$file"; then
    printf 'conflict markers found in %s\n' "$file" >&2
    return 1
  fi
}

@test "keeps customized Docker files when updating a template with legacy web-app variables" {
  local project="$TEST_DIR/project"
  local docker_publish=.github/workflows/docker-publish.yml
  local dockerignore=.dockerignore
  local actionlint=.github/actionlint.yaml

  run copy_legacy_project "$project"
  assert_copier_succeeded
  [ -f "$project/$docker_publish" ]
  [ -f "$project/$dockerignore" ]
  [ -f "$project/$actionlint" ]
  initialize_project_repo "$project"

  append_customization "$project" "$docker_publish"
  append_customization "$project" "$dockerignore"
  append_customization "$project" "$actionlint"
  git -C "$project" commit --quiet -m "test: customize generated Docker files"

  run update_project "$project"
  assert_copier_succeeded

  for file in "$docker_publish" "$dockerignore" "$actionlint"; do
    [ -f "$project/$file" ]
    assert_no_conflict_markers "$project/$file"
    grep -Fxq '# local customization marker' "$project/$file"
  done
}

@test "does not restore a deleted Docker ignore file when updating legacy answers" {
  local project="$TEST_DIR/project"
  local dockerignore=.dockerignore

  run copy_legacy_project "$project"
  assert_copier_succeeded
  [ -f "$project/$dockerignore" ]
  initialize_project_repo "$project"

  git -C "$project" rm --quiet -- "$dockerignore"
  git -C "$project" commit --quiet -m "test: remove generated Docker ignore file"

  run update_project "$project"
  assert_copier_succeeded
  [ ! -e "$project/$dockerignore" ]
}

@test "requires default filters for new variables in _exclude conditions" {
  run python3 -c '
import re
import sys
from pathlib import Path

source = Path(sys.argv[1]).read_text()
try:
    exclude = source.split("_exclude:\n", 1)[1].split("\n# Template parameters", 1)[0]
except IndexError:
    sys.exit("_exclude section not found")

conditions = re.findall(r"{%\s*if\s+(.*?)\s*%}", exclude)
if not conditions:
    sys.exit("no conditional _exclude entries found")

keywords = {"and", "or", "not", "in", "is", "true", "false", "none"}
unfiltered = set()
for condition in conditions:
    condition = re.sub(r"\x27(?:\\.|[^\x27])*\x27|\"(?:\\.|[^\"])*\"", "", condition)
    condition = re.sub(r"\b[A-Za-z_]\w*\s*\|\s*default\s*\(", "(", condition)
    unfiltered.update(
        name for name in re.findall(r"\b[A-Za-z_]\w*\b", condition)
        if name not in keywords
    )

allowed = set("""
_copier_operation
has_db
has_node
has_node_pkg
has_rust
has_rust_pkg
has_storybook
has_vrt
has_web_app
has_web_app_pkg
is_public
is_workspace
repo_id
root_storybook
root_vrt
subpackages
type
use_coverage
use_release_please
""".split())

if unfiltered != allowed:
    added = sorted(unfiltered - allowed)
    removed = sorted(allowed - unfiltered)
    if added:
        print("Unapproved variables without default(...) in _exclude: " + ", ".join(added))
    if removed:
        print("Whitelist variables now protected or unused: " + ", ".join(removed))
    print(
        "Copier evaluates current _exclude conditions against older template answers during update. "
        "Wrap variables missing from older templates in default(...) and update the whitelist only "
        "for variables that legacy templates already define."
    )
    sys.exit(1)
' "$REPO_ROOT/copier.yml"
  if [ "$status" -ne 0 ]; then
    printf '%s\n' "$output" >&2
    return 1
  fi
}
