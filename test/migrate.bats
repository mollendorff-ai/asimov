#!/usr/bin/env bats

load test_helper

setup() {
    setup_tmpdir
    setup_project "migratetest"
}

teardown() {
    teardown_tmpdir
}

# ─── No .asimov/ ────────────────────────────────────────────────────────

@test "migrate fails when no .asimov/ exists" {
    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 1 ]
    [[ "$output" == *"No .asimov/ directory found"* ]]
}

# ─── Pre-2.0 leftovers ──────────────────────────────────────────────────

# Migrate used to delete the files and folders asimov 1.x left in .asimov/.
# It no longer does; they show up as unexpected files for the owner to remove.
@test "migrate no longer deletes pre-2.0 files and folders, and flags them" {
    mkdir -p .asimov/roles .asimov/templates .asimov/hooks .asimov/protocols
    touch .asimov/project.yaml
    for f in warmup.json asimov.json green.json migrations.json; do
        echo '{}' > ".asimov/${f}"
    done

    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 0 ]
    [[ "$output" != *"Removed .asimov/"* ]]
    [[ "$output" == *"Unexpected files"* ]]
    for f in warmup.json asimov.json green.json migrations.json; do
        [ -f ".asimov/${f}" ]
        [[ "$output" == *".asimov/${f}"* ]]
    done
    for d in roles templates hooks protocols; do
        [ -d ".asimov/${d}" ]
        [[ "$output" == *".asimov/${d}"* ]]
    done
}

@test "migrate keeps CLAUDE.md, GEMINI.md and CODEX.md and says so" {
    mkdir -p .asimov
    touch .asimov/project.yaml
    echo "# my own instructions" > CLAUDE.md
    touch GEMINI.md CODEX.md

    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 0 ]
    [ "$(cat CLAUDE.md)" = "# my own instructions" ]
    [ -f GEMINI.md ]
    [ -f CODEX.md ]
    [[ "$output" == *"CLAUDE.md kept"* ]]
}

# ─── Slim project.yaml ──────────────────────────────────────────────────

@test "migrate removes legacy keys and adds new fields to project.yaml" {
    mkdir -p .asimov
    cat > .asimov/project.yaml << 'YAML'
identity:
  name: bigproj
  type: rust
quality:
  coverage: 100
files:
  main: src/main.rs
YAML

    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 0 ]
    # Legacy keys removed
    run yq -e '.quality' .asimov/project.yaml
    [ "$status" -ne 0 ]
    run yq -e '.files' .asimov/project.yaml
    [ "$status" -ne 0 ]
    # Identity preserved
    run yq -r '.identity.name' .asimov/project.yaml
    [ "$output" = "bigproj" ]
    # New fields added
    run yq -r '.description' .asimov/project.yaml
    [ "$output" = "TODO: describe your project" ]
    run yq -e '.stack' .asimov/project.yaml
    [ "$status" -eq 0 ]
    run yq -e '.conventions' .asimov/project.yaml
    [ "$status" -eq 0 ]
}

@test "migrate leaves fully enriched project.yaml untouched" {
    mkdir -p .asimov
    cat > .asimov/project.yaml << 'YAML'
format: 1
identity:
  name: slimproj
  type: node
description: "A cool project"
stack: []
conventions: []
YAML
    cat > .asimov/roadmap.yaml << 'YAML'
current:
  version: "1.0.0"
  status: released
YAML
    cp "${PROJECT_ROOT}/protocols/"*.json .asimov/

    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 0 ]
    [[ "$output" == *"Already up to date"* ]]
}

# ─── Protocol restoration ───────────────────────────────────────────────

@test "migrate adds missing protocols" {
    mkdir -p .asimov
    cat > .asimov/project.yaml << 'YAML'
identity:
  name: noproto
  type: shell
YAML

    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 0 ]
    [ -f .asimov/freshness.json ]
    [ -f .asimov/sycophancy.json ]
    [ -f .asimov/sprint.json ]
    [ -f .asimov/coding-standards.json ]
}

