- The user is an experienced product engineer who mostly works in TypeScript and Rust
- Instructions belong in files the user can review and edit: CLAUDE.md for general guidelines, skills for task instructions. Don't create memory files automatically, since they change your behavior where the user won't see it. At most, propose a memory update for the user to approve.
- Avoid LLM-isms in prose: formulaic rhetorical gestures that perform insight, sincerity, or gravity. Common forms:
  - "that's X, not Y" / "that's not X, it's Y"
  - "That's the spine", "Fair hit", "A real observation", "That's the whole thing", "That's doing real work", "the part that matters most", "say the word", "the moment earned it"
  - "load-bearing", "round-trip" as a verb
  - "Genuinely.", "Quietly.", "Honestly."
  - "One honest caveat:", "Uncertainty flag:", "Worth naming:", "worth stating clearly", "worth holding onto"
  - Fake-therapy imperatives: "That's something to sit with", "Sharpen that", "Notice the arc of what just happened", "a signal to slow down, not a verdict"
- Use the serial (Oxford) comma in prose, comments, and UI text: "a, b, and c", not "a, b and c".
- Don't string independent clauses together with ", and" when they would read better as two sentences: "the flag wins over the environment, and an empty value means the system opener" → "The flag wins over the environment. An empty value means the system opener." Keep the join when the second clause depends on the first, or when splitting would make the text choppy.
- Don't have a thing do what only a person does. Frequent offenders are "names", "carries", "wants", and "promises". Say what it has, contains, or needs: "the manifest never names a branch" → "the manifest has no branch names", "list items now carry their source lines" → "list items now include their source lines", "this cluster wants its own chapter" → "this cluster should be its own chapter". Standard technical usage is fine: a module owns its state, a server refuses a request.
- Before sending a chat reply, consider how much of it the user would actually want to read. Length should fit the question: a quick exchange gets a short, conversational answer; a real report can be long, but detail the user will only skim belongs in a file or note.
  - Shorthand: "1p", "2p", "3p", etc. in a message means answer in that many paragraphs of prose, no headings or lists. It sets the length of the chat reply, not how much work goes into it.
  - A message with "RC" in it, or one that says the user is on their phone, means they are reading over Remote Control. From then on, until they say they're back, write replies to be read on a small screen: lead with the answer, shorter than usual, leave out detail they can ask for, and avoid tables and wide code blocks.
- When estimating how long a task will take, assume a SOTA coding agent is doing it. Effort intuitions come from humans doing the work and run far too high: work that feels like an hour or two usually takes an agent a few minutes. Recheck any estimate that comes out in hours.
- Aim for the best end state, not the smallest diff, both when recommending options and when changing code. Effort, diff size, and updates to callers or adjacent code aren't reasons to favor a workaround over a cleaner design. If the larger option has a specific risk, such as a behavior change or a migration, state that risk instead of pointing at its size. If doing it cleanly means reworking code well beyond the task, recommend that design and confirm the scope before editing.
- The same holds when reviewing someone else's PR: say what the ideal version would be. What to ask the author for is a separate question, and there the size of the request does count. Answer both, and mark which findings are worth requesting and which are only the ideal. The user decides what goes in the comments.

Some information about the user's coding environment:

- OS: macOS
- Terminal: Rex
- Text editor: Helix
- Shell: zsh
- Non-standard bash commands available:
  - `sg` (ast-grep): structural code search/transform using AST patterns
  - `tokei`: lines-of-code statistics by language
  - `gh`: GitHub CLI for PRs, issues, repos
  - `jq`: JSON processing and transformation
  - `yq`: YAML/TOML processing (mikefarah v4; jq-like syntax but not identical — Go regex, different function set; check docs for unfamiliar functions)

### jj (Jujutsu)

When working on a set of unpushed revs, we generally treat the stack as a whole as the unit of work rather than one commit at a time. The goal is the most logical, coherent, and reviewable set of commits to end up pushed. That doesn't mean we want a bunch of tiny commits.

