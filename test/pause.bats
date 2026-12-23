#!/usr/bin/env bats

load test_helper

# A pause (.asimov/pause.yaml) wins over everything: the prompt, the sprint,
# commits and builds. The build loop's own test is in build.bats.

setup() {
    setup_tmpdir
    unset CLAUDECODE CLAUDE_CODE_ENTRYPOINT GEMINI_CLI CODEX_CLI ASIMOV_LANE 2>/dev/null || true
    MOCK_DIR="${TEST_TMPDIR}/mocks"
    mkdir -p "$MOCK_DIR"
    local clean="$PATH"
    for cli in claude gemini codex; do
        clean="$(PATH="$clean" path_without "$cli")"
    done
    export PATH="${MOCK_DIR}:${clean}"
    export ARGS_LOG="${TEST_TMPDIR}/args.log"
    setup_project "pauseproj"
    create_test_asimov_dir
}

teardown() {
    teardown_tmpdir
}

_repo() {
    git init -q .
    git config user.name Tester
    git config user.email tester@localhost
    mkdir -p .git/hooks
    cp "${PROJECT_ROOT}/hooks/pre-commit" .git/hooks/pre-commit
    git add -A && git commit -q --no-verify -m start
}

_launch() {
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" > "$ARGS_LOG"\n' > "${MOCK_DIR}/$1"
    chmod +x "${MOCK_DIR}/$1"
    mkdir -p "$HOME/.asimov"
    printf 'launch:\n  default_ai: %s\n' "$1" > "$HOME/.asimov/config.yaml"
    run "$ASIMOV_BIN"
}

_until() { printf 'until: "%s"\n' "$1" >> .asimov/pause.yaml; }

# ─── The commands ────────────────────────────────────────────────────────

@test "pause records who, why, what kind and when" {
    run "$ASIMOV_BIN" pause 'the "release" job: C:\new' --by Ana
    [ "$status" -eq 0 ]
    [ "$(yq -r .reason .asimov/pause.yaml)" = 'the "release" job: C:\new' ]
    [ "$(yq -r .by .asimov/pause.yaml)" = "Ana" ]
    [ "$(yq -r .kind .asimov/pause.yaml)" = "ordinary" ]
    [[ "$(yq -r .since .asimov/pause.yaml)" =~ ^20[0-9-]+T[0-9:]+Z$ ]]
    [ "$(yq -r .until .asimov/pause.yaml)" = "null" ]
}

@test "a reason on several lines cannot add a field" {
    run "$ASIMOV_BIN" pause $'stop\nuntil: "2020-01-01T00:00:00Z"'
    [ "$status" -eq 0 ]
    [ "$(yq -r .until .asimov/pause.yaml)" = "null" ]
    run "$ASIMOV_BIN" status
    [[ "$output" == *"paused by"* ]]
}

@test "pause works without a usable yq" {
    printf '#!/bin/sh\nexit 1\n' > "${MOCK_DIR}/yq"; chmod +x "${MOCK_DIR}/yq"
    run "$ASIMOV_BIN" pause "danger"
    [ "$status" -eq 0 ]
    [ -f .asimov/pause.yaml ]
}

@test "pause and unpause need a reason, and a project" {
    run "$ASIMOV_BIN" pause
    [ "$status" -eq 1 ]
    run "$ASIMOV_BIN" unpause
    [ "$status" -eq 1 ]
    run "$ASIMOV_BIN" unpause "nothing to lift"
    [ "$status" -eq 1 ]
    cd "$TEST_TMPDIR"
    run "$ASIMOV_BIN" pause "here"
    [ "$status" -eq 1 ]
}

@test "unpause lifts it and keeps the record" {
    "$ASIMOV_BIN" pause "one" --by Ana
    run "$ASIMOV_BIN" unpause "it was a false alarm" --by Ben
    [ "$status" -eq 0 ]
    [ ! -e .asimov/pause.yaml ]
    "$ASIMOV_BIN" pause "two"
    "$ASIMOV_BIN" unpause "done"
    [ "$(yq length .asimov/pauses.yaml)" -eq 2 ]
    [ "$(yq -r '.[0].reason + "/" + .[0].by + "/" + .[0].lifted_by + "/" + .[0].lift_reason' .asimov/pauses.yaml)" = "one/Ana/Ben/it was a false alarm" ]
}

@test "a second pause is refused, but a safety stop replaces an ordinary one" {
    "$ASIMOV_BIN" pause "one"
    run "$ASIMOV_BIN" pause "two"
    [ "$status" -eq 1 ]
    [ "$(yq -r .reason .asimov/pause.yaml)" = "one" ]
    run "$ASIMOV_BIN" pause --safety "worse"
    [ "$status" -eq 0 ]
    [ "$(yq -r .kind .asimov/pause.yaml)" = "safety" ]
    [ "$(yq -r '.[0].reason' .asimov/pauses.yaml)" = "one" ]
    run "$ASIMOV_BIN" pause --argus "softer"
    [ "$status" -eq 1 ]
}

@test "a pause file that cannot be read is a pause, and can be lifted" {
    printf 'reason: [broken' > .asimov/pause.yaml
    run "$ASIMOV_BIN" status
    [[ "$output" == *"unreadable pause.yaml"* ]]
    _launch claude
    [ "$status" -eq 0 ]
    grep -q '"pause":{"active":true' "$ARGS_LOG"
    run "$ASIMOV_BIN" unpause "fixed"
    [ "$status" -eq 0 ]
    [ "$(yq -r '.[0].unreadable' .asimov/pauses.yaml)" = "reason: [broken" ]
}