@test "migrate does not overwrite existing protocols" {
    mkdir -p .asimov
    cat > .asimov/project.yaml << 'YAML'
identity:
  name: customproto
  type: shell
YAML
    echo '{"rule":"custom"}' > .asimov/freshness.json
    cp "${PROJECT_ROOT}/protocols/sycophancy.json" .asimov/
    cp "${PROJECT_ROOT}/protocols/sprint.json" .asimov/
    cp "${PROJECT_ROOT}/protocols/coding-standards.json" .asimov/

    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 0 ]
    # Custom freshness should be preserved
    run jq -r '.rule' .asimov/freshness.json
    [ "$output" = "custom" ]
}

# ─── Pre-commit hook update ─────────────────────────────────────────────

@test "migrate updates pre-commit hook in git repo" {
    git init -q .
    mkdir -p .asimov
    cat > .asimov/project.yaml << 'YAML'
identity:
  name: hooktest
  type: shell
YAML

    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 0 ]
    [ -f .git/hooks/pre-commit ]
    [ -x .git/hooks/pre-commit ]
}

# ─── Orphan detection ───────────────────────────────────────────────────

@test "migrate warns about unexpected files" {
    mkdir -p .asimov
    cat > .asimov/project.yaml << 'YAML'
identity:
  name: orphantest
  type: shell
YAML
    # Copy standard protocols so they don't trigger "added" messages
    cp "${PROJECT_ROOT}/protocols/"*.json .asimov/
    # Create an orphan
    echo "stale" > .asimov/old-stuff.txt

    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 0 ]
    [[ "$output" == *"Unexpected files"* ]]
    [[ "$output" == *"old-stuff.txt"* ]]
}

# ─── Already up to date ─────────────────────────────────────────────────

@test "migrate reports up to date when nothing to do" {
    mkdir -p .asimov
    cat > .asimov/project.yaml << 'YAML'
format: 1
identity:
  name: cleanproj
  type: shell
description: "A clean project"
stack: []
conventions: []
YAML
    cat > .asimov/roadmap.yaml << 'YAML'
current:
  version: "1.0.0"
  status: released
YAML
    cp "${PROJECT_ROOT}/protocols/"*.json .asimov/

    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 0 ]
    [[ "$output" == *"Already up to date"* ]]
}

# ─── Protocol refresh ───────────────────────────────────────────────────

OLD_PROTOCOLS="${PROJECT_ROOT}/test/fixtures/old-protocols"

_project_with_current_protocols() {
    mkdir -p .asimov
    printf 'identity:\n  name: refresh\n  type: shell\ndescription: "x"\nstack: []\nconventions: []\n' > .asimov/project.yaml
    cp "${PROJECT_ROOT}/protocols/"*.json .asimov/
}

@test "migrate refreshes a freshness protocol that is an older shipped version" {
    _project_with_current_protocols
    cp "${OLD_PROTOCOLS}/freshness-2.1.0.json" .asimov/freshness.json
    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 0 ]
    [[ "$output" == *"Refreshed .asimov/freshness.json"* ]]
    cmp -s .asimov/freshness.json "${PROJECT_ROOT}/protocols/freshness.json"
}

@test "migrate refreshes a sprint protocol that is an older shipped version" {
    _project_with_current_protocols
    cp "${OLD_PROTOCOLS}/sprint-2.1.0.json" .asimov/sprint.json
    run "$ASIMOV_BIN" migrate
    [[ "$output" == *"Refreshed .asimov/sprint.json"* ]]
    cmp -s .asimov/sprint.json "${PROJECT_ROOT}/protocols/sprint.json"
}

@test "migrate refreshes several old protocols in one run" {
    _project_with_current_protocols
    cp "${OLD_PROTOCOLS}/freshness-2.1.0.json" .asimov/freshness.json
    cp "${OLD_PROTOCOLS}/sprint-2.1.0.json" .asimov/sprint.json
    run "$ASIMOV_BIN" migrate
    [[ "$output" == *"Refreshed .asimov/freshness.json"* ]]
    [[ "$output" == *"Refreshed .asimov/sprint.json"* ]]
    [[ "$output" == *"Migration complete."* ]]
}

