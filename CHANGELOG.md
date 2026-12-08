# Auker Dev changelog

Release notes for published Auker Dev versions, newest first.

<!-- Release maintainers: this is the canonical, public-safe changelog. Add a
published version as "## vX.Y.Z — YYYY-MM-DD", followed by Added, Improved,
Fixed, or Breaking changes sections where applicable. Do not list unreleased
work as shipped. The release sync copies this file to reasonaryai/auker-dev, where
the documentation website reads it. Dates are GitHub publication dates in UTC.
This changelog starts at v1.0.0, the first public release. The v1.0.0 heading
says "Unreleased" until its tag is published: replace that word with the
publication date when the release goes out. -->

## v1.0.2 — 2026-12-08

### Fixed

- **Counts read correctly for one.** A count followed by a word now reads singular when it is exactly one, everywhere Auker Dev shows one. A one-line change no longer shows "Add 1 lines, Remove 1 lines", and the same goes for "Viewed 1 line", "Found 1 file", "1 background job", "1 token", "1 session", "1 turn", the "[Pasted text #1 +1 line]" placeholder, the hidden-lines notices, the sidebar counts, the permission and rewind dialogs, and the messages printed by `auker doctor`, `auker trust` and the other commands. The "(s)" hedges in those messages are gone too.
- **Glob and list rows count entries, and written files count their last line.** A Glob or List row counted the scope and coverage notes the tool prints before its results ("Found 3 files" for one file), and a written file whose last line had no closing newline read "Add 0 lines". Both now show the real count.
- **Thinking no longer sits outside a "Ran … commands" line.** Thinking that came right after a group of read, search or shell calls was shown as its own "Thought · N lines" line before the next edit or answer. It is now part of that group and shows when you open it; thinking that is still streaming keeps its own live line until it finishes.

## v1.0.1 — 2026-12-07

### Added

- **`auker uninstall` removes Auker Dev completely.** It lists everything first and asks before removing: the `auker` program, your settings, sign-in and saved keys (including the ones in the macOS Keychain or Linux Secret Service), caches, and the search tool and browser runtime it downloaded; on Windows it also takes the install folder off your PATH. `auker uninstall --dry-run` only shows the list, `--force` skips the question. Folders named `.auker` inside your projects are left alone. `auker --help` now lists the command, and `auker -help` shows the help instead of an error.

### Improved

- **A clearer page after you sign in.** The browser page that opens when `auker login` finishes now reads "Successfully signed in" with "Your Auker Dev account is connected." and a "Continue to Reasonary AI" button, in a larger, bolder layout.

### Fixed

- **No stray `^[]11;rgb:…` after you cancel.** Auker Dev asks the terminal for its background colour to pick the light or dark theme. It asked before the sign-in screen, and a terminal that answered slowly (over SSH, or while busy) had its answer left unread, so it showed up as text under the login screen or on your command line after you pressed ctrl+c. It now asks only once the main screen is about to open, and waits for the answer to finish.
- **Reasoning no longer pops out of a combined run.** When the model thinks right before an answer that follows a "Running N shell commands" group, that reasoning is drawn inside the group instead of as a separate block between the group and the answer.
- **More room above the "Waiting…" rows.** One empty row now separates the chat from the background status rows under it, so they no longer sit tight against the last message.
- **Equal margins left and right.** Without the side panel, the chat, the header and the prompt box now end one column from the right edge, the same distance as from the left, instead of four. The scrollbar sits in that right margin, the way the message bars sit in the left one.
- **The chat lines up with the prompt box.** The conversation and its header use the same left and right columns as the composer, instead of being indented differently.
- **More room above the prompt box.** The recap, and the row with "Working" or a notice such as the knowledge-graph progress, are now one empty row away from the last chat line, like the "Waiting…" rows, instead of sitting tight against it.

## v1.0.0 — 2026-12-07

First public release of Auker Dev, a terminal coding agent. The command is `auker` (`auker.exe` on Windows).

### Added