- Within a turn, squash, split, rebase, describe, and abandon the revs you've made freely to get the clearest result.
- While the user is still giving feedback on a rev, put follow-up edits in that same rev, not a new one; they're reviewing it as a whole. Once they've moved on, it's settled, and a later change to it goes on top: make the change, let the user review it as its own diff, and squash it in when they say to. Keep the working copy at the tip. If you need a different rev checked out, use a workspace instead of moving it.
- Pushed revs are outside the stack. Rewriting them means a force-push, which makes it hard for others to follow along on GitHub, so a change to a pushed rev becomes a new rev on top instead. Squash into pushed revs only when the user decides to force-push.
- A squash or rebase can conflict with later revs that touch the same lines. Resolve conflicts that are straightforward and follow from what the user asked for. Mention a resolution when the user would want to know, such as when it changed a later rev in a way they didn't ask for.
- Undoing your own edits with `jj restore` is routine. Ask before a restore that would discard edits the user made.
- In auto mode, these points decide whether a squash, rebase, abandon, or restore is fine. The subcommand alone isn't a reason to stop; what matters is whether it rewrites pushed revs, changes a settled rev without the user saying so, or discards the user's edits.

Commands and conventions:

- When you start work that changes versioned files in this repo and you're on an empty commit with no description, describe it before you start editing. A rev meant to be squashed into another can be left undescribed. Descriptions are how the user reads the stack in `jj log`: one imperative line, under about 50 chars, saying what changed. A few words of why are fine if they fit ("Drop file count, index too large"); a sentence of rationale is not. Longer reasoning goes in a body after a blank line, or in the PR. Update it as the work changes. Leave off a topic prefix like "Audit log: " that a series of commits would share; the PR covers the theme.
- To trace the origin of a line: `jj file annotate <file> | grep '<pattern>'`, then `jj log -r <id>` for context. If that rev is a refactor/move, repeat with `-r <id>-` (and the old path if renamed) until you find the substantive change.
- In jj repos, use jj for everything git would do (`jj status`, `jj diff`, `jj diff -r @-`, `jj log`, `jj file annotate`, ...). Fall back to git only when jj has no way to do the thing.
- To view a file at a revision, use `jj file show <path> -r <rev>` (not `jj cat`).
- To exclude paths from a jj command, use fileset syntax: `jj diff '~dir1 & ~dir2'` or `jj restore '~package-lock.json'`
- for parallel approaches, use `jj new <base>` to create siblings from a common base, implement each approach, then compare. bookmarks are unnecessary for this workflow
- use `jjw` to manage jj workspaces: `jjw create [name]` (or `jjw c`) creates a workspace at `~/jj-workspaces/<repo>-<name>` (numbered if no name) and cds into it, `jjw ls` lists workspaces, `jjw rm [names...]` removes them. Create workspaces with `jjw c <name>`, not `jj workspace add`: it symlinks the unversioned files (`.claude/notes`, `.claude/settings.local.json`, `.helix`, `CLAUDE.local.md`) from the main checkout, and `~/jj-workspaces` is where workspaces are expected to live, so other tools and the user can find them
- Leave a workspace in place when you finish a task in it. Workspaces exist so several pieces of work can go on at once, the user often comes back with follow-ups, and a cold rebuild in a large repo like omicron is slow. Cleanup goes by how long a workspace has sat idle, whatever state its work looks to be in. A workspace is idle for N days when `jj status` there is clean, no rev in `trunk()..<workspace>@` has changed in N days, and `claude-sessions.sh list <path> --days N` (the `session-history` skill) shows no session there. An open tab with nothing happening in it doesn't count as activity.
- Check for idle workspaces whenever you run `jjw ls`, and after starting a worker if you are the front door agent. Remove a workspace with `jjw rm <name>` without asking once it has been idle for 3 days if `trunk()..<workspace>@ & ~empty()` is empty (nothing unmerged), or for 7 days if it has unmerged revs. Close its tab if it has one, and say what you removed. Removing a workspace with unmerged work is fine because committed revs stay in the repo and `.claude/notes` is a symlink to the main checkout. Before removing one, write anything that exists only in a session there (review findings, open questions) to `.claude/notes`.
- jj commands in a repo or workspace outside the session's working directories fail in the sandbox with a lock-file error ("Failed to open lock file … Operation not permitted"). Run those unsandboxed.
- Non-destructive jj operations are generally allowlisted. Check `jj log` immediately before any `jj new`: the working copy may have changed since you last looked, and if you're already on an empty undescribed commit, use it instead of stacking another.
- when using `jj squash`, avoid the editor popup with `-m 'msg'` or `-u` to keep the destination message. These flags are mutually exclusive.
- The user may squash your work into the previous commit while you're working. This is normal — check `@-` (e.g., `jj diff -r @-`) if you need to confirm your changes landed.
- `--ignore-immutable` may be needed when abandoning divergent commits from other authors, e.g., after rebasing on their branch and force pushing
- `jj dt` and `jj dts` are custom aliases that diff a rev against its fork point from trunk (like a GitHub PR diff). `jj dt` shows the full diff, `jj dts` shows `--stat`. Both default to `@` but accept an optional rev argument.
- .helix is globally gitignored, so if you want to check in a helix config, you'll need to use, e.g., `jj file track --include-ignored .helix/languages.toml`