@test "migrate keeps an edited protocol and shows how it differs" {
    _project_with_current_protocols
    printf '{\n  "rule": "my own freshness rule"\n}\n' > .asimov/freshness.json
    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 0 ]
    [[ "$output" == *"Kept .asimov/freshness.json"* ]]
    [[ "$output" == *"looks edited"* ]]
    [[ "$output" == *"< "*"my own freshness rule"* ]]
    [[ "$output" == *"> "*"ref fetch"* ]]
    [[ "$output" != *"Already up to date."* ]]
    [ "$(jq -r .rule .asimov/freshness.json)" = "my own freshness rule" ]
}

@test "migrate keeps an old protocol that was also edited" {
    _project_with_current_protocols
    sed 's/NEVER stop/NEVER stop, ever/' "${OLD_PROTOCOLS}/sprint-2.1.0.json" > .asimov/sprint.json
    ! cmp -s .asimov/sprint.json "${OLD_PROTOCOLS}/sprint-2.1.0.json"
    run "$ASIMOV_BIN" migrate
    [[ "$output" == *"Kept .asimov/sprint.json"* ]]
    grep -q 'NEVER stop, ever' .asimov/sprint.json
}

@test "migrate keeps a protocol that is not valid JSON and does not crash" {
    _project_with_current_protocols
    echo 'not json at all' > .asimov/sycophancy.json
    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 0 ]
    [[ "$output" == *"Kept .asimov/sycophancy.json"* ]]
    [ "$(cat .asimov/sycophancy.json)" = "not json at all" ]
}

@test "migrate says nothing about protocols that are already current" {
    _project_with_current_protocols
    run "$ASIMOV_BIN" migrate
    [[ "$output" != *"Refreshed"* ]]
    [[ "$output" != *"Kept"* ]]
}

@test "migrate refreshes an old protocol once, then leaves it alone" {
    _project_with_current_protocols
    cp "${OLD_PROTOCOLS}/freshness-2.1.0.json" .asimov/freshness.json
    run "$ASIMOV_BIN" migrate
    [[ "$output" == *"Refreshed .asimov/freshness.json"* ]]
    run "$ASIMOV_BIN" migrate
    [[ "$output" != *"Refreshed"* ]]
}

# ─── Quiet when nothing changed ─────────────────────────────────────────

# The tests above run in a folder with no .git, so they never reach the
# pre-commit hook step. These run in a real repo.
_current_project_in_git_repo() {
    _project_with_current_protocols
    yq -i '.format = 1' .asimov/project.yaml
    git init -q .
    mkdir -p .git/hooks
    cp "${PROJECT_ROOT}/hooks/pre-commit" .git/hooks/pre-commit
    chmod +x .git/hooks/pre-commit
}

@test "migrate in a git repo with a current hook says it is up to date" {
    _current_project_in_git_repo
    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 0 ]
    [[ "$output" == *"Already up to date."* ]]
    [[ "$output" != *"pre-commit hook"* ]]
    [[ "$output" != *"Migration complete"* ]]
}

@test "migrate updates an out-of-date hook once, then stays quiet" {
    _current_project_in_git_repo
    printf '#!/bin/bash\n# Generated by: asimov init\n' > .git/hooks/pre-commit
    run "$ASIMOV_BIN" migrate
    [[ "$output" == *"Updated pre-commit hook"* ]]
    [[ "$output" == *"Migration complete"* ]]
    cmp -s .git/hooks/pre-commit "${PROJECT_ROOT}/hooks/pre-commit"
    [ -x .git/hooks/pre-commit ]
    run "$ASIMOV_BIN" migrate
    [[ "$output" == *"Already up to date."* ]]
}

