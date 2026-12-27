(defsystem "cl-stack-code"
  :version "0.22.0"
  :description "Coding agent CLI on cl-stack: a supervisor per session (shell jobs, servers and subagents as units with capped rotated logs; a TUI process panel (/ps, Ctrl-P) to follow, search, stop, restart and feed them, the same model over --rpc units/* methods, both behind the agent's unit_control permission rules), an SDK and a JSON-RPC 2.0 server over stdio (--rpc) on one core: sessions, turns with streamed events, approvals answered by the caller, steering, interrupts, plans, checkpoints and rewinds, the same event shapes as stream-JSON; a live Lisp image for the agent (lisp-mcp/agent tools, debugger entries in other threads delivered to the agent's inbox, restarts gated by permission rules) or a Python, Node.js, shell or PowerShell session (its code asks first and follows the rules on the shell), checkpoints (every turn that changes files records a composite revision of the conversation and the files: a pathlib snapshot, a git commit on a private ref, or a jj working-copy commit) and per-part rewinds (conversation, files or both, drift-checked), plan mode (edits and shell commands in a copy of the project, the shell confined to it by a kernel sandbox: Seatbelt on macOS, Landlock on Linux, network off; asking before each command where there is none; a projected diff, approve / reject / continue, drift detection and rebase; git worktrees or folder copies), an interactive terminal mode (streamed markdown transcript, @ mentions, approval dialogs, queued follow-ups and steering), sessions kept as a revision-protocol store per conversation (--continue, --resume, /tree, /fork, /rewind, /clone, /export) and headless -p runs with text, JSON or stream-JSON output, layered settings, AGENTS.md discovery and permission rules over ai-agent-protocol and agent-tools"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on (;; 0.16.1: a tool output can end the run (propose_plan, ai-agent-protocol#51);
               ;; 0.17.0 (H3e-2b): deferred tool loading (ai-agent-protocol#44)
               ;; 0.20.1: agent:glob-match-p (one linear matcher, #24)
               (:version "ai-agent-protocol" "0.29.0")
               ;; platform.lisp: native stderr (#92)
               "cffi"
               ;; TLS in the built binary: 3.5.9.4 drops the build image's SSL_CTX on save
               (:version "cl-stack-ssl" "3.5.9.4")
               ;; 0.4.1: writes to one path serialized across concurrent tool calls (#30)
               (:version "agent-tools" "0.4.2")
               (:version "llm-protocol" "0.7.1")
               ;; 0.6.1: bare `anthropic` defaults to claude-opus-5-5, not the retired
               ;; claude-sonnet-4-20250514 (llm-protocol-anthropic#15)
               (:version "llm-protocol-anthropic" "0.6.1")
               (:version "llm-protocol-openai" "0.8.0")
               (:version "redaction-protocol" "0.1.0")
               (:version "steer-protocol" "0.4.0")
               (:version "cli-protocol" "0.2.1")
               (:version "cli-backend-clingon" "0.2.0")
               "json-protocol"
               "json-backend-jzon"
               (:version "buffer-protocol" "0.4.0")
               ;; 0.20.1: fs-chmod for plan files (#24)
               (:version "cl-stack-pathlib" "0.26.0")
               (:version "diff-protocol" "0.3.0")
               (:version "revision-protocol" "0.4.0")
               (:version "revision-backend-git" "0.5.2")
               (:version "revision-backend-jj" "0.3.4")
               ;; 0.20.1: print-rfc3339 :fraction-digits (#24)
               (:version "datetime-protocol" "0.6.0")
               ;; 0.20.1: xml-escape for prompt-tag attributes (#24)
               (:version "xml-protocol" "0.2.0")
               ;; 0.4.0: draw-text expands tabs and shows C0/DEL/C1 as U+FFFD (#107)
               (:version "tui-protocol" "0.4.0")
               "tui-protocol/widgets"
               (:version "tui-markdown" "0.2.0")
               ;; H3e-1: @import tokens (text inlines only)
               (:version "markdown-protocol" "0.1.0")
               (:version "tui-backend-tty" "0.1.1")
               ;; #56: display widths of transcript text (tabs expanded)
               (:version "terminal-protocol" "0.2.0")
               "bordeaux-threads"
               ;; H3f: summaries for compaction
               (:version "conversation-protocol" "0.4.0")
               "conversation-protocol/summary"
               "event-protocol"
               ;; 0.2.4: closing the loop does not wait for a blocked generate (#59);
               ;; the floor needs cl-repo 0.27.47+ (cl-repository#220)
               (:version "event-backend-libuv" "0.2.4")
               ;; 0.4.3 / 0.2.28: HTTP error bodies readable (http-protocol#50), long-idle
               ;; pooled connections retired, not reused (http-backend-async#75)
               ;; 0.5.0 / 0.2.36 / 0.1.2: Content-Encoding bodies (gzip, br, zstd) stream
               ;; live, so a gzip'd SSE answer arrives event by event (http-protocol#47)
               (:version "http-protocol" "0.5.0")
               (:version "http-backend-async" "0.2.36")
               (:version "http-encoding-chipz" "0.1.2")
               ;; Content-Encoding backends the async client advertises (cl-stack-code#29)
               (:version "http-encoding-zstd" "0.1.2") (:version "http-encoding-brotli" "0.1.2")
               (:version "http-encoding-snappy" "0.1.1")
               ;; H4b; 0.7.7: sha256 expected_hash (lisp-mcp#40).
               ;; 0.8.0 (#97): sessions that are not Lisp (python, node, shell,
               ;; powershell), with their own permission resources
               ;; 0.20.1: make-lisp-tools :tools :all (lisp-mcp#21)
               ;; 0.21.0: lisp-tools-connection-info; session:<language>:eval and
               ;; image:<backend>:<host>:<port> resources (lisp-mcp#46 #47 #48)
               (:version "lisp-mcp" "0.12.0")
               (:version "lisp-mcp/agent" "0.12.0")
               ;; H3d
               (:version "rpc-protocol" "0.2.0")
               (:version "rpc-protocol-json" "0.1.1")
               (:version "rpc-backend-stdio" "0.2.0")
               ;; 0.4.1 (#97): runtime-neutral sessions
               (:version "repl-protocol" "0.4.1")
               ;; 0.3.3: shell jobs do not inherit an --rpc child's stdio pipes on Windows
               ;; (egao1980/supervisor-protocol#9); 0.3.4: cmd.exe command lines verbatim
               (:version "process-backend-uiop" "0.3.4")
               ;; H8d; 0.4.1: shutdown closes finished units' logs (Windows could not
               ;; delete an open .idx, egao1980/supervisor-protocol#11); 0.5.0
               ;; (H3e-2a): channel units for stdio MCP servers (#13)
               (:version "supervisor-protocol" "0.5.0")
               (:version "supervisor-protocol/search" "0.5.0")
               (:version "process-protocol" "0.6.0")
               ;; R4d-4b: plan mode's shell runs confined (Windows: none until R4e-1)
               (:version "compute-protocol" "0.3.2")
               (:feature :darwin (:version "compute-backend-seatbelt" "0.1.1"))
               (:feature :linux (:version "compute-backend-landlock" "0.1.0"))
               ;; H3e-2a: the client side (mcp-protocol#14; 0.4.1 exports the log and
               ;; progress readers), the client's handlers on the stdio and HTTP
               ;; transports (mcp-backend-stdio#7, mcp-backend-streamable-http#9: headers,
               ;; legacy HTTP+SSE reported), the MCP tool source (ai-agent-protocol#37).
               ;; H3e-2b: mcp-protocol 0.5.0 (capabilities from the handlers, MRTR
               ;; answers reach the server's tool, mcp-protocol#17); ai-agent-protocol/mcp
               ;; 0.3.0 (the sampling handler's :model and :max-tokens)
               (:version "mcp-protocol" "0.5.0")
               (:version "mcp-backend-stdio" "0.3.0")
               (:version "mcp-backend-streamable-http" "0.4.0")
               (:version "ai-agent-protocol/mcp" "0.3.0")
               ;; #38: install roots of cl-stack-code/acp, which --acp loads at
               ;; flag time. Never loaded with the core ((:or) is false), but
               ;; cl-repo's package metadata ignores feature expressions, so an
               ;; OCI install of cl-stack-code brings them. Same versions as
               ;; cl-stack-code/acp's (tests/acp-flag-test.lisp checks).
               (:feature (:or) (:version "acp-protocol" "0.1.0"))
               (:feature (:or) (:version "acp-backend-stdio" "0.1.1"))
               ;; #97: install roots of the sessions that are not Lisp, as the two
               ;; above are for --acp. lisp-mcp loads one the first time a
               ;; session asks for its backend. Never loaded with the core.
               (:feature (:or) (:version "repl-backend-python" "0.1.2"))
               (:feature (:or) (:version "repl-backend-shell" "0.2.0"))
               (:feature (:or) (:version "repl-backend-cdp" "0.1.1"))
               (:feature (:or) (:version "repl-backend-powershell" "0.1.0"))
               ;; H5c-0: plan mode's tool policy (rules-and-logic)
               (:version "policy-protocol" "0.1.0")
               (:version "logic-backend-datalog" "0.1.0"))
  ;; H4b: --lisp-image spawn starts ros +Q run images that load swank / slynk
  ;; (install roots, as in lisp-mcp; never dependencies). #97: the backends
  ;; of the sessions that are not Lisp are install roots too.
  :properties (:cl-repo (:ci (:with ("swank" "slynk"
                                     "repl-backend-python" "repl-backend-shell"
                                     "repl-backend-cdp" "repl-backend-powershell"))))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "conditions")
               (:file "platform")
               (:file "settings")
               ;; H3e-2a
               (:file "mcp-config")
               ;; H3f
               (:file "resilience-config")
               (:file "permissions")
               (:file "instructions")
               ;; H3e-1
               (:file "imports")
               (:file "skills")
               (:file "rules")
               (:file "providers")
               ;; #80: shared by the optional in-process providers
               (:file "local-providers")
               (:file "arguments")
               (:file "tools")
               (:file "rule-store")
               (:file "mentions")
               (:file "transcript")
               (:file "sessions")
               ;; H3e-1: the instruction set's revisions
               (:file "instruction-sets")
               (:file "session-views")
               (:file "plans")
               ;; R4d-4b
               (:file "sandbox")
               (:file "checkpoints")
               ;; H5c-0
               (:file "plan-docs")
               (:file "lisp-image")
               ;; H8d
               (:file "units")
               (:file "unit-panel")
               ;; H3e-2a
               (:file "mcp")
               ;; H3f
               (:file "resilience")
               ;; H3e-2b
               (:file "mcp-requests")
               (:file "mcp-context")
               (:file "interactive")
               (:file "headless")
               (:file "program")
               ;; H3d
               (:file "client")
               (:file "rpc"))
  :build-operation "program-op"
  :build-pathname "bin/cl-stack-code"
  :entry-point "cl-stack-code:main"
  :in-order-to ((test-op (test-op "cl-stack-code/tests"))))

(defsystem "cl-stack-code/tests"
  :depends-on ("cl-stack-code"
               "cffi"
               "lisp-mcp/agent"
               "repl-protocol"
               "ai-agent-protocol"
               "agent-tools"
               "llm-protocol"
               "llm-protocol-anthropic"
               "llm-protocol-openai"
               "steer-protocol"
               "json-protocol"
               "json-backend-jzon"
               "bordeaux-threads"
               "diff-protocol"
               "revision-protocol"
               "revision-backend-git"
               "revision-backend-jj"
               "cl-stack-pathlib"
               "datetime-protocol"
               "tui-protocol"
               "tui-protocol/widgets"
               "tui-markdown"
               (:version "tui-backend-terminal" "0.1.0")
               (:version "terminal-protocol" "0.2.0")
               (:version "terminal-backend-lisp" "0.2.0")
               (:version "pty-protocol" "0.1.0")
               (:version "pty-backend-native" "0.2.1")
               ;; H3d
               "rpc-protocol"
               "rpc-backend-stdio"
               ;; H8d
               "supervisor-protocol"
               "supervisor-protocol/search"
               ;; H3f
               "conversation-protocol/summary"
               ;; R4d-4b
               "compute-protocol"
               ;; H5c-0
               "policy-protocol"
               (:feature :darwin "compute-backend-seatbelt")
               (:feature :linux "compute-backend-landlock")
               ;; H3e-2a
               "mcp-protocol"
               "mcp-backend-streamable-http"
               "http-protocol"
               "encoding-protocol"
               "rove")
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "mock-llm")
               (:file "support")
               (:module "fixtures" :components ((:static-file "rm-holders.ps1")))
               (:file "interactive-support")
               (:file "args-test")
               (:file "platform-test")
               (:file "settings-test")
               (:file "permissions-test")
               (:file "instructions-test")
               (:file "providers-test")
               (:file "cli-test")
               (:file "json-test")
               (:file "tools-test")
               ;; H3b
               (:file "core-test")
               (:file "transcript-test")
               (:file "mentions-test")
               (:file "rule-store-test")
               (:file "program-test")
               (:file "interactive-cli-test")
               ;; H3c
               (:file "session-support")
               (:file "session-store-test")
               (:file "session-view-test")
               (:file "session-cli-test")
               (:file "session-core-test")
               (:file "session-program-test")
               ;; H5a
               (:file "plan-support")
               (:file "plan-test")
               (:file "plan-cli-test")
               (:file "plan-core-test")
               (:file "plan-program-test")
               ;; H5b
               (:file "checkpoint-support")
               (:file "checkpoint-test")
               (:file "checkpoint-cli-test")
               (:file "checkpoint-core-test")
               (:file "checkpoint-program-test")
               ;; H4b
               (:file "lisp-image-support")
               (:file "lisp-image-test")
               (:file "lisp-image-cli-test")
               (:file "lisp-image-program-test")
               ;; H3d
               (:file "rpc-support")
               (:file "client-test")
               (:file "client-approval-test")
               (:file "client-plan-test")
               (:file "rpc-test")
               (:file "rpc-process-test")
               ;; #97: sessions that are not Lisp
               (:file "runtime-session-test")
               ;; ACP-2: the --acp flag (the server is cl-stack-code/acp/tests)
               (:file "acp-flag-test")
               ;; H8d
               (:file "units-support")
               (:file "units-test")
               (:file "units-core-test")
               (:file "units-program-test")
               (:file "units-client-test")
               (:file "units-rpc-test")
               ;; R4d-4b
               (:file "sandbox-support")
               (:file "sandbox-test")
               (:file "sandbox-cli-test")
               (:file "sandbox-program-test")
               (:file "sandbox-real-support" :if-feature (:or :darwin :linux))
               (:file "sandbox-seatbelt-test" :if-feature :darwin)
               (:file "sandbox-landlock-test" :if-feature :linux)
               ;; H3e-1
               (:file "h3e1-support")
               (:file "imports-test")
               (:file "skills-test")
               (:file "rules-test")
               (:file "instruction-sets-test")
               (:file "h3e1-cli-test")
               (:file "h3e1-client-test")
               ;; H3e-2a
               (:file "mcp-support")
               (:file "mcp-config-test")
               (:file "mcp-cli-test")
               (:file "mcp-client-test")
               (:file "mcp-program-test")
               (:file "mcp-iset-test")
               ;; H3f
               (:file "resilience-config-test")
               (:file "resilience-cli-test")
               (:file "resilience-test")
               ;; H5c-0
               (:file "plan-doc-support")
               (:file "plan-doc-test")
               (:file "plan-doc-cli-test")
               (:file "plan-doc-core-test")
               (:file "plan-doc-program-test")
               (:file "plan-doc-client-test")
               ;; H3e-2b
               (:file "mcp2-support")
               (:file "mcp2-config-test")
               (:file "mcp-sampling-test")
               (:file "mcp-elicitation-test")
               (:file "mcp-context-test")
               (:file "mcp2-program-test")
               ;; #67: no full WARNING on a fresh compile
               (:file "compile-test"))
  :perform (test-op (o c)
             (unless (symbol-call :rove :run c)
               (error "tests failed for ~A" (component-name c)))))

;;; #80: in-process models. Each system registers its provider with the
;;; core (REGISTER-PROVIDER) when it loads; the core loads it the first time
;;; a model designator names it (*PROVIDER-SYSTEMS*). Optional because their
;;; native libraries (llama.cpp, vllm.cpp) load at ASDF load: the core and its
;;; binary never touch them.
(defsystem "cl-stack-code/llama-cpp"
  :description "cl-stack-code's llama-cpp provider: a GGUF in-process over llm-backend-llama-cpp (--model llama-cpp:/path/model.gguf)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("cl-stack-code"
               ;; 0.4.0: max tokens, wire-name extras, per-tool grammar,
               ;; thinking, one call at a time (llm-backend-llama-cpp#16)
               (:version "llm-backend-llama-cpp" "0.4.0")
               ;; 0.2.6: a 32k context loads (n_ubatch 512, llama-cpp#41)
               (:version "llama-cpp" "0.2.6"))
  :pathname "src/local"
  :components ((:file "llama-cpp"))
  :in-order-to ((test-op (test-op "cl-stack-code/llama-cpp/tests"))))

(defsystem "cl-stack-code/llama-cpp/tests"
  :depends-on ("cl-stack-code/llama-cpp" "cl-stack-code/tests" "llm-backend-llama-cpp" "rove")
  :pathname "tests/local"
  :components ((:file "llama-cpp-test"))
  :perform (test-op (o c)
             (unless (symbol-call :rove :run c)
               (error "tests failed for ~A" (component-name c)))))

(defsystem "cl-stack-code/vllm-cpp"
  :description "cl-stack-code's vllm-cpp provider: a model in-process over llm-backend-vllm-cpp (--model vllm-cpp:/path/model)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("cl-stack-code"
               ;; 0.4.0: load options (KV pool, parsers), wire-name extras,
               ;; every tool result, stream usage, one call at a time
               (:version "llm-backend-vllm-cpp" "0.4.1")
               ;; 0.2.4: a Qwen tool-call turn stops after its call (vllm.cpp#3363)
               (:version "vllm-cpp" "0.2.4"))
  :pathname "src/local"
  :components ((:file "vllm-cpp"))
  :in-order-to ((test-op (test-op "cl-stack-code/vllm-cpp/tests"))))

(defsystem "cl-stack-code/vllm-cpp/tests"
  :depends-on ("cl-stack-code/vllm-cpp" "cl-stack-code/tests" "llm-backend-vllm-cpp" "rove")
  :pathname "tests/local"
  :components ((:file "vllm-cpp-test"))
  :perform (test-op (o c)
             (unless (symbol-call :rove :run c)
               (error "tests failed for ~A" (component-name c)))))

;;; ACP-2: an Agent Client Protocol agent over the SDK (src/client.lisp),
;;; served on stdio by cl-stack-code --acp. The core never depends on it: it
;;; sets CL-STACK-CODE:*ACP-SERVER* when it loads (src/rpc.lisp, "ACP-2").
(defsystem "cl-stack-code/acp"
  :description "cl-stack-code as an ACP agent (Zed, JetBrains, Emacs agent-shell): a code-acp-agent with methods on acp-protocol's agent-side generic functions over the SDK, served on stdio by acp-backend-stdio (cl-stack-code --acp)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("cl-stack-code"
               (:version "acp-protocol" "0.1.0")
               ;; 0.1.1: requests pipelined after initialize wait for it (#45)
               (:version "acp-backend-stdio" "0.1.1")
               "json-protocol"
               "bordeaux-threads"
               ;; the client-backed tool backends (fs/*, terminal/*)
               "ai-agent-protocol"
               "agent-tools"
               (:version "cl-stack-pathlib" "0.26.0")
               (:version "buffer-protocol" "0.4.0")
               "datetime-protocol")
  ;; #97: the suite spawns a Python session
  :properties (:cl-repo (:ci (:with ("repl-backend-python"))))
  :serial t
  :pathname "src/acp"
  :components ((:file "package")
               (:file "mapping")
               ;; H3e-2b
               (:file "requests")
               (:file "bridge")
               (:file "agent")
               (:file "serve"))
  ;; A binary that has --acp built in (the core's binary loads this system
  ;; at flag time when ASDF can find it).
  :build-operation "program-op"
  :build-pathname "bin/cl-stack-code-acp"
  :entry-point "cl-stack-code:main"
  :in-order-to ((test-op (test-op "cl-stack-code/acp/tests"))))

(defsystem "cl-stack-code/acp/tests"
  :depends-on ("cl-stack-code/acp"
               ;; the scripted mock LLM and the project helpers
               "cl-stack-code/tests"
               "acp-protocol"
               "acp-backend-stdio"
               "rpc-backend-stdio"
               "json-protocol"
               "bordeaux-threads"
               "rove")
  :pathname "tests/acp"
  :serial t
  :components ((:file "package")
               (:file "support")
               ;; the harness itself, against a stand-in agent (passes on the stubs)
               (:file "harness-test")
               (:file "mapping-test")
               (:file "loopback-test")
               (:file "loopback-tools-test")
               ;; H5c-0: plan documents over ACP
               (:file "plan-test")
               (:file "process-test")
               ;; H3e-2b
               (:file "mcp-requests-test")
               ;; #97
               (:file "runtime-session-test")
               ;; #67
               (:file "compile-test"))
  :perform (test-op (o c)
             (unless (symbol-call :rove :run c)
               (error "tests failed for ~A" (component-name c)))))
