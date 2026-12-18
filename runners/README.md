# Runners

A workflow is what Rescribe does with a recording once its transcript is in the folder: a name, a line, a folder and a prompt, which the human makes in the Rescribe tab's Workflows section and the native host (`native/`) keeps in `~/.rescribe/workflows/<id>/` (`workflow.json`, `prompt.md`). A runner is the code that runs one, outside the browser: each directory here is one, offered in the editor's "Runs with". See AGENTS/DNA/DECISIONS.md § Workflows.

A runner is a directory `runners/<id>/` with:

- `runner.json`: `label` (its name in the editor), `description` (what it does around Codex), `folder` (what the workflow's folder is to it, under the folder field), `defaultFolder` (a new workflow's, `~/` allowed), `order` (smaller first, default 100), `timeoutMinutes` (default 60; the run is stopped after it), and `seed` (`label`, `description`: a workflow of it, under the runner's id, is made the first time the host runs; never again after).
- `prompt.md`: the prompt a new workflow of it starts with.
- `before.md`, `after.md` (optional): what it puts before and after the workflow's prompt. The editor shows them. Anything `run.sh` reads back from Codex (a file it expects, a format) is asked for here, never in `prompt.md`: the human may rewrite a workflow's prompt, and a workflow keeps the copy of `prompt.md` it was made with.
- `run.sh`: executable. Each run gets a copy of the runner's directory (`$RESCRIBE_RUN_DIR/runner/`), and `run.sh` runs from there, with that directory as the working directory, so a pull cannot change a script under a run that is reading it. It gets:
  - `RESCRIBE_PROMPT`: the prompt to give Codex, a file: the before, the workflow's prompt, the after, with the variables filled in.
  - `RESCRIBE_FOLDER`: the workflow's folder, checked by the host (inside the home folder, not hidden, not `~/Library` but iCloud Drive and the cloud drives, not Rescribe's own).
  - `RESCRIBE_WORKFLOW`: the workflow's name.
  - `RESCRIBE_RECORDING_DIR`: the recording's directory, with `transcript.md`, `transcript.json`, `meta.json` and the video.
  - `RESCRIBE_RUN_DIR`: `~/.rescribe/runs/<runId>/`, this run's, for anything it keeps. Its output goes to `log.txt` there; `recording/` there holds copies of `transcript.md`, `transcript.json` and `meta.json`, which is what `{{transcript}}` points at.
  - `RESCRIBE_RUN_ID`, `RESCRIBE_TITLE`.
  - `PATH` with `~/.local/bin` and Homebrew in front, and no provider keys or parent session variables (see `native/lib.ts`).