- **A coding agent in your terminal.** Auker Dev reads, edits and runs code in your project with file, search, shell, web, LSP, MCP and code-index tools. It keeps sessions per project, lets you switch models mid-session with the context preserved, and works in macOS, Linux and Windows terminals (PowerShell and WSL). Install it with `install.sh`, `install.ps1` or `install.cmd`, and keep it current with `auker update`.
- **Auto and Plan modes.** **Auto** does small work itself and splits larger work into independent slices for sub-agents. **Plan** is read-only: it explores, writes a plan and asks for your approval, and the approval chooses the permission mode the build then runs in. `Shift+Tab` and `/modes` switch between them, and `auker run --mode auto|plan` does the same headless.
- **Reasonary AI and Agentic Auker.** Sign in, create an API key at [auker.reasonary.ai/keys](https://auker.reasonary.ai/keys) and pick **Reasonary AI → Auker 1.0** in the model panel (**Alt+M**). The `auker` model runs Auker Dev's own agent loop over Chat Completions; `auker-1.0` runs the Reasonary Agent (Agentic Auker) over the Responses API, whose root agent coordinates Auto and Plan and shows its server sub-agents' activity. Auker routing (`prefer_models`, `exclude_models`) is set in **Settings → Config** once the key is verified.
- **Viettel AI and other providers.** Viettel AI ships in the catalog with `DeepSeek-V4.1-Flash-1017` (`VIETTEL_AI_API_KEY`); with a key set, its chat models, limits and prices (VND, shown in the model picker and the session details box, converted to USD for the cost total) come from the gateway. The model picker lists Reasonary AI first, Viettel AI second, then your other configured providers. The catalog of other providers and models updates from [models.dev](https://models.dev), and OpenAI-compatible, Anthropic-compatible, Amazon Bedrock, Vertex AI and local endpoints can be added as custom providers. When a provider stops mid-turn, Auker Dev asks before switching to a replacement model and continues the same turn.
- **Sub-agents.** The main agent delegates to six roles through the `agent` tool: code, debug, review, explore, verify and design. Sub-agents run asynchronously in the background, can be given their own Git worktree, and report back when they finish. The agents panel shows each one's live activity, time and tokens; open a worker to read its transcript or send it a follow-up while it runs. Up to 10 background sub-agents run at once by default (`options.max_parallel_agents`).
- **Role commands.** `/review`, `/verify`, `/debug` and `/diagram` (and `auker review`, `auker verify`, `auker debug`, `auker diagram`) start one role directly: review reads a change and reports defects, verify derives what the change owes and checks it as a user would, debug reproduces a problem and proposes a fix as a diff, and diagram draws what you describe.
- **Diagram tool and `/diagram`.** The `diagram` tool renders architecture, workflow, sequence, dataflow, lifecycle, ER, class, tree, timeline and waterfall diagrams from a spec into one self-contained, interactive HTML page that carries the Auker Dev mark. Every spec passes one quality gate (overlaps, routes that run over nodes or frames, shared ports, labels that hide a connector) with a bounded repair loop before the model sees an error.
- **Design and research skills.** Built-in skills for code, debug, design, research, review and verify load for the role that needs them. The design role works out PRDs, screens, design systems, prototypes and architecture before they are built, and the code role carries language and platform references.
- **Permission modes.** **Prompt each** asks for every action, **Accept edits** runs file edits and plain filesystem commands in the workspace, **Auto** (the default) runs ordinary work without a question and asks only when it detects a dangerous call, and **Full access** never asks. Auto's categories and the `permissions.auto` settings are in [docs/AUTO_MODE.md](docs/AUTO_MODE.md); every MCP tool call asks in Auto and Accept edits unless a rule, a hook or `trusted_mcp_servers` covers it. A permission request offers Allow, Allow for session, Full access and Deny, and a sub-agent's request opens the dialog in the main session. `permissions.block_writes_outside_working_directories` also makes the file tools refuse writes outside the workspace in every mode.
- **Folder trust.** A folder's own config can declare MCP servers, plugins, hooks, custom LSP commands, provider endpoints and pre-approved tools. None of them run until you approve them: the first time you open such a folder Auker Dev lists each command and asks. `auker trust` and `auker untrust` change the decision and `auker doctor` shows it.
- **Background jobs.** Builds, servers and watches run in the background while the agent continues; `wake_on_output` wakes it on a matching line. `/jobs` brings terminals, output watches and agents into one dialog, `/stop` stops the conversation's background jobs, and a finished job wakes an idle agent. `ctrl+b` moves a running command to the background.
- **Browser and terminal tools.** Agents can drive a managed browser (open, snapshot, click, type, screenshots, network, device emulation) and interactive terminals to check a running app. Managed ripgrep and the browser bundle install on request (`auker ripgrep install`, `auker browser install`), never without consent.
- **Code index.** A local knowledge graph of declarations and their call, reference, import and implementation relations covers 19 languages and is queried through `code_graph_query`. It stays off outside project folders.
- **Context management.** Old tool output is pruned and long sessions compact automatically, while the latest images, file contents and sub-agent reports stay available. The Usage tab shows durable token and cache totals, and every headless run reports usage and estimated USD cost.
- **Headless runner.** `auker run` works non-interactively for CI and scripts, with `--output-format json` JSONL output, `--reasoning` effort control (clamped to what each model supports), `--resume` and `--continue`, and a client/server mode. `auker session`, `auker queue`, `auker worktree`, `auker projects`, `auker models` and `auker login` manage the rest from the command line.
- **Extensibility.** MCP servers (`http`, `stdio`, `sse`), plugins, hooks (`PreToolUse`, `PostToolUse` and `Stop`), custom commands, agent skills, LSP servers, context files (`AUKER.md`) and an ignore file (`.aukerignore`).
- **Signed updates.** Releases carry SHA-256 checksums signed with a release key; the installers and `auker update` verify the signature before replacing anything. Updates apply while Auker Dev is open (restart to use the new version), downloads retry, and development builds never update themselves. **Automatic updates** can be turned off in `/settings`.

### Improved

- **Chat that stays readable.** Consecutive tool calls fold into expandable run summaries, named worker reports render as markdown, an unread-messages divider and a jump pill track what you have not seen, and the composer shows staged hints. While the agent works, Enter sends your message into the running turn after the current tool step and Tab queues it for the next one.
- **Questions and dialogs.** Question forms fit narrow terminals, `/permission` opens on pending requests, mouse clicks and hover work across dialogs, and a cancelled command reads "Canceled." instead of a failure.
- **Refusals say how to fix the call.** Tool errors name the offending value and the exact fix, a missing file suggests the same name with another extension, and a failed edit shows the closest lines of the file.
- **Recoverable provider failures.** Rate limits, overloads, server errors and timeouts back off and retry inside the step; permanent errors surface at once.

### Privacy

- Error reports to Auker Dev stay off unless `options.enable_error_reports` is set, and there is no third-party usage telemetry.