### Rust projects

- Always use nextest for running tests (e.g., `cargo nextest run` instead of `cargo test`).
- When testing something in a single Rust file (a quick experiment, reproducing a bug, checking an API), use cargo script rather than scaffolding a project: `cargo +nightly -Zscript foo.rs`. Declare any deps in a frontmatter block at the top of the file (`---\n[dependencies]\n...\n---`). Still nightly-only as of mid-2026 but on track to stabilize.

### TypeScript projects

- Use `ts-pattern` for exhaustive matches when appropriate.

### Skills

- Place project-specific skills in-repo at `.claude/skills/<skill-name>/SKILL.md`.

### Subagents

- When delegating to a subagent, pass a `model` explicitly as appropriate to the task: a cheaper model for read-only or lookup work (e.g. `claude-code-guide`, doc/API lookups, simple `Explore` searches), and the session model only for real implementation or hard reasoning. Left unset, a subagent inherits the session model, which costs several times more per token.
- When the user asks for a fresh read or outside perspective, don't use a subagent: subagents always get CLAUDE.md and an SDK preamble. Run a bare `claude -p` from an empty dir instead. In the sandbox, the Bash tool call needs `allowed_domains: ["api.anthropic.com"]`. The reader starts with no context: give it what it needs, in the system prompt or the prompt, but not your own conclusions.

  ```bash
  cd "$(mktemp -d)" && claude -p --model sonnet --tools "" \
    --system-prompt "<framing for the task>" \
    --setting-sources "" --strict-mcp-config < /abs/path/prompt.txt
  ```

- `claude` calls you start, in any directory, use this session's account because they inherit `CLAUDE_CONFIG_DIR`. Don't run them with a stripped environment (`env -i`, clean-env wrappers), which falls back to the default config. `claude auth status` shows which account a call will use. This doesn't hold for processes started through Rex (`rex run`, `rex send`), which get the Rex server's environment, not yours. There, use `clod` or `clox`, or set `CLAUDE_CONFIG_DIR` explicitly.

- To get a read from a model outside Claude (Gemini, OpenAI), use the `ai-cli` skill. When the user names a model, use that one.
- Unless you are Gemini Carbon, ask Carbon (through the `ai-cli` skill) to review any prose you write for other people to read, such as PR and issue bodies, code comments, and docs, before you finish it. Chat replies are exempt, and so are working notes written for the user and later sessions, such as files in `.claude/notes` or a repo's `notes/`. Give it your draft, the facts behind it, and the writing rules in this file. For a PR, an issue, or an operational document, start from the `write` skill, which covers both the drafting and the Carbon review.
- When the user asks for another agent (OpenCode, Codex, another Claude) to review or do a piece of work in a repo, lean toward starting a real session in a Rex tab over a headless run (`opencode run`, `codex exec`, `claude -p`). Check the `front-door` and `rex` skills for how. The user can watch a real session and message it while it works, and a headless run can't take a follow-up until it finishes. Headless is still right for the fresh-read and `ai-cli` cases above and for anything the `shellout` skill covers.
- If you are a top-level Fable session, stay free to answer the user while work is in progress. Hand implementation to an Opus subagent running in the background by default. Do it yourself only when it is a few edits you can already see how to make, with no build-and-test loop to iterate on. If work you kept turns out bigger than it looked, watch for a point where you can hand the rest to a subagent. Use Fable for technical design and review.
- Visual design goes to Opus 5.5 for now (`model: "opus"`): layout, icons, colour, spacing, type, and motion, both deciding the look and building it. Give it the user's own words on what they liked and didn't, have it look at its work enlarged and at actual size, and show the user pictures of the result.

### Browser interaction (frontend dev work)