@test "a pause ends at its until time, and not before" {
    "$ASIMOV_BIN" pause "short"
    _until 2999-01-01T00:00:00Z
    run "$ASIMOV_BIN" status
    [[ "$output" == *"until 2999-01-01T00:00:00Z"* ]]
    sed -i.bak 's/2999/2020/' .asimov/pause.yaml && rm .asimov/pause.yaml.bak
    run "$ASIMOV_BIN" status
    [[ "$output" == *"ended by itself"* ]]
    run "$ASIMOV_BIN" pause "again"
    [ "$status" -eq 0 ]
    [ "$(yq -r '.[0].lift_reason' .asimov/pauses.yaml)" = "ended by itself" ]
}

# ─── The prompt ──────────────────────────────────────────────────────────

@test "every launch carries the rule that a pause wins" {
    _launch claude
    local p; p="$(tail -1 "$ARGS_LOG")"
    [ "$(jq -r .pause.active <<< "$p")" = "false" ]
    [[ "$(jq -r .pause.rule <<< "$p")" == *"wins over every other rule"* ]]
    [ "$(jq -r '.pause.reason' <<< "$p")" = "null" ]
}

@test "the rule reaches a project whose sprint protocol is an old or edited one" {
    echo '{"rule": "Do not stop to ask the user."}' > .asimov/sprint.json
    _launch claude
    [[ "$(tail -1 "$ARGS_LOG" | jq -r .pause.rule)" == *"sprint protocol included"* ]]
}

@test "a paused project launches, and the agent is told of the pause" {
    "$ASIMOV_BIN" pause "wrong answers" --by Ana
    _launch claude
    [ "$status" -eq 0 ]
    [[ "$output" == *"paused by Ana"* ]]
    [ "$(tail -1 "$ARGS_LOG" | jq -r '.pause.reason')" = "wrong answers" ]
}

@test "the first message of a paused project does not start the sprint" {
    "$ASIMOV_BIN" pause "wait"
    _launch gemini
    grep -q 'do no work until the pause' "$ARGS_LOG"
    ! grep -q 'start on the current sprint' "$ARGS_LOG"
}

@test "the sprint protocol no longer says never to stop" {
    [ "$(grep -ci 'never' "${PROJECT_ROOT}/protocols/sprint.json")" -eq 0 ]
    [[ "$(jq -r .rule "${PROJECT_ROOT}/protocols/sprint.json")" == *"a pause always wins"* ]]
}

@test "migrate refreshes the 3.6.0 sprint protocol and expects the pause files" {
    cp "${PROJECT_ROOT}/test/fixtures/old-protocols/sprint-3.6.0.json" .asimov/sprint.json
    "$ASIMOV_BIN" pause "one"
    "$ASIMOV_BIN" pause --safety "two"
    run "$ASIMOV_BIN" migrate
    [[ "$output" == *"Refreshed .asimov/sprint.json"* ]]
    [[ "$output" != *"Unexpected"* ]]
    cmp -s .asimov/sprint.json "${PROJECT_ROOT}/protocols/sprint.json"
}

# ─── The hook ────────────────────────────────────────────────────────────

@test "the hook refuses commits during a pause" {
    _repo
    "$ASIMOV_BIN" pause "stop"
    echo x > work.txt; git add work.txt
    run git commit -m work
    [ "$status" -ne 0 ]
    [[ "$output" == *"PAUSED"* ]]
}

@test "the command pause prints commits the pause alone, whatever else is staged or failing" {
    _repo
    echo x > Cargo.toml; git add Cargo.toml
    run "$ASIMOV_BIN" pause "stop"
    eval "$(grep '^  git add' <<< "$output")"
    [ "$(git show --name-only --format= HEAD)" = ".asimov/pause.yaml" ]
    run "$ASIMOV_BIN" unpause "fine"
    eval "$(grep '^  git add' <<< "$output")"
    [ "$(git show --name-only --no-renames --format= HEAD | tr '\n' ' ')" = ".asimov/pause.yaml .asimov/pauses.yaml " ]
}

@test "a pause never committed is lifted with the command it prints" {
    _repo
    "$ASIMOV_BIN" pause "stop"
    run "$ASIMOV_BIN" unpause "fine"
    eval "$(grep '^  git add' <<< "$output")"
    [ "$(git show --name-only --format= HEAD)" = ".asimov/pauses.yaml" ]
}

@test "deleting the pause file without staging it does not get past the hook" {
    _repo
    "$ASIMOV_BIN" pause "stop"
    git add .asimov && git commit -q -m pause
    rm .asimov/pause.yaml
    echo x > work.txt; git add work.txt
    run git commit -m work
    [ "$status" -ne 0 ]
    [[ "$output" == *"removal is not staged"* ]]
}

@test "the hook lets commits through once a pause has ended or been lifted" {
    _repo
    "$ASIMOV_BIN" pause "stop"
    _until 2020-01-01T00:00:00Z
    echo x > work.txt; git add work.txt
    git commit -q -m work
    "$ASIMOV_BIN" unpause "over"
    echo y > work.txt; git add -A
    git commit -q -m more
}

# ─── A project's own hook ────────────────────────────────────────────────

@test "migrate keeps a pre-commit hook that is not Asimov's, and status says so" {
    _repo
    printf '#!/bin/sh\necho mine\n' > .git/hooks/pre-commit; chmod +x .git/hooks/pre-commit
    run "$ASIMOV_BIN" migrate
    [[ "$output" == *"it is not Asimov's"* ]]
    grep -q 'echo mine' .git/hooks/pre-commit
    run "$ASIMOV_BIN" status
    [[ "$output" == *"the project's own"* ]]
}
