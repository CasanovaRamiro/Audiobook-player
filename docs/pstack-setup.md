# Pstack setup

Installed on 2026-12-10 from Michael Denyer's community port. The folder was empty, without Git or existing instructions.

- Release: [v0.9.185](https://github.com/michael-denyer/pstack-claude/releases/tag/v0.9.185), published 2026-12-10.
- Commit: `9f54600a9446925935fd23ce4454272769a2b9d2`.
- Runtime inspected: Codex CLI `0.163.0`, Node `v22.23.5`.
- Installed plugin: `~/.codex/plugins/cache/pstack-claude/pstack/0.9.185`.
- Marketplace snapshot: `~/.codex/.tmp/marketplaces/pstack-claude`.

## Install or reproduce

Review the release's README, Codex manifests, `installer/lib/harnesses.mjs`, Codex mapping, setup skill, dependency reference, and hook scripts before installation. The native commands below are the Codex recipe used by `open-pstack --only codex`. The installer package has no runtime dependencies. No npm installer or other agent runtime was installed.

```sh
codex plugin marketplace add michael-denyer/pstack-claude --ref v0.9.185 --json
codex plugin add pstack@pstack-claude --json
```

The complete plugin is installed without file edits, including skills, scripts, agents, assets, hooks, references, and licenses. Do not copy isolated SKILL.md files or add duplicate links under `~/.agents/skills`.

## Configuration and dependencies

`AGENTS.md` contains all role rows and an explicit `high` effort default. This follows `setup-pstack` with one project-scoping adaptation: model rows live in project `AGENTS.md` instead of global `~/.codex/AGENTS.md`. The global sheet is `~/.codex/pstack-models.md`, as required by the Codex runtime mapping. The hook reads its `session hook: on` line. Model rows load from project instructions, not from the hook. These choices do not change the primary chat's model.

Only model identifiers advertised by this session are configured. No Claude models, external model providers, or invented Codex agent types are configured. Multi-model review has reduced diversity. Cross-family judging can remain unavailable. Four slots allow the parent and three children. Model and effort overrides require a fresh-context child. Recheck capabilities in new sessions.

Shell tools, Git, Node, Python, jq, pnpm, and GitHub CLI were found. Planning and Markdown workflows require no extra packages. GitHub CLI authentication was later confirmed for the repository setup push. Bun and the bundled PR-watcher packages are deferred until PR monitoring or shipping is needed. Formal verifiers, hosting CLIs, and optional integrations remain deferred. Swift and SwiftUI were subsequently approved in `docs/implementation-plan.md`.

The setup session exposes no `update_plan` tool. Use Pstack's Markdown checklist fallback for workflow execution when that remains true. Native computer use was subsequently exercised through Device Hub for the simulator journey documented in `docs/verification.md`. Recheck tool availability in each session.

## Repeat installation checks

```sh
codex plugin list --marketplace pstack-claude --json
git -C ~/.codex/.tmp/marketplaces/pstack-claude rev-parse HEAD
git -C ~/.codex/.tmp/marketplaces/pstack-claude describe --tags --exact-match
diff -qr ~/.codex/.tmp/marketplaces/pstack-claude/plugins/pstack ~/.codex/plugins/cache/pstack-claude/pstack/0.9.185
sh ~/.codex/plugins/cache/pstack-claude/pstack/0.9.185/skills/setup-pstack/scripts/check-sheet.sh ~/.codex/pstack-models.md
```

Expected results are installed and enabled version `0.9.185`, the commit and tag above, no distribution differences, and `sheet ok`. Sheet validation checks syntax and role coverage. It does not prove model dispatch or account access.

Observed during installation: all five checks above passed. All 69 skill files had `name` and `description` metadata. The required `poteto-mode`, `setup-pstack`, `architect`, `arena`, and `interrogate` files exist. Running the routing script directly exited successfully and emitted the expected Pstack instruction. The playbook checker reported that neither project nor user playbooks exist. These were installation and script checks only. Later discovery, startup-delivery observations, and workflow results are recorded below.

## Native discovery and workflow test procedure

This is the original onboarding procedure. It has since been exercised as recorded under **Workflow test result, 2026-12-10**. Do not restart product discovery or request initial stack approval again when resuming this project. Read `docs/handoff.md` for the current checkpoint.

Installation checks alone do not establish native skill discovery. The initial chat catalog contained no Pstack entries. The later catalog update exposed Pstack's namespaced skills, including `poteto-mode` and `setup-pstack`. Reading installed files directly does not prove discovery. A direct shell invocation of the hook does not prove Codex trusted or delivered it.

1. Start a new Codex CLI session in this directory with `codex`, or restart the desktop app and open a new chat in this project.
2. In the CLI, enter `/skills` and confirm Pstack's `poteto-mode` and `setup-pstack`. Typing `$poteto-mode` should offer the namespaced `$pstack:poteto-mode` entry.
3. Enter `/hooks`. Review and trust Pstack's SessionStart hook. It runs `hooks/session-start.sh codex`, which reads the model sheet and emits the bundled routing instruction. Restart the session after trust so startup delivery can be checked.
4. For a fresh installation, run the onboarding prompt below. Verify skill loading, a read-only investigation, and an actual delegated result separately. Record which model ran. Do not treat a registry entry as a workflow test. The prompt describes the original pre-implementation checkpoint.

Continuation prompt:

```text
Continue Pstack onboarding in /Users/ramirocasanova/code/personal/Audiobook-player. Read AGENTS.md, docs/pstack-setup.md, and docs/project-brief.md. Confirm native discovery of $pstack:poteto-mode and setup-pstack, and report hook trust and startup delivery separately. Use poteto-mode's Investigation playbook for a read-only explanation of the project's approval and verification rules. Run one fresh-context read-only delegate using the configured swarm model to verify those rules. Do not write application files. Distinguish installation checks, discovery, hook delivery, and actual workflow/delegation results. Then resume product discovery from the brief and the user's latest answers. Ask only unanswered product questions. Require explicit approval of the initial stack and plan before application creation.
```

## Update procedure

Choose a specific published release and inspect its changes, manifests, scripts, and dependency changes first. Keep customizations in project files. Record the old and new tag and commit. With other Pstack sessions closed, remove only the `pstack-claude` marketplace registration and register it again with `--ref NEW_TAG`, then run `codex plugin add pstack@pstack-claude --json`. Check the CLI's help again before updating. If it retains the old installed version, use `codex plugin remove pstack@pstack-claude` and reinstall from the newly pinned marketplace. Never edit the plugin cache. Repeat the installation checks with the new version, restart, recheck discovery and hook trust, and run the workflow test. Update this document with actual results. Keep the old pin available for rollback. A marketplace refresh alone is not evidence that the plugin upgraded.

## Workflow test result, 2026-12-10

Passed an explicitly invoked `poteto-mode` Investigation workflow about this project's approval and verification rules. Used the Markdown checklist fallback in `.audit/pstack-validation.todo.md` because this session has no `update_plan` tool.

Dispatched `/root/pstack_workflow_test` with `fork_turns: "none"`, model `gpt-6.2-sol`, and `reasoning_effort: "low"`. The model comes from the configured `swarm workers` row. Routine effort was lowered from `high` under poteto-mode's effort policy. The fresh-context delegate read the installed worker rules, poteto-mode, Codex mapping, Investigation playbook, and project documents. It returned the required explanation with file citations. The parent checked its approval, first-slice, verification, and unresolved-product claims against `AGENTS.md` and `docs/project-brief.md`.

Observed passes: namespaced skills in the host catalog, explicit workflow execution, fresh-context delegation on one configured model, and correct cited output. Installation registry and model-sheet checks were repeated successfully. No application files or dependencies were created.

At the workflow-test checkpoint, trusted hook delivery, other model identifiers, multi-model panels, cross-provider review, and application verification were not established. The Pstack routing mandate was subsequently delivered in session context during resume. Persistent hook trust settings were not independently inspected. Project AGENTS.md also supplies the default workflow instruction. The test requested read-only behavior; the delegate did not have an enforced read-only sandbox. This is a workflow smoke test, not full coverage of Pstack's playbooks.
