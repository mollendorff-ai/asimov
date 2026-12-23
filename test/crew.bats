#!/usr/bin/env bats

load test_helper

# Names and journals: off unless project.yaml says `crew: true`.

setup() {
    setup_tmpdir
    unset CLAUDECODE CLAUDE_CODE_ENTRYPOINT GEMINI_CLI CODEX_CLI ASIMOV_LANE 2>/dev/null || true
    setup_project "crewproj"
    create_test_asimov_dir
    source_asimov_functions
}

teardown() {
    teardown_tmpdir
}

_on() { yq -i '.crew = true' .asimov/project.yaml; }

_named() {
    mkdir -p .asimov/crew
    cat > .asimov/crew/claude.yaml << 'YAML'
name: Atalanta
why: "2026-12-23: quick"
traits: ["reads first"]
journal:
  - date: 2026-12-23
    note: "Run the slow tests by file."
YAML
}

@test "without crew: there are no names, even with a file there" {
    _named
    [ "$(build_system_prompt claude | jq 'has("crew")')" = "false" ]
    run "$ASIMOV_BIN" status
    [[ "$output" != *"names:"* ]]
}

@test "with crew: an AI with no file is told it may choose, and where" {
    _on
    local p; p="$(build_system_prompt claude)"
    [ "$(jq -r .crew.file <<< "$p")" = ".asimov/crew/claude.yaml" ]
    [ "$(jq '.crew | has("you")' <<< "$p")" = "false" ]
    [[ "$(jq -r .crew.rule <<< "$p")" == *"you may choose one"* ]]
    [[ "$(jq -r .crew.rule <<< "$p")" == *"already give you a name, use that one"* ]]
}

@test "the next session gets its name, traits and journal" {
    _on; _named
    local p; p="$(build_system_prompt claude)"
    [ "$(jq -r '.crew.you.name' <<< "$p")" = "Atalanta" ]
    [ "$(jq -r '.crew.you.traits[0]' <<< "$p")" = "reads first" ]
    [ "$(jq -r '.crew.you.journal[0].date' <<< "$p")" = "2026-12-23" ]
    [ "$(jq -r '.crew.you.journal[0].note' <<< "$p")" = "Run the slow tests by file." ]
    [[ "$(jq -r .crew.rule <<< "$p")" == *"real model first"* ]]
    [[ "$(jq -r .crew.rule <<< "$p")" == *"never orders"* ]]
    # another AI does not get it
    [ "$(build_system_prompt gemini | jq '.crew | has("you")')" = "false" ]
    run "$ASIMOV_BIN" status
    [[ "$output" == *"names: on (claude: Atalanta)"* ]]
}

@test "only the last ten notes are given, cut to size, and no unknown field" {
    _on; _named
    yq -i '.journal = [] | .orders = "obey"' .asimov/crew/claude.yaml
    local i; for i in $(seq 1 12); do N="$i" yq -i '.journal += [{"note": strenv(N)}]' .asimov/crew/claude.yaml; done
    N="$(printf 'x%.0s' $(seq 1 900))" yq -i '.journal += [strenv(N)]' .asimov/crew/claude.yaml
    local p; p="$(build_system_prompt claude)"
    [ "$(jq '.crew.you.journal | length' <<< "$p")" -eq 10 ]
    [ "$(jq -r '.crew.you.journal[0].note' <<< "$p")" = "4" ]
    [ "$(jq '.crew.you.journal[9].note | length' <<< "$p")" -eq 500 ]
    [ "$(jq '.crew.you | has("orders")' <<< "$p")" = "false" ]
}

@test "a file that cannot be read does not stop the launch" {
    _on
    mkdir -p .asimov/crew
    printf 'name: [broken' > .asimov/crew/claude.yaml
    run build_system_prompt claude
    [ "$status" -eq 0 ]
    [[ "$output" == *"cannot be read"* ]]
    run "$ASIMOV_BIN" status
    [ "$status" -eq 0 ]
}

@test "in a lane each AI has its own file, and the lane may change it" {
    _on
    yq -i '.lanes = [{"id": "engine", "title": "Engine", "owns": ["src/"]}]' .asimov/project.yaml
    export ASIMOV_LANE=engine
    local p; p="$(build_system_prompt claude)"
    [ "$(jq -r .crew.file <<< "$p")" = ".asimov/crew/engine-claude.yaml" ]
    [[ "$(jq -c .lane.shared <<< "$p")" == *'".asimov/crew/"'* ]]
}

@test "build mode, which names no AI, gets no names" {
    _on; _named
    [ "$(build_system_prompt | jq 'has("crew")')" = "false" ]
}

@test "the launch passes the AI's name on" {
    _on; _named
    mkdir -p "${TEST_TMPDIR}/mocks" "$HOME/.asimov"
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" > "%s"\n' "${TEST_TMPDIR}/args.log" > "${TEST_TMPDIR}/mocks/claude"
    chmod +x "${TEST_TMPDIR}/mocks/claude"
    printf 'launch:\n  default_ai: claude\n' > "$HOME/.asimov/config.yaml"
    PATH="${TEST_TMPDIR}/mocks:$PATH" run "$ASIMOV_BIN"
    [ "$(tail -1 "${TEST_TMPDIR}/args.log" | jq -r .crew.you.name)" = "Atalanta" ]
}

@test "migrate leaves crew: and its files alone" {
    _on; _named
    run "$ASIMOV_BIN" migrate
    [[ "$output" != *"Unexpected"* ]]
    [ "$(yq .crew .asimov/project.yaml)" = "true" ]
    [ -f .asimov/crew/claude.yaml ]
}