The variables a prompt can use, each as `{{name}}`, anywhere and as often as it likes (`src/lib/routines.ts` `PROMPT_VARIABLES`): `title`, `date` (`2026-10-27`), `time` (`14:02`), `participants`, `transcript` (the copy's path), `folder`, `workflow`. Anything else in double braces stays as written.

## How Codex runs

The host copies `native/codex.ts` alongside each run's script. From the notes folder or its worktree, the runner starts that copy with `folder` or `repo`. The adapter checks `codex login status` for ChatGPT and launches `codex exec` in a separate directory, read-only, with shell, web search, integrations, hooks and user configuration disabled. The model receives the rendered prompt and a JSON object on stdin. The object contains the root listing, the first regular file of `AGENTS.md` and `CLAUDE.md`, the transcript, metadata and, for Lawcel, the board and assignees.

Codex returns structured JSON. A `read` batch requests more relative paths. Rescribe supplies directory listings and text files up to 4 MB each, with up to ten rounds per run. A final `changes` batch creates files or replaces unique excerpts in notes the model has read. Rescribe checks the batch before applying it, rejecting paths through links, hidden files, changes to agent instructions, and edits to unread or changed notes. Under `.rescribe/` only the listed hand-over files are writable. In folder mode this maps to the run's `recording/`, where only `summary` is writable. The scripts handle Git and GitHub. Each round appends events to `trace.jsonl` and leaves its reply in `codex/` in the run directory.

Exit 0 is done. The line the human reads (the notification, the row, the processing tab) is `$RESCRIBE_RUN_DIR/summary.txt` when the runner writes one, else the last line it printed; on a failure, always the last line printed.

The host runs runners from the clone it was installed from (`npm run install-host` in the primary clone), so a new or changed runner is live once it is merged and pulled there. A workflow is live as soon as it is saved.

## codex

**Codex in a folder** works on text files in the chosen folder. Existing workflows with runner id `claude` resolve to `codex` on read, keeping their ids, versions and prompts. The runner keeps a backup of hidden files and instructions, restores changes to those files, and moves new ones aside. It reports the first line of `.rescribe/summary` (up to 200 characters), or a link to the trace when the workflow gives no summary.

## index-in-notes-repo

Index in Lawcel without the board, for any git repository of notes whose origin takes a push to `main`: the transcript filed, the meeting's notes written and whatever else the notes' own conventions ask for, pushed. What is particular to the notes is theirs, not this runner's: their `AGENTS.md` or `CLAUDE.md` and the workflow's prompt, which can name a playbook in them.

- `run.sh` makes a worktree of the workflow's folder (a git clone; anything else stops it before anything starts) from `origin/main` under the run directory, and copies `transcript.md` and `meta.json` into its `.rescribe/`.
- Codex proposes edits to the markdown and hands back where the transcript goes (`.rescribe/transcript-path`), a commit subject and a summary.
- `run.sh` files the transcript there only if the place is a markdown file inside the repository (letters, digits, `.`, `_`, `-`, `/`), in no hidden folder, not an agent's instructions, not a folder, and not another meeting's transcript on `origin/main` (one whose first three lines, the title and the start, differ; the same meeting transcribed again is replaced). Otherwise it stops before the push and keeps the worktree. Anything else in `.rescribe/`, anything new at the top of the repository, and a change to a hidden file or an agent's instructions (put back, kept in `set-aside/`) are named in the summary under "To look at", with the hand-over kept in `handover/`. Then it commits, rebases on `origin/main` and pushes, counts the run pushed only once its commit is on `origin/main` (a meeting indexed again that changes nothing commits nothing), and fast-forwards the human's clone when nothing is in the way.

It needs `codex` signed in with ChatGPT and the clone's push to work without a prompt.

Two optional settings apply to all **Index in a notes repo** workflows using the same clone. Set them in that clone and repeat after cloning again.

- To publish through a pull request, run `git config --local rescribe.pullRequest OWNER/REPO` and `git config --local rescribe.githubUser LOGIN`. Sign in to that account with `gh`. The runner checks that origin fetches from and pushes to the named private GitHub repository. It pushes the run branch, opens a pull request and requests a normal merge of the exact commit. If GitHub blocks the merge or the commit has yet to reach `origin/main`, the run reports the link and keeps the worktree. There is no fallback push to main. Check the pull request before retrying.
- To put a dated summary above the original transcript, run `git config --local rescribe.transcriptSummary true`. The runner asks Codex for 2–6 bullets in `.rescribe/transcript-summary` and stops before publishing if they are missing or malformed. It adds the date and a horizontal rule, then appends the original bytes. Repeat runs compare the original meeting title and start below the rule.

## index-in-lawcel

Files the transcript as `lawcel-knowledge/meetings/transcripts/<date>-<names>.md`, writes the meeting note and updates the CRM, decisions, questions and reminders there, pushes to `main`, and files the call's action items as cards on the founders' board ([Project management](https://github.com/orgs/Lawcel/projects/2)).

- `run.sh` first reads the board with `gh`: every issue in the GitHub repository origin's push URL names (`Lawcel/lawcel-knowledge`), one or two lines each, and who can be assigned there. A clone gh cannot place on GitHub, or no `gh`, stops it before anything else.
- It makes a worktree of the workflow's folder, the lawcel-knowledge clone, under the run directory and copies `transcript.md`, `meta.json` and the board into its `.rescribe/`.
- Codex proposes edits to the markdown, following the workflow's prompt (`prompt.md` here is the one it starts with: the name's people, the notes, the board) between this runner's `before.md` (the worktree, `.rescribe/`) and `after.md` (the hand-over the script reads) and lawcel-knowledge's own CLAUDE.md, and hands back the name, a commit subject, a summary and the cards (`.rescribe/cards/<n>/`: `title`, `body.md`, `assignees`).
- `run.sh` bounds the cards, and nothing about them holds back the notes: more than ten files none; a card without a title or a body is left out; a title is cut to one line of 120 characters and a body to 2000; HTML, code fences and mentions in a body are made inert; an assignee who cannot be assigned is left out. What it leaves out, and anything out of place (in `.rescribe/`, new at the top of lawcel-knowledge, or a change to a hidden file or an agent's instructions, which is put back and kept in `set-aside/`), is named in the summary under "To look at", and the hand-over is kept in the run directory's `handover/`. Then it files the transcript under the name, commits, rebases on `origin/main` and pushes. The run counts as pushed only when its commit is on `origin/main`, and a meeting indexed again that changes nothing commits nothing and goes on; the human's clone is then fast-forwarded when nothing is in the way.
- Last, it reads the board again and files each card whose title is neither open there nor already filed from this call as an issue in `Lawcel/lawcel-knowledge` (the board adds it in Triage), ending in a line that links the meeting's note and says an agent filed it. The summary ends with the cards' numbers, and the numbers of those it left out as already on the board.

A run that fails before the push keeps its worktree and says where; one that fails while filing says which cards it filed, and keeps the cards in the run directory. The workflow's folder is the clone's path, and the cards follow that clone's remote.

It needs, on the machine that runs it: `codex` signed in with ChatGPT; lawcel-knowledge cloned (the workflow's folder; `~/Documents/git/lawcel-knowledge` to start with, changed in the editor) with a push that never prompts; and `gh` logged in (`gh auth login`) as someone who can create issues in `Lawcel/lawcel-knowledge`.
