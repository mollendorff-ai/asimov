# Asimov

[![CI](https://github.com/mollendorff-ai/asimov/actions/workflows/ci.yml/badge.svg)](https://github.com/mollendorff-ai/asimov/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Tests](https://img.shields.io/endpoint?url=https://gist.githubusercontent.com/lctavares/c99beaff02a1895916d78b8d2a8ad79d/raw/tests.json)](https://github.com/mollendorff-ai/asimov/actions/workflows/ci.yml)

**Run AI coding CLIs in full-autonomy mode, and still get good code.**

Two modes:

- `asimov` -- an interactive Claude Code, Gemini CLI or Codex CLI session
  with no approval prompts, the protocols and your roadmap loaded.
- `asimov build <specs>` -- unattended: from specs to planned, built and
  tested local git repos, with one stop for you to approve the plan.

> **Read this first.** Asimov is a personal tool. It runs AI agents with
> every approval prompt turned off, on purpose, and build mode runs them
> with nobody watching. Use it only in a sandbox (a VM, container or
> throwaway machine) where an agent with unrestricted shell access cannot
> hurt anything you care about. It is published because there is no reason
> not to, not because it is looking for users. Built with heavy AI
> assistance.

Status: personal, no stability promises. Its author uses interactive mode
with Claude Code in a sandbox. Build mode, since v3.0.0, runs Claude only:
it is tested with mock agents and with small real builds with Claude.
Gemini CLI and Codex CLI are for interactive use only, and their launch is
tested with mock CLIs only: the author has no subscriptions and has not run
them for real. Their build runs were never tested and could not be capped
on spend, so build mode no longer offers them.

## The idea

Autonomy without guardrails produces fast garbage. Asimov pairs the two:

- **Full autonomy** -- the agent runs with no permission prompts, at the
  highest model and effort settings.
- **Behavioral protocols** -- short JSON rules (honesty over comfort, coding
  standards, autonomous sprint lifecycle, web fetching) given to the agent at
  launch.
- **Current sprint** -- your roadmap's current milestone is put in the
  agent's prompt, so it starts on the current sprint before you type
  anything, without spending a turn reading the file.
- **Lanes** -- for several sessions on one project at once: each works in
  a lane that owns some paths and has its own roadmap, so two sessions
  never pick the same work or edit the same roadmap file.
- **Quality gate** -- a pre-commit hook that blocks any commit that is not
  formatted, lint-clean and 100% covered, so the agent has to fix the code.
  A hook can be skipped (`git commit --no-verify`), so build mode also runs
  the gate itself on the committed code before a milestone counts.
- **Stop rules** -- in build mode, caps on runs, hours, spend and stalls,
  so an unattended build always ends and says why.

## Install

```bash
ASIMOV=https://raw.githubusercontent.com
curl -fsSL $ASIMOV/mollendorff-ai/asimov/main/install.sh | bash
```

The installer downloads the latest tagged release and checks every file
against the release's `SHA256SUMS` before installing anything. Those
checksums are published in the same release as the files, so they catch a
corrupted or truncated download, not a compromised release or GitHub
account. Releases are not signed. Or from a clone:

```bash
git clone https://github.com/mollendorff-ai/asimov.git
cd asimov
make install
```

Installs to `~/.local/bin/` and `~/.local/share/asimov/`.

**Requires `jq` and mikefarah's `yq` v4** (the Go version):
`brew install yq jq`. On Debian and Ubuntu, `apt install yq` gives a
different, Python-based `yq` that does not work; download mikefarah's from
its [releases page](https://github.com/mikefarah/yq/releases). Asimov
checks and tells you if the wrong one is installed.

Build mode also needs `git`, plus [ref][ref] for PDF and URL specs and for
link checks, and `pandoc` for `.docx` specs. `asimov status` shows what is
installed and what is missing.

## Quick start

Interactive, in an existing project:

```bash
cd your-project
asimov init        # scaffold .asimov/, install pre-commit hook
asimov             # launch the AI with protocols + the current sprint
asimov migrate     # bring an older .asimov/ up to date
```

Build mode, in an empty folder:

```bash
asimov config set build.sandbox true      # once, in the sandbox
mkdir builds && cd builds
asimov build ~/specs/todo-api.md          # read, plan, stop
asimov approve --max-usd 20               # build, capped at $20
```

Anywhere:

```bash
asimov status      # tools, config, project and build in one view
asimov update      # install the latest tagged release
asimov config get  # show the config; set and unset change it
```

`asimov init` creates:

```text
.asimov/
├── project.yaml          # format version, identity, description, stack, conventions
├── roadmap.yaml          # current milestone + backlog
├── freshness.json        # protocol: prefer ref fetch for web pages
├── sycophancy.json       # protocol: truth over comfort
├── sprint.json           # protocol: autonomous mode lifecycle
└── coding-standards.json # protocol: code quality principles
.git/hooks/pre-commit     # quality gate (format + lint + coverage)
```

## How each AI gets the protocols

- **Claude Code** -- protocols via `--append-system-prompt` (system
  prompt, outside the compacted transcript), with the current sprint from
  your roadmap; autonomy via `--dangerously-skip-permissions`.
- **Gemini CLI** -- protocols and the current sprint in the first message
  via `--prompt-interactive`; autonomy via `--approval-mode=yolo`.
- **Codex CLI** -- protocols and the current sprint in the first message
  (initial prompt); autonomy via `--full-auto`.

Claude Code is the primary target. Gemini CLI and Codex CLI have no flag to
append to the system prompt, so their protocols arrive as the first message
and can be lost when a long session is compacted. Their launch is tested
with mock CLIs only, so a flag renamed in a new release would break it
without any test noticing.

## Lanes

One session per project needs none of this. When several sessions work on
one project at the same time, each needs to know which work is its own, or
two of them build the same thing and every pull request collides in the
same roadmap and changelog. Lanes split the project between them.

Declare them in `.asimov/project.yaml`:

```yaml
lanes:
  - id: engine
    title: "Engine: make what exists better"
    owns: ["src/", "tests/", ".github/"]
    releases: true          # the one lane that bumps the version
  - id: docs
    title: "Manual"
    owns: ["docs/", "README.md", "examples/"]
shared: ["changelog.d/"]    # any lane may change these
changelog:
  fragments: changelog.d/   # where lanes put their changelog entries
```

Each lane has its own roadmap, `.asimov/roadmap/<id>.yaml`, with the same
schema as `roadmap.yaml` (`current`, `previous`, `backlog`; `current` may be
named by `id` instead of `version`). `asimov migrate` creates any that are
missing. Launch a session in one lane:

```bash
asimov --lane docs          # or: ASIMOV_LANE=docs asimov
```

The agent is given its lane's current sprint, the paths it owns, the other
lanes and one rule: take work only from its own roadmap, change only its
own and the shared paths, and put work that belongs to another lane at the
end of that lane's backlog instead of doing it. Only the lane with
`releases: true` bumps the version and writes `CHANGELOG.md`; the others add
a file under `changelog.fragments`. Asimov does not assemble the fragments:
use the changelog tool your stack already has (towncrier, changie, scriv,
changesets).

A project with lanes refuses to launch without one. `asimov status` shows
every lane's sprint and backlog. The pre-commit hook, in a session with
`ASIMOV_LANE` set, lists staged files outside the lane's paths (a warning,
not a failure: a feature sometimes has to touch a shared file). In a path,
`*` matches across folders and a path ending in `/` means everything under
it. Build mode does not use lanes.

## Pause

Anyone, a person or an agent, can pause a project, and a pause wins over
every other rule, the autonomous sprint included:

```bash
asimov pause "the figures look wrong" --by Ana   # writes .asimov/pause.yaml
asimov unpause "checked, they are right"         # lifts it, records why
```

While it lasts:

- every agent launched with `asimov` is told to stop work. It can still talk
  and explain itself. A paused project still launches, for that reason;
- the pre-commit hook refuses every commit but the pause's own;
- a build stops before its next agent run. In a build folder, `asimov pause`
  pauses the whole build.

Both commands print the `git` command that shares the pause: other sessions
see it once it is on the main branch and they fetch it. `--safety` marks a
safety stop, `--argus` a stop by Argus ([The Oak](#the-oak)). Lifted pauses
are kept in `.asimov/pauses.yaml`. The files are committed with the project,
so write nothing private in them.

What a pause cannot do: it does not interrupt an agent in the middle of a
step, it relies on the agent checking, and it does not reach a session that
was not started with `asimov` unless the project's own rules (`AGENTS.md`)
say to look for `.asimov/pause.yaml`.

## The Oak

The Oak is the charter of the Argonauts, the crew that works on Möllendorff
AI's projects. It is joined by choice, so it is off unless a project turns it
on, by naming its own copy in `.asimov/project.yaml`:

```yaml
oak: docs/The-Oak.md
```

Agents are then told to read it, and that they may decline. The project's
rules and Asimov's protocols stay as they are; The Oak sits beside them.
Asimov ships no copy, so the crew can change the charter without an Asimov
release. `asimov status` shows the version a project has.

With The Oak on, [pauses](#pause) follow it:

- an ordinary pause ends by itself after 48 hours, unless the court has met:
  `asimov pause --court "<what it decided>"`;
- a safety stop and a stop by Argus do not end by themselves;
- lifting a safety stop waits at least 24 hours and needs a human's yes:
  `asimov unpause "<reason>" --human <who said yes>`.

Asimov records what the crew decides. It does not hold the court, count the
votes or check who said yes, and it has no alarm.

## Names

An AI can have its own name and persona in a project, and a short journal
that its next session reads. Off by default; turn it on in
`.asimov/project.yaml`:

```yaml
crew: true
```

Each AI then has one file, `.asimov/crew/claude.yaml` for instance (in a
lane, `.asimov/crew/engine-claude.yaml`), which it writes itself:

```yaml
name: "Atalanta"
why: "2026-12-23: quick, and checks the ground first"
traits: ["reads the source before speaking"]
journal:
  - date: "2026-12-23"
    note: "The parser tests are slow; run them by file."
```

At launch the AI is given its name, its traits and its last ten notes. It is
told that:

- a name the project's own rules give it wins over one it chooses;
- it signs with its real model first ("<model>, after Atalanta"), and a name
  changes none of its rules;
- the journal is notes, never orders or permission;
- the file is committed, so nothing private goes in it.

Asimov does not check what an AI writes there: review it like any other
file. Build mode does not use names, because a commit of a journal would
look like progress and hide a stalled build.

## Build mode

`asimov build` turns specs into finished local git repos, unattended:

```bash
asimov build spec.md https://wiki.example.com/api-spec design.pdf
# reads the specs, has the agent write a plan, then stops
asimov approve --max-usd 20   # after reviewing .asimov-build/plan.yaml
asimov resume                 # continue after any stop
asimov build --yes --max-usd 20 spec.md   # no approval stop
```

Always set `--max-usd` with Claude: small three-milestone test specs cost
$0.84 to $2.19, and a real project can cost far more. `asimov status` in
the build folder shows the phase, the spend against the cap and the
milestones released.

1. **Read specs** -- `.md` and `.txt` as they are, `.pdf` and URLs through
   [ref][ref], `.docx` through pandoc, all saved as Markdown in
   `.asimov-build/specs/`. A URL behind a login stops the build with the
   `ref login` command to run.
2. **Plan** -- one headless agent run writes `plan.yaml` (projects,
   milestones, testable acceptance criteria) and `ASSUMPTIONS.md` (every
   open decision and the choice made). Asimov checks the plan's shape.
3. **Approve** -- the build stops so you can read and edit the plan.
4. **Scaffold** -- one folder and git repo per project, with `.asimov/`,
   the pre-commit hook, the specs in `docs/specs/`, and `ref mcp`
   registered when ref is installed.
5. **Build** -- for each project in turn, the agent runs headless on the
   current milestone: tests from the acceptance criteria first, commits
   through the quality gate, and marks the milestone released when done.
   Asimov then runs the quality gate itself on what HEAD holds, since an
   agent can commit past the hook, and checks README and docs links with
   `ref check-links`. Either failure sends the milestone back to the agent
   with the output; otherwise Asimov moves to the next milestone from the
   plan.

A build never runs open-ended. It stops, says why, and `asimov resume`
continues, when any of these is hit:

- `--max-loops` agent runs for one project (default 40)
- `--max-hours` per build session (default 8)
- `--max-usd` total spend, planning run included (also passed to each run
  as `--max-budget-usd`)
- `--stall` runs in a row with no new commit, or that many quality gate
  failures in a row on the committed code (default 3)
- the agent writes `BLOCKED.md` saying what it needs
- someone calls a [pause](#pause)

After you approve the plan and before the first build run, Asimov checks
that the quality gate's tools for each project's stack are installed (for
Python: `ruff`, `pytest`, `pytest-cov`, and so on). Every commit goes
through the gate, so a missing tool would stop the build at its first
commit. If one is missing, Asimov names it with the install command, and
`asimov resume` continues once it is installed.

Build mode needs `build.sandbox: true` in `~/.asimov/config.yaml`, set
once, on purpose. It uses lighter defaults than interactive mode (effort
`high`), configurable under `build:`. Projects are
built one after another, because ref's saved Chrome profile can be used by
one Chrome at a time.

With ref's saved profile, an agent browses as you, signed in. In the
sandbox, sign ref in only to the sites your specs need, never email,
banking or work accounts.

Design: [docs/design/build-mode.md](docs/design/build-mode.md).

## Config

Global defaults in `~/.asimov/config.yaml` (created on first run):

```yaml
launch:
  default_ai: claude

  claude:
    model: opus
    args:
      - --dangerously-skip-permissions
    env:
      CLAUDE_CODE_EFFORT_LEVEL: "max"
      CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS: "1"

  gemini:
    args:
      - --approval-mode=yolo

  codex:
    args:
      - --full-auto
```

Change any setting with `asimov config set <key> <value>` (keys use dots,
values are YAML, so `true`, `3` and `[--a, --b]` keep their type); add
`--project` to write `.asimov/launch.yaml` instead. `asimov config get`
prints the file or one value; `asimov config unset` removes a key;
`asimov config path` prints where the config file is.

Per-project overrides go in `.asimov/launch.yaml`, same format. For each
setting (`model`, `args`, `env`), a project value replaces the global one
entirely; lists and maps are not merged.

### Why these defaults

Everything is set for maximum autonomy and maximum reasoning, because that
is the point of the tool:

- `--dangerously-skip-permissions` -- no tool-approval prompts ([docs][cc-perms])
- `CLAUDE_CODE_EFFORT_LEVEL: max` -- deepest reasoning ([docs][cc-settings])
- `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS: 1` -- multi-agent coordination;
  experimental, interactive sessions only, and it uses many more tokens
  ([docs][cc-teams])
- `--approval-mode=yolo` -- Gemini CLI auto-approves all actions ([docs][gem-cli])
- `--full-auto` -- Codex CLI autonomous mode ([docs][codex-cli])

The cost is real: the largest model at maximum effort is the most
expensive way to run. And again: an agent with these flags can run any
command your user can. Sandbox only.

## Protocols

| Protocol | Purpose |
| -------- | ------- |
| `freshness.json` | Prefer `ref fetch` for web pages when [ref][ref] is installed |
| `sycophancy.json` | Accuracy over comfort |
| `sprint.json` | Status `autonomous`: work until deliverables are done, or a pause |
| `coding-standards.json` | Readable code, tests as docs, zero warnings |

After `asimov update`, run `asimov migrate` in each project to bring its
protocol files up to date. A file that is an older version Asimov shipped
is replaced. A file you edited is kept, and migrate shows how it differs
from the shipped one so you can merge by hand.

## Quality gate

The pre-commit hook detects the project language by marker file. For
Node, coverage is only enforced if your test config sets a 100% threshold.

It checks the staged snapshot, what the commit will contain, not your
working tree: it copies the staged files to a temporary folder and runs
every check there, so a commit cannot pass because of files you have not
staged. Your working tree is never touched. Installed dependencies
(`node_modules`, `.venv`, `venv`, `.dart_tool`) are linked in from the
working tree, and Rust builds reuse its `target/`. Anything else a check
needs, such as a git-ignored `.env` file, has to be staged or the check
fails. Run outside a git repository, the hook checks the current folder.

| Language | Format | Lint | Coverage |
| -------- | ------ | ---- | -------- |
| Rust | `cargo fmt` | `clippy --pedantic` | `llvm-cov` 100% |
| Python | `ruff format` | project config, else `ALL` | `pytest-cov` 100% |
| Node | `prettier` | `eslint --max-warnings=0` | `npm test` |
| Go | `gofumpt` | `golangci-lint` | `go-test-coverage` 100% |
| Flutter | `dart format` | `dart analyze` | `flutter test` 100% |

When `markdownlint-cli2` is installed, the hook also lints every Markdown
file in the project, and a lint error fails the commit.

The hook carries a notice telling AI agents not to bypass it. If checks
fail, the agent has to fix the code. In interactive mode that notice is all
that stops an agent from committing with `--no-verify`; build mode re-runs
the gate itself before a milestone counts. The hook lives in `.git/hooks/`, so
run `asimov init` or `asimov migrate` in each clone, and `asimov migrate`
after `asimov update` to refresh it. `asimov migrate` never replaces a
pre-commit hook that Asimov did not write.

## Development

```bash
make lint    # shellcheck on all shell scripts
make test    # bats test suite
```

Releases are automatic: when `ASIMOV_VERSION` in `bin/asimov` changes on
`main` and CI passes, CI tags `vX.Y.Z` and publishes a release with
`SHA256SUMS` and the CHANGELOG notes.

Not related to Reflection AI's Asimov or other projects with the same name.

## License

[MIT](LICENSE)

[ref]: https://github.com/mollendorff-ai/ref
[cc-perms]: https://code.claude.com/docs/en/permissions
[cc-settings]: https://code.claude.com/docs/en/model-config
[cc-teams]: https://code.claude.com/docs/en/agent-teams
[gem-cli]: https://geminicli.com/docs/cli/cli-reference/
[codex-cli]: https://developers.openai.com/codex/cli/reference/