@test "migrate installs a missing hook" {
    _current_project_in_git_repo
    rm .git/hooks/pre-commit
    run "$ASIMOV_BIN" migrate
    [[ "$output" == *"Installed pre-commit hook"* ]]
    [ -x .git/hooks/pre-commit ]
}

@test "migrate treats a protocol that differs only by whitespace as current" {
    _current_project_in_git_repo
    # no final newline, as .asimov/sycophancy.json once was
    printf '%s' "$(cat "${PROJECT_ROOT}/protocols/sycophancy.json")" > .asimov/sycophancy.json
    ! cmp -s .asimov/sycophancy.json "${PROJECT_ROOT}/protocols/sycophancy.json"
    before="$(cat .asimov/sycophancy.json)"
    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 0 ]
    [[ "$output" == *"Already up to date."* ]]
    [[ "$output" != *"Kept"* ]]
    [ "$(cat .asimov/sycophancy.json)" = "$before" ]
}

@test "migrate treats a protocol with different indentation as current" {
    _current_project_in_git_repo
    jq -c . "${PROJECT_ROOT}/protocols/sprint.json" > .asimov/sprint.json
    run "$ASIMOV_BIN" migrate
    [[ "$output" == *"Already up to date."* ]]
    [[ "$output" != *"Kept"* ]]
}

@test "migrate still flags a protocol whose content differs" {
    _current_project_in_git_repo
    jq '.rule = "changed"' "${PROJECT_ROOT}/protocols/freshness.json" > .asimov/freshness.json
    run "$ASIMOV_BIN" migrate
    [[ "$output" == *"Kept .asimov/freshness.json"* ]]
    [[ "$output" == *"looks edited"* ]]
}

# ─── Format version ─────────────────────────────────────────────────────

_project_without_format() {
    mkdir -p .asimov
    printf 'identity:\n  name: old\n  type: shell\ndescription: "x"\nstack: []\nconventions: []\n' > .asimov/project.yaml
    cp "${PROJECT_ROOT}/protocols/"*.json .asimov/
}

@test "migrate sets the format version on a project that has none" {
    _project_without_format
    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 0 ]
    [[ "$output" == *"Set format 1 in project.yaml"* ]]
    [ "$(yq -r .format .asimov/project.yaml)" = "1" ]
}

@test "migrate upgrades an older format version" {
    _project_without_format
    yq -i '.format = 0' .asimov/project.yaml
    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 0 ]
    [[ "$output" == *"Upgraded project.yaml format 0 -> 1"* ]]
    [ "$(yq -r .format .asimov/project.yaml)" = "1" ]
}

@test "migrate leaves a current format version alone" {
    _project_without_format
    yq -i '.format = 1' .asimov/project.yaml
    run "$ASIMOV_BIN" migrate
    [[ "$output" != *"format"* ]]
    [ "$(yq -r .format .asimov/project.yaml)" = "1" ]
}

@test "migrate refuses a project with a newer format and changes nothing" {
    _project_without_format
    yq -i '.format = 99' .asimov/project.yaml
    echo '{}' > .asimov/warmup.json
    before="$(cat .asimov/project.yaml)"
    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 1 ]
    [[ "$output" == *"newer than this asimov understands"* ]]
    [[ "$output" == *"asimov update"* ]]
    [ -f .asimov/warmup.json ]
    [ "$(cat .asimov/project.yaml)" = "$before" ]
}

@test "migrate refuses a format that is not a whole number" {
    _project_without_format
    yq -i '.format = "two"' .asimov/project.yaml
    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 1 ]
    [[ "$output" == *"must be a whole number"* ]]
}

@test "migrate sets the format version after the other upgrades, in one run" {
    mkdir -p .asimov
    printf 'identity:\n  name: bare\n  type: shell\n' > .asimov/project.yaml
    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 0 ]
    [ "$(yq -r .format .asimov/project.yaml)" = "1" ]
    [ "$(yq -r '.stack | length' .asimov/project.yaml)" = "0" ]
    run "$ASIMOV_BIN" migrate
    [[ "$output" == *"Already up to date."* ]]
}