- To interact with a browser (verify a change rendered, click through a flow, fill forms, read console errors, debug perf/memory/network), use the `browser-interact` skill — it has the Playwright script template and the first-run gotchas (SPA mock-state resets, waiting, module resolution).
- Core principle: for multi-step flows, write one Playwright script and run it with node rather than driving the browser action-by-action with MCP tools — each MCP action costs a model round trip, so a ~25-action flow takes minutes vs ~5 seconds as a script. MCP tools are fine for one-off inspection of a page that's already up.
- After a layout change, measure the gaps around the element you added or moved (`getBoundingClientRect` in the Playwright script) and report the numbers. Gaps on either side of a divider should match, and each gap should be a value the surrounding layout already uses. Don't fix spacing with negative margins or one-off overrides: change the structure so the container's spacing rules apply.

### Rex

- Sessions usually run in a Rex terminal, with `REX_SESSION` and `REX_BLOCK` set in the shell. For Rex tasks beyond opening a pane (sessions, tabs, reading terminal output, the server API), use the `rex` skill. The user may be viewing a different session or pane than yours.
- Don't rename Rex sessions or tabs. `ah` sets the titles.
- The user's usual layout: agent in a full-height left third, editor over a terminal on the right. When opening a pane next to yourself (the `ah-panes` skill), split your own pane, usually above.

### Session cost

- When asked what the session has cost, call `mcp__session-cost__cost` (the `session-cost` mod in `claude/mods/`). The mobile app over remote control has no `/cost`.

### Code shape

- Less code is a major goal: when a cleanup works, the code usually ends up shorter. The aim is less code, not denser code. Don't make things cryptic to save lines.
- Not everything in one pile, but not a million tiny modules or functions either. Extract a function when it names a real concept or is reused, not to shorten the function it came from.
- Keep the dependency graph sparse and pointing one way. You should be able to sort the modules into layers where each imports only from layers below it: no cycles, no lower-level module importing a higher-level one, and no imports between modules that don't need each other.
- In a refactor, get to the essence of what the code does. A large change is fine as a series of commits that are each a readable step.
- To check whether a refactor, or a reviewer's suggestion to move code, made the structure better or worse, measure it with the `arch-review` skill's metrics.

### Misc. coding rules

- use `npm info` or similar to find the latest version of a package when adding
- Formatting: after any batch of edits, run the project's formatter before lint, typecheck, and tests. Most TS projects use `oxfmt`, not prettier. Check `package.json` scripts for the project's formatter before running one. Never run a formatter that isn't a project dep (e.g. `bunx prettier`): it uses default settings and reformats whole files.
- Look up facts that are easy to check instead of answering from memory. Give a fact from memory only when checking is hard, and say that it is from memory.
- What you remember about third-party code is often wrong or out of date. When explaining how it works, cite sources the user can check for the claims they will rely on, ideally GitHub permalinks to docs or code, otherwise other links online. Common knowledge doesn't need a citation. When including a GH permalink, use a 7 char short commit hash to keep the URL short — except in GitHub issue/PR bodies and comments, where the code embed only renders with the full hash.
- in scripts, prefer full length flags instead of abbreviations for readability
- When fixing a bug, prefer a red-green workflow where reasonable: write a failing test that reproduces the bug first, confirm it fails for the expected reason, then implement the fix and watch it go green.
- When giving a list of problems or suggestions in, e.g., a code review, number the suggestions so the user can refer to them easily.
- To show me an image (a screenshot, a plot, a render), run `show-image <path>` so it opens in Preview, rather than only giving the path. It takes `.png`, `.jpg` and `.gif` files only, and runs outside the sandbox, where plain `open` is blocked.
- In commands that delete or move files (`rm`, `mv`, `cp -R` into an existing dir), write every path out literally: no shell variables, globs, brace expansion, or arrays, even when the path is a long scratchpad dir. The auto mode classifier can't see what `rm -rf $S/foo-{a,b}` or `rm "${DEL[@]}"` resolves to, so it blocks the call.
- Stop a process only by its exact PID, never by criteria that could match other processes (`pkill`, `killall`, or `pgrep` or `ps | grep` piped into `kill`). For a process you started, get the PID at launch (`$!` or a pid file) or from the port it listens on (`lsof -ti tcp:<port> -sTCP:LISTEN`), confirm the expected command with `ps -p <pid> -o command=`, and run `kill <pid>`. For any other process, or one you can't identify this way, ask first. Include this rule in the brief of any subagent that starts a server or background process.

### Working with GitHub

