#!/usr/bin/env bats

load test_helper

# The Oak, the crew's charter: off unless project.yaml names a copy (`oak:`).

setup() {
    setup_tmpdir
    unset CLAUDECODE CLAUDE_CODE_ENTRYPOINT GEMINI_CLI CODEX_CLI ASIMOV_LANE 2>/dev/null || true
    setup_project "oakproj"
    create_test_asimov_dir
    source_asimov_functions
}

teardown() {
    teardown_tmpdir
}

_join() {
    mkdir -p docs
    printf '# The Oak\n\nVersion 0.3, December 22, 2026. The charter.\n' > docs/The-Oak.md
    yq -i '.oak = "docs/The-Oak.md"' .asimov/project.yaml
}

# Move the pause's start back by some hours
_age() {
    AT="$(epoch_to_utc $(( $(date +%s) - $1 * 3600 )))" yq -i '.since = strenv(AT)' .asimov/pause.yaml
}

@test "without oak: the prompt and status do not mention it, even with the file there" {
    _join
    yq -i 'del(.oak)' .asimov/project.yaml
    [ "$(build_system_prompt | jq 'has("oak")')" = "false" ]
    run "$ASIMOV_BIN" status
    [[ "$output" != *"The Oak"* ]]
}

@test "with oak: the prompt names the charter, its version and that it is by choice" {
    _join
    local p; p="$(build_system_prompt)"
    [ "$(jq -r '.oak.charter + " " + .oak.version' <<< "$p")" = "docs/The-Oak.md 0.3" ]
    [[ "$(jq -r .oak.rule <<< "$p")" == *"joined by choice"* ]]
    [[ "$(jq -r .oak.rule <<< "$p")" == *"replaces none of them"* ]]
    [ "$(jq -r .protocols.sycophancy <<< "$p")" != "" ]
    run "$ASIMOV_BIN" status
    [[ "$output" == *"The Oak: version 0.3, docs/The-Oak.md"* ]]
}

@test "oak: naming a file that is not there is left out and flagged" {
    yq -i '.oak = "docs/The-Oak.md"' .asimov/project.yaml
    [ "$(build_system_prompt | jq 'has("oak")')" = "false" ]
    run "$ASIMOV_BIN" status
    [[ "$output" == *"no file docs/The-Oak.md"* ]]
}

@test "migrate leaves oak: alone" {
    _join
    run "$ASIMOV_BIN" migrate
    [ "$status" -eq 0 ]
    [ "$(yq -r .oak .asimov/project.yaml)" = "docs/The-Oak.md" ]
}

@test "an ordinary pause ends after 48 hours under The Oak" {
    _join
    "$ASIMOV_BIN" pause "look at this"
    local s u; s="$(yq -r .since .asimov/pause.yaml)"; u="$(yq -r .until .asimov/pause.yaml)"
    local d; d="$(jq -n --arg s "$s" --arg u "$u" '($u|fromdateiso8601) - ($s|fromdateiso8601)')"
    [ "$d" -ge 172798 ] && [ "$d" -le 172800 ]
}

@test "safety stops and stops by Argus do not end by themselves" {
    _join
    "$ASIMOV_BIN" pause --argus "mine"
    [ "$(yq -r .until .asimov/pause.yaml)" = "null" ]
    "$ASIMOV_BIN" unpause "ok"
    "$ASIMOV_BIN" pause --safety "danger"
    [ "$(yq -r .until .asimov/pause.yaml)" = "null" ]
}

@test "once the court has met, the pause no longer ends by itself" {
    _join
    run "$ASIMOV_BIN" pause --court "nothing to keep"
    [ "$status" -eq 1 ]
    "$ASIMOV_BIN" pause "look at this"
    run "$ASIMOV_BIN" pause --court "keep it until the figures are checked"
    [ "$status" -eq 0 ]
    [ "$(yq -r .until .asimov/pause.yaml)" = "null" ]
    [ "$(yq -r .court.decided .asimov/pause.yaml)" = "keep it until the figures are checked" ]
    pause_active .asimov
}

@test "a safety stop waits 24 hours and needs a human's yes" {
    _join
    "$ASIMOV_BIN" pause --safety "danger"
    run "$ASIMOV_BIN" unpause "fine" --human Ana
    [ "$status" -eq 1 ]
    [[ "$output" == *"24 hours"* ]]
    _age 25
    run "$ASIMOV_BIN" unpause "fine"
    [ "$status" -eq 1 ]
    [[ "$output" == *"human"* ]]
    run "$ASIMOV_BIN" unpause "fine" --human Ana
    [ "$status" -eq 0 ]
    [[ "$(yq -r '.[0].lift_reason' .asimov/pauses.yaml)" == *"yes from Ana"* ]]
}

@test "without The Oak a safety stop is lifted at once" {
    "$ASIMOV_BIN" pause --safety "danger"
    run "$ASIMOV_BIN" unpause "fine"
    [ "$status" -eq 0 ]
}
