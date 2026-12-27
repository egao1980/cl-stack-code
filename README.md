# cl-stack-code

A coding agent CLI on [cl-stack](https://github.com/egao1980/cl-stack): an [`ai-agent-protocol`](https://github.com/egao1980/ai-agent-protocol) agent with the [`agent-tools`](https://github.com/egao1980/agent-tools) file and shell tools, layered settings, `AGENTS.md` discovery and permission rules.

Plan: [HARNESS-PLAN.md](https://github.com/egao1980/cl-workspace/blob/main/docs/HARNESS-PLAN.md), Track H, milestone H3. Brief: [`cl-stack-code.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/cl-stack-code.md).

Version **0.15.0** (the built binary does TLS: cl-stack-ssl 3.5.9.4; macOS: clears Mach exception ports inherited from the editor; HTTP error bodies and long-idle connections fixed: http-protocol 0.4.3, http-backend-async 0.2.28): **H3a** headless `-p`, **H3b** the interactive TUI, **H3c** sessions, **H5c-0** plan mode (explore, propose a plan document, approve it) and **H5a** preview mode, with its shell confined (**R4d-4b**), the SDK and `--rpc` (**H3d**), `--acp` (**ACP-2**), instruction files, skills and rules as a revisioned instruction set (**H3e-1**), and MCP servers (**H3e-2a**). Its contract is `cl-stack-code/tests` (and `cl-stack-code/acp/tests` for `--acp`).

```
cl-stack-code -p "fix the failing test" --output-format stream-json --permission-mode acceptEdits
```

0.22.0:
- API keys are taken out of model and MCP error texts by [redaction-protocol](https://github.com/egao1980/redaction-protocol): now also escaped ones and any 8 characters of one. The placeholder is `[REDACTED]`. `redact-secrets` is gone from the exports.
- "Interrupting…" shows from the moment Esc or Ctrl-C is handled until the turn ends (#126).

0.21.5:
- ACP file tools read and edit the editor buffer when the client provides file access (#115).
- Escape restores queued input even when the active turn finishes before cancellation reaches it (#123).

0.21.4:
- A deny rule that may apply to a call is no longer passed in silence (ai-agent-protocol 0.29.0, ai-agent-protocol#118). `bash` cannot name what `sh -c 'rm x'` runs, so with `bash(program:rm)` in `deny` that call asks, even under `"bash"` in `allow`. The question names the rule: in the dialog, in `approval_request` (`"reason"`), in the ACP request title.
- Nobody to ask: `-p` refuses the call and tells the model why. `bypassPermissions` does not approve such a call either: `-p` refuses, the TUI, the SDK, `--rpc` and `--acp` ask.
- A deny rule on a specific resource of an MCP tool (`mcp__fs__read(secret/*)`) asks on each call of the tool; it had no effect before. The plan tools report their own name.

0.21.3:
- tui-protocol 0.4.0 shows control characters as U+FFFD in `draw-text`, so `display-text` no longer replaces them (#107). It still expands tabs and drops a CR before LF, since lines are measured and wrapped before they are drawn (#116).
- Tests: `encoding-protocol` decodes the MCP loopback body (#112); the Swank test image asks for the swank backend as lisp-mcp now defaults to Slynk (#109); supervisor test state directories are deleted once, naming any Windows holder on failure (#108).

0.21.2:
- Tests: a child Lisp (pty, `--rpc`, `--acp`, the compile check) loads cl-repo's `CL_REPO_IMAGE_SETUP` file (cl-repository#527) for the registry and the fasl root; it no longer copies the output translations, which named `CL-REPO-FASL-KEY` (#118).

0.21.1:
- revision-backend-git 0.5.2 and revision-backend-jj 0.3.4: load with cl-stack-pathlib 0.20 (revision-backend-git#15, revision-backend-jj#14).
- Tests: the in-process MCP env carries `:content-type` and a Host header, which mcp-backend-streamable-http 0.6.0 checks (415 / 403 without them) (#117).

0.21.0:
- lisp-mcp 0.12.0. Session resources are renamed: `python:eval` is now `session:python:eval`, `<language>:load:<name>` is `session:<language>:load:<name>` (lisp-mcp#48). Rewrite rules such as `repl-eval(python:eval)` to `repl-eval(session:python:eval)`. A Lisp scan resource such as `lisp:calls x:eval` can no longer match a session rule.
- `repl-connect` to a Python, PowerShell or Node.js session is `image:<backend>:<host>:<port>` (or `image:<backend>:<url>`), so plan, preview, observe mode and a deny rule on `bash` refuse it like a spawn (lisp-mcp#47).
- The banner, the status line and the init event read the session's language, implementation, version and context from `lisp-tools-connection-info` (lisp-mcp#46) instead of the first line of the spawn result.

0.20.1:
- Stack calls in place of private copies (#24): RFC 3339 times from datetime-protocol, the unit owner filter uses ai-agent-protocol's linear `glob-match-p` (the old matcher was exponential on `a*a*a*…b`), plan files' execute bits through `cl-stack-pathlib:fs-chmod` (no `chmod` process), and `<instructions path>` / `<file path>` attributes are escaped with `xml-protocol:xml-escape`.
- lisp-mcp 0.9.0: the lisp tools are made with `:tools :all`, so an image offers its tools again (lisp-mcp#21 made `()` mean none).

0.20.0:
- SDK: `client-control-unit` takes `:callback (lambda (result error))`; the action then runs on a worker and the result comes back on the loop thread. Inside a callback (the loop thread) `:callback` is required, so a stop never stalls other sessions' events (#17).
- TUI: tabs and other control characters in tool output no longer leave stale characters at the right edge (`display-text`, #56). The `@` file list is read off the UI thread, so a big working directory no longer delays the first frame (#51).
- Plan dialog: a terminal `$EDITOR` (vim, nano, `emacs -nw`, …) is not started, since the TUI cannot hand over the terminal yet. Edit `plan.md` in another window and choose Edit again, or set `VISUAL` to a GUI editor that waits (`code --wait`) (#63).

- `-p` with a prompt (or stdin); `--output-format text | json | stream-json`; `--model provider:model` (`anthropic`, `openai`, and in-process `llama-cpp` / `vllm-cpp`, below; the default, a bare `anthropic`, is the provider's default model: `claude-opus-5-5` since 0.18.3, or `ANTHROPIC_MODEL`); `--max-turns`; `--cwd`; `--allowed-tools` / `--disallowed-tools` rules such as `bash(git *)` and `edit(src/*)`; `--permission-mode default | acceptEdits | bypassPermissions | plan | preview`; `--append-system-prompt`; `--model-param KEY=VALUE` (repeatable) and the `modelParams` settings object for sampling parameters (`temperature`, `top_p`, `top_k`, `min_p`, `chat_template_kwargs`, …) sent on every model call.
- Settings: `~/.config/cl-stack-code/settings.json`, `.cl-stack-code/settings.json`, `.cl-stack-code/settings.local.json`, then the flags. Deny beats ask beats allow across all of them.
- Instructions: a user-level `AGENTS.md`, then `AGENTS.md` (or `CLAUDE.md`) from the git root down to the working directory; files below it are picked up as tools reach them.
- Headless: anything that would need approval is refused with a tool result that says which flag allows it and which forms the project allows for that tool (0.18.2). A repeat of a refused call is told it will be refused again, and 8 refused calls in a row stop the run: result subtype `"error_repeated_refusals"`, exit 1 (#84). Shell rules: `bash(cd:DIR)` alone decides a `cd DIR`, so `"bash(cd:.)"` plus `"bash(cl-repo test *)"` allows `cd <project root> && cl-repo test …` (#85).
- Plan mode (H5c-0, 0.15.0): `--permission-mode plan` (or `--propose-only`) explores and proposes. File tools read a throwaway copy of the project, exploratory shell commands run confined in it, edits are refused (a policy-protocol policy, `plan-mode-tools`) except under `.plan-scratch/`, `ask_user` asks the user (the TUI only), and `propose_plan` writes `plan.md` outside the project (`<data-dir>/plan-docs/<key>/<id>/`, with `revisions/N.md`) and ends the run. Nothing reaches the project. Then `-p --resume ID --approve-plan` runs it in the project (acceptEdits unless `--permission-mode` says otherwise; `--permission-mode preview --apply` runs it in a preview first); since 0.16.5 the shell commands the approved plan's "Test plan" quotes (code spans and code-block lines, exactly as written, none with a glob character) may run in that run, which cannot ask: stderr lists them, and any other command still asks and is refused with an `update_plan` checklist and prints the plan next to the diff; `--permission-mode plan "…"` on the same session revises it (revision 2, the prompt as feedback); `--reject-plan`; `--save-plan` writes it to `docs/plans/` (`planSaveDirectory`). The user may edit `plan.md` before approving: the edit becomes a revision. `planTemplate` `"default"` (Goal, Steps, …) or `"spec"` (Requirements, Design, Tasks). The TUI shows the plan dialog (approve: accept edits / ask before edits / in preview; edit in `$EDITOR`; revise; reject; save), the checklist and a result dialog (keep / rewind the files / save); the SDK and `--rpc` have `plan/approve`, `plan/reject`, `plan/revise`, `plan/get`, `plan/update`, `plan/save`. Approving a plan whose execution has started, running or done, is refused (`plan-document-state-error`, RPC -32031; 0.16.4); a plan approved without running it (`:execute nil`, ACP `session/set_mode`) is run by the next approve.
- Migration (0.15.0): `"permissionMode": "plan"` and `--permission-mode plan` now mean the new plan mode; the first plan run on a data directory says so once (stderr in `-p`, a notice in the TUI). The 0.4–0.14 behaviour is **preview mode**; sessions recorded by those versions read back as preview mode, so `--resume OLD --apply` keeps working. stream-json `"preview"` events (`preview_id`) and the result's `"preview"` replace H5a's `"plan"` ones; `--plan-area` is a deprecated alias of `--preview-area`; RPC `preview/apply` and `preview/reject` (0.15.x let `plan/approve` and `plan/reject` act on an open preview, with a `"deprecated"` note; since 0.17.0 they act on plan documents only, and a session with just a preview answers -32030).
- Preview mode (H5a): `--permission-mode preview` runs edits and shell commands in a copy of the project (a linked git worktree, or a folder copy), prints the projected diff, and applies it only on approval (`--apply`, or later `--resume ID --apply`; `--on-drift rebase | overwrite` when the project changed meanwhile). The shell (`bash`, `job_input`) runs in the area without asking (ask and deny rules still apply); since 0.10.0 (R4d-4b) it is confined to it — see below.
- Preview and plan mode sandbox (R4d-4b): every `bash` / `job_input` command runs under the OS sandbox — **Seatbelt** (`sandbox-exec`) on macOS, **Landlock** on Linux. Writable: the area, the plan's scratch directory and `sandbox.extraWritable`; reads are open except the default credential locations; the environment is scrubbed, `/tmp` is private, and the network is off. A blocked command's result carries a `[sandbox: …]` note. When no sandbox can be used (no backend, as on Windows for now, or the probe's canary fails), plan mode never runs the shell unconfined silently: it prints `cl-stack-code: preview ID: no sandbox (REASON); bash and job_input ask before each command` to stderr and falls back to asking before each call (headless `-p` refuses those asks). A command the sandbox refuses mid-session gets the same notice and the fallback from the next turn.
  - `--allow-network` (plan and preview mode only) lets the confined shell reach the network; it is `sandbox.network: "allow"` in the flag layer.
  - Settings, read from the user file and the flags only (a project's own files cannot widen its sandbox): `"sandbox": {"network": "none" | "allow", "extraWritable": ["/abs/dir", "~/cache"], "failIfUnavailable": false}`. With `failIfUnavailable: true` a plan that cannot be confined is refused (`-p` exits 1 before the model is called), and a mid-session refusal denies `bash` / `job_input` from the next turn instead of asking.
  - stream-json: the preview `opened` / `reopened` event (and a plan document's `opened` event) carries `"sandbox": {"status": "confined" | "unavailable" | "refused", "backend", "network", "writable", "reason"}`.

## Live sessions (`session`, 0.19.0)

```
cl-stack-code --session spawn              # an SBCL image (Swank)
cl-stack-code --session python             # a Python session
cl-stack-code --lisp-image attach:4005     # the old flag name still works
```

The agent can work in a live process next to the file and shell tools: a Lisp image, or since 0.19.0 a Python, Node.js, shell or PowerShell session. The tools are [lisp-mcp](https://github.com/egao1980/lisp-mcp)'s (`repl-eval`, `debug-backtrace`, `inspect`, …) over [repl-protocol](https://github.com/egao1980/repl-protocol).

Settings:

```json
{"session": {"image": "spawn", "backend": "python", "command": "uv run python"}}
```

| Key | Values | Meaning |
|---|---|---|
| `image` | `"off"` (default), `"spawn"`, `"attach:[HOST:]PORT"` | start a session, or attach to a running Swank / Slynk server |
| `backend` | `"swank"` (default), `"slynk"`, `"python"`, `"node"`, `"shell"`, `"powershell"` | what runs in it |
| `program` | `"bash"` (default), `"zsh"`, `"sh"`, a path | backend `shell` only |
| `command` | a program and its first arguments | the interpreter, for every backend but `shell` |
| `observe` | `true` / `false` | with `attach:`, the tools only look at a Lisp image (`--lisp-observe`) |
| `onDebugger` | `"turn"` (default), `"notice"` | interactive mode: what an event from the session does while no turn runs |

- `session` is the name of the object since 0.19.0. `lispImage` is its old name and still works, with the same keys. One settings file with both is an error. Across files and flags they are one object, merged key by key.
- `--session VALUE` takes `spawn`, `attach:[HOST:]PORT`, `off`, or a backend name (`--session python` spawns a Python session). `--lisp-image` takes the first three. Give one of the two flags.
- `program` and `command` are read from the user settings file only. A repository's own settings files cannot choose the program that starts.
- The connection name is `image`. The banner, the status line and the stream-json init event (`"session": {"backend", "language", "implementation", "version", "context", …}`) show what the session said about itself. `"lisp_image"` stays in the init event for a Lisp image.

### Sessions that are not Lisp

```
cl-stack-code -p "why does parse() fail on empty input?" --session python \
  --allowed-tools "repl-eval(session:python:eval)"
```

Here the agent can import the project's module, call `parse("")`, stop at the error and read the backtrace and the locals with the debug tools.

- Needs the program on `PATH`: `python3` 3.9+, `node`, `bash` / `zsh` / `sh`, `pwsh` (or Windows PowerShell 5.1).
- The backend systems (`repl-backend-python`, `repl-backend-shell`, `repl-backend-cdp`, `repl-backend-powershell`) come with an OCI install of `cl-stack-code`. They load the first time a session asks for them.
- These sessions spawn only. `attach:` and `observe` are for Swank and Slynk. The agent can attach to a running helper with `repl-connect`, which asks.
- Python, Node.js and PowerShell 7 stop at an error like a Lisp image does. A shell has no debugger: the value of `repl-eval` is the exit status.

Security notes. Please read them before you allow anything:

- Code sent to such a session runs in its own process with your rights. It is as powerful as the `bash` tool, and the sandbox that confines `bash` in plan and preview mode does not cover it.
- With no rule, every call that runs code asks first (`repl-eval`, `debug-eval-in-frame`, `inspect` with code, `repl-load-system`, `repl-compile`, `repl-trace`). Headless `-p` cannot ask, so it refuses the call. Over the SDK, `--rpc` and `--acp` the ask is an approval request.
- Rules use the tool name and the resource, as for every tool:
  - `"repl-eval(session:python:eval)"` allows Python code; `"*(session:shell:eval)"` in `deny` refuses shell code from every tool
  - the resources are `session:python:eval`, `session:javascript:eval`, `session:shell:eval`, `session:powershell:eval`, `session:<language>:load:<name>` for `repl-load-system`, `image:spawn:<backend>` for `repl-spawn`, and `image:<backend>:<host>:<port>` (or `image:<backend>:<url>`) for `repl-connect` to such a session; a Swank or Slynk attach is `image:<host>:<port>`
  - `"repl-eval"` alone allows code on every session, Lisp or other
- `bypassPermissions` approves these calls, as it approves `bash` (not a call that a deny rule may apply to, 0.21.4).
- Plan mode and preview mode refuse a session that is not Lisp: the run does not start (exit 2). If you switch to one of them later in the interactive mode, the session tools are not offered there; the SDK, `--rpc` and `--acp` refuse the switch.
- A deny rule on the whole `bash` tool (`"bash"`) also denies code, loads and spawns on these sessions, in every mode, and such a session does not start. A rule on some commands (`"bash(rm *)"`) does not reach session code: the code is not a command line that the rule could match. It still asks unless you allow it.
- The agent can start a session itself with `repl-spawn` when any session is on. The same rules apply to it.
- The look-up tools (`repl-describe`, `repl-documentation`, `repl-arglist`, `repl-apropos`, `repl-complete`, `repl-find-definitions`) never ask. On a Lisp image they only read. On other runtimes some of them can run code the session already holds: a Python property or `__repr__`, a JavaScript getter, a shell `DEBUG` trap, a PowerShell script property. The table is in the [lisp-mcp README](https://github.com/egao1980/lisp-mcp#sessions-that-are-not-lisp-080). They never run code given in the call.
- Decisions about these sessions come from a `policy-protocol` policy, `session-code` (`src/lisp-image.lisp`).

## In-process models (`llama-cpp:`, `vllm-cpp:`, 0.18.0)

```
cl-stack-code -p "the tests fail, find and fix the bug" --model llama-cpp:~/Models/model.gguf
cl-stack-code -p "…" --model vllm-cpp:/models/Qwen3-4B      # a safetensors directory or a GGUF
```

Two providers run the model inside the cl-stack-code process, over native libraries: `llama-cpp` ([llm-backend-llama-cpp](https://github.com/egao1980/llm-backend-llama-cpp), a GGUF on llama.cpp; Metal on macOS, CUDA / Vulkan on Linux and Windows) and `vllm-cpp` ([llm-backend-vllm-cpp](https://github.com/egao1980/llm-backend-vllm-cpp), vllm.cpp; CUDA on linux/amd64, Metal `auto` on macOS). The designator's model is the path; bare `llama-cpp` / `vllm-cpp` take `LLAMA_MODEL_PATH` / `VLLM_MODEL_PATH`. `~/` is expanded.

Each lives in its own system, `cl-stack-code/llama-cpp` and `cl-stack-code/vllm-cpp`, that registers the provider when it loads. The core loads it the first time a designator names the provider, as `--acp` loads `cl-stack-code/acp`. The core never depends on them: their native libraries load at ASDF load (llama.cpp's are required, and its linux/amd64 overlay is a 1.7 GB CUDA layer), so a binary or an install without them never touches a native library. They are not install roots of the core either; install one with `(cl-repo:ensure-system-dependencies "cl-stack-code" :with '("cl-stack-code/llama-cpp") :also-tests nil)`. Without it, the model designator fails with a message that says so (exit 2).

The loaded model is shared in the process: one backend per model and load parameters, used by the session, its subagents and compaction; the backends serialize their calls.

Load parameters come from the environment (the process, or settings `"env"`):

| Variable | Provider | Meaning |
|---|---|---|
| `LLAMA_CPP_N_CTX` | llama-cpp | context size (default 32768) |
| `LLAMA_CPP_CHAT_TEMPLATE` | llama-cpp | `auto` (default: the GGUF's own template), `gguf`, `chatml`, `llama3`, `plain`, `none` |
| `VLLM_DEVICE` | vllm-cpp | `auto`, `cpu`, `cuda` (default: `vllm-cpp:default-device`) |
| `VLLM_MAX_MODEL_LEN` | vllm-cpp | context length (default: what the KV pool holds) |
| `VLLM_NUM_BLOCKS`, `VLLM_KV_CACHE_MEMORY` | vllm-cpp | the KV pool: blocks, or bytes (`2G`). Without one it is 256 blocks, about 8k tokens (Qwen3) or 4k (Qwen3.5): set one for a coding agent |
| `VLLM_TOOL_PARSER`, `VLLM_REASONING_PARSER` | vllm-cpp | vllm.cpp's parsers (default: detected from the template) |
| `VLLM_PREFIX_CACHING` | vllm-cpp | `on` (default), `off`, `default` |

Per-call parameters are `modelParams` / `--model-param` as for the HTTP providers: `temperature`, `max_tokens`, `chat_template_kwargs` (`{"enable_thinking": false}`); vllm-cpp also `top_p`, `top_k`, `min_p` and anything else vllm.cpp's request takes. llama-cpp samples greedily or with a temperature only.

Tool calls: vllm.cpp parses the model's own format and streams OpenAI `tool_calls`, several in one reply. Since 0.18.4 the provider needs vllm-cpp 0.2.4: with older overlays a Qwen turn could not stop after its call and repeated it until `max_tokens`. llama.cpp has no tool API: the backend constrains each reply by a grammar to one `{name, arguments}` (each tool's own parameters schema) or `{content}`, so one tool call per reply. With thinking on (a template that opens `<think>`), the model reasons before the grammar applies.

In the interactive mode (0.18.5) native stderr goes to `<data>/logs/native-stderr.log` while the TUI owns the terminal: llama.cpp / ggml Metal logs (and children that inherit stderr) no longer draw over it (#92). After the TUI exits, one line names the log when anything went there. The log is appended to and started afresh past 1 MB. SBCL on Unix; elsewhere stderr is left as it is.

## Agent Client Protocol (`--acp`, ACP-2)

```
cl-stack-code --acp [--cwd DIR] [--model M] [--permission-mode MODE] …
```

Serves cl-stack-code as an [Agent Client Protocol](https://agentclientprotocol.com) agent on stdin / stdout, as editors launch one (Zed, JetBrains, Emacs agent-shell). Only JSON-RPC goes to stdout. The server is the system `cl-stack-code/acp` (an adapter over the SDK on `acp-protocol` and `acp-backend-stdio`); the core does not depend on it and loads it only when `--acp` is given (or build `bin/cl-stack-code-acp` from it). Its dependencies are install roots of the core's package, so an OCI install of `cl-stack-code` brings them; when one is missing, `--acp` says which and how to install it (exit 2) (#38). On macOS the binary first clears the Mach exception ports it inherits for the traps SBCL handles as signals: Zed passes its crash reporter's port to the agents it launches, and an SBCL image that inherits it spins on its first trap.

- Sessions: `session/new`, `session/load` (the record replayed as updates, then the conversation goes on), `session/list`, `session/close`; the ACP session id is the cl-stack-code session id. A session is written to disk with its first turn, so `session/load` of an id the agent handed out that has no record yet (a thread an editor restores after a restart) opens it again, empty, under that id (#44).
- Requests a client writes after `initialize` without waiting for its answer are handled after it (#45).
- Modes are the permission modes (`default`, `acceptEdits`, `bypassPermissions`, `plan`), switched with `session/set_mode` from the next turn.
- Turns stream message and thought chunks (the SDK's `text_delta` and `thinking_delta` events), tool calls with their kind, locations and whole-file diffs, tool results, and plan-mode plans. Approvals are `session/request_permission` with allow once / always (saved to `settings.local.json`) and reject once / all; `session/cancel` interrupts the turn (and a running bash).
- Prompts: text, `resource_link` to project files (attached as mentions) and embedded text resources; no images or audio.
- When the client advertises them, file reads and writes go through `fs/read_text_file` / `fs/write_text_file` (the editor's buffers) and `bash` runs in the client's terminal (`terminal/*`).
- What the session found shows as a finished read tool call "Context: …" before the first turn: its instruction files, skills and rules (path-scoped ones marked "on demand"). A rule or nested `AGENTS.md` loaded later shows as "Rule loaded: …" / "Instructions loaded: …", and a Lisp image event (the debugger entered, a job done) as a message line (#41).
- `mcpServers` from the editor connect as the session's MCP servers (scope `sdk`, trusted; stdio and HTTP, `mcpCapabilities.http: true`; legacy SSE is reported unsupported) (#40).

## License

MIT — see [LICENSE](LICENSE).