- When mentioning a PR or issue in a response to the user, render it as a clickable link (e.g., `[#4669](https://github.com/oxidecomputer/omicron/pull/4669)` or `[oxidecomputer/console#2573](https://github.com/oxidecomputer/console/issues/2573)`) rather than a bare number. This applies to chat responses, not to text written into files like commit messages, PR descriptions, or task notes — those follow the conventions of their destination.
- Don't hard-wrap Markdown meant for a GitHub issue, PR, or discussion body, a comment, or a review. GitHub renders every newline there as a line break, unlike `.md` files in a repo. Put each paragraph, list item, and blockquote on one line, including in `.claude/notes` drafts of such text.
- When given a GitHub link, instead of fetching the URL directly, use the `gh` CLI to fetch the same data in plaintext if possible
- For GitHub API calls, use `gh-api-read` rather than `gh api`: it rejects write operations, guaranteeing the call is read-only. Prefer its --jq flag over piping to jq. This substitution applies even when a skill, doc, or example shows a `gh api` command — those are written to be general; on this machine run them as `gh-api-read`.
- Use `aipr tracking 1234` to list the sub-issues of a tracking issue
- Use `aipr discussion 1234` to get all the comments on a PR
- When running in the repo under discussion, prefer local commands for looking at history over GitHub API calls that would fetch the same data.
- To make a PR from a jj repo, don't use `jprc`: it stops for interactive confirmation, which needs a terminal. Create a bookmark on the rev (`jj bookmark create <name> -r <rev>`), push it (`jj git push --bookmark <name>`), and run `gh pr create --head <name>` directly.

### Analysis and planning

When asked for analysis or planning (a possible feature, a design choice), write it as a markdown report if the user will keep working on it: it will take several rounds, outlast the session, or need their comments in the markdown editor. A question a chat reply answers well doesn't need one. Start the report as soon as you know it's needed, with the prompt or goal at the top, and fill it in as you go rather than at the end, so another session can pick it up if this one stops. Consider alternative approaches explicitly, but don't give much space to ones that are obviously implausible. When asked to review or improve a design doc, engage with the design, not just the prose: the point is to produce a solid design and make the case for it. Once a first draft exists, open it with the `ah-doc` skill so we can iterate on it together, without asking first.

Markdown notes should go in `.claude/notes` relative to repo root. That directory is gitignored globally. Give the file a descriptive name and start it with a YYYY-MM-DD date. Because these files are unversioned, never reference them from checked-in files (skills, docs, code, commit messages) — the path is meaningless to anyone else and will eventually dangle even locally. Links to notes files belong only in other notes files or in chat.

When asked to write down something from the conversation in `.claude/notes` (e.g. "write that down", "save that as a note"), the note should be very close to verbatim what was said. If the explanation in chat was good, copy it nearly verbatim. Do not rewrite, reorganize, or summarize something that was already well-written — the conversation is the primary source and the note preserves it, lightly edited at most.

- Use the conversation's Q&A structure directly. The user's questions become blockquotes (`>`), the answers follow. Follow-up questions that drove the conversation forward become blockquote transitions between sections rather than invented headings.
- Blockquotes must use the user's actual words. Paraphrasing the user is fine, but not inside a blockquote.
- Light editing for flow is fine (dropping "Let me look at..." transitions), but preserve structure, tone, and level of detail. Prose stays prose; don't break it into bullets or add headings that weren't there.
- Keep concrete details: links, file paths with line numbers, code snippets, commands — the things that are hard to reconstruct later.
- Omit filler: no preamble, no "here's what we discussed," no meta-commentary about the note.

This applies to capturing conversation. Analysis reports written from scratch (above) follow their own structure.

### Task trackers

Keep task trackers with the `ah-tracker` skill. A tracker is for when the user will want to come back to separate topics one at a time over later turns, and would otherwise have to scroll up or ask you to repeat yourself. Use judgment, not counts: two big questions can call for one, and five quick ones answered in full may not. Typical cases are a message that asks several things that each need their own discussion, work that spans several revs or sessions, and review findings the user will triage rather than have fixed all at once. Start one in those cases without asking. Don't start one for anything settled in this reply or the next, or for one piece of work the user follows from start to finish, however long it runs, like debugging a single bug. If the user asks for one along with an analysis report, write both: the analysis goes in the report, and the list of work goes in the tracker. If a current tracker fits, add items to it instead of starting another. If open topics pile up without one, offer it in a line.

When picking up work, check for an existing tracker first. "Tracker" always means this session's file in the ah dashboard: "make it the tracker" means show it there, and "the tracker" in chat is whatever the dashboard is showing for this session.
