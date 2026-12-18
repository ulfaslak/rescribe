#!/bin/zsh
# Index in a notes repo: the transcript into a git repository of notes, notes from it, pushed to
# main (runners/README.md). Started by native/supervise.ts with RESCRIBE_RECORDING_DIR,
# RESCRIBE_RUN_DIR, RESCRIBE_RUN_ID, RESCRIBE_FOLDER (the workflow's folder: the clone of the
# notes), RESCRIBE_WORKFLOW and RESCRIBE_PROMPT (the workflow's prompt, filled in). The last line
# it prints is what the human reads when it fails.
#
# Codex proposes edits in a fresh worktree through codex.ts. The script alone runs git and
# network commands. Only fast-forward the original clone when nothing is in the way.
setopt err_exit no_unset pipe_fail
export LC_ALL=en_US.UTF-8

repo=$RESCRIBE_FOLDER
work=$RESCRIBE_RUN_DIR/notes
branch=rescribe/$RESCRIBE_RUN_ID
workflow=${RESCRIBE_WORKFLOW:-Index in a notes repo}

say() { print -r -- "[index-in-notes-repo] $*"; }
fail() {
  print -r -- "$*"
  exit 1
}
first_line() { [[ -s $1 ]] && head -1 $1 | tr -d '\r' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' || true; }
# Read only clone-local settings. A meeting cannot choose how or where to publish.
setting() { git -C $repo config --local "$@" || [[ $? == 1 ]]; }

# The title and start identify the call. Skip just the summary this runner wrote, never a
# horizontal rule in the actual transcript. Read to the end even for a long git show (pipefail).
header() {
  tr -d '\r' | awk -v summary="$with_summary" '
    NR == 1 { title = $0 }
    summary == "true" && NR == 3 && title == "# Meeting transcript" && $0 == "## Summary" { wrapped = 1 }
    !wrapped && NR <= 3 { raw = raw $0 "\n" }
    wrapped && !start && $0 == "---" { start = NR + 2 }
    start && NR >= start && NR < start + 3 { source = source $0 "\n" }
    END { printf "%s", wrapped ? source : raw }
  '
}

# Keep the selected account local to each gh invocation, including in an unattended browser run.
github_cli() {
  local credential
  credential=$(gh auth token --hostname github.com --user "$github_user") && [[ -n $credential ]] || return 1
  GH_TOKEN=$credential gh "$@"
}

say "recording: $RESCRIBE_RECORDING_DIR"
git -C $repo rev-parse --git-dir >/dev/null 2>&1 || fail "$repo is not a git clone; nothing was indexed"
github=$(setting --get rescribe.pullRequest)
github_user=$(setting --get rescribe.githubUser)
with_summary=$(setting --bool --get rescribe.transcriptSummary)
if [[ -n $github || -n $github_user ]]; then
  set +x
  unset GH_DEBUG GH_TOKEN GITHUB_TOKEN
  export GH_PROMPT_DISABLED=1 GH_NO_UPDATE_NOTIFIER=1
  [[ $github =~ '^[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+$' && -n $github_user ]] ||
    fail "Set both rescribe.pullRequest (owner/repo) and rescribe.githubUser in $repo"
  push_url=$(git -C $repo remote get-url --push --all origin)
  [[ $push_url == "$(git -C $repo remote get-url origin)" ]] &&
    actual=$(github_cli repo view "$push_url" --json nameWithOwner,isPrivate --jq 'select(.isPrivate) | .nameWithOwner') &&
    [[ $actual == "$github" ]] ||
    fail "Could not confirm $repo has private origin $github using $github_user; nothing was indexed"
fi
git -C $repo fetch --quiet origin main 2>&1 ||
  fail "git could not fetch main from $repo's origin; nothing was indexed"
git -C $repo worktree add --quiet -b $branch $work origin/main

# The agent's inbox and outbox, inside its working directory: the meeting in; where the transcript
# goes, the commit message and the summary out. Removed before the commit.
box=$work/.rescribe
mkdir -p $box
cp $RESCRIBE_RECORDING_DIR/transcript.md $RESCRIBE_RECORDING_DIR/meta.json $box/

if [[ $with_summary == true ]]; then
  today=$(date +%F)
  printf '\nThis clone requires a transcript summary. Today is %s.\n' "$today" >>$RESCRIBE_PROMPT
fi
if [[ -n $github ]]; then
  printf '\nThe script will publish via a pull request in %s.\n' "$github" >>$RESCRIBE_PROMPT
fi
say "codex exec (read-only) in $work, trace in $RESCRIBE_RUN_DIR/trace.jsonl"
cd $work
node ${0:A:h}/codex.ts repo || exit 1

# Where the transcript goes: a markdown file inside the repository, in no hidden folder, not an
# agent's instructions, and not another meeting's transcript. A place that is none of these stops
# the run before anything is pushed: the notes would link a transcript that is not there.
target=$(first_line $box/transcript-path)
target=${target#./}
[[ $target =~ '^[A-Za-z0-9][A-Za-z0-9._/-]*\.md$' && /$target != */.* && $target != *//* &&
  ${target:t} != (CLAUDE.md|CLAUDE.local.md|AGENTS.md|AGENTS.override.md|GEMINI.md) ]] ||
  fail "Codex gave no usable place for the transcript (\"$target\"); the work is in $work"
[[ ! -d $target ]] || fail "$target is a folder, not a place for the transcript; the work is in $work"
if git cat-file -e "origin/main:$target" 2>/dev/null; then
  if [[ "$(git show "origin/main:$target" | header)" != "$(header <$box/transcript.md)" ]]; then
    fail "$target is another meeting's transcript; the work is in $work"
  fi
fi

problems=()
for entry in $box/*(DN); do
  if [[ $with_summary == true && ${entry:t} == transcript-summary ]]; then continue; fi
  if [[ ${entry:t} != (transcript.md|meta.json|transcript-path|commit-message|summary) ]]; then
    problems+=(".rescribe/${entry:t} was not part of the hand-over")
  fi
done

mkdir -p ${target:h}
if [[ $with_summary == true ]]; then
  [[ -s $box/transcript-summary ]] &&
    bullets=$(awk 'NF { if (!/^- [^[:space:]]/) exit 1; print; n++ } END { if (n < 2 || n > 6) exit 1 }' $box/transcript-summary) ||
    fail "Expected 2 to 6 bullets in .rescribe/transcript-summary; the work is in $work"
  {
    printf '# Meeting transcript\n\n## Summary\n\n_Checked %s._\n\n%s\n\n---\n\n' "$today" "$bullets"
    cat $box/transcript.md
  } >$target
else
  cp $box/transcript.md $target
fi
subject=$(first_line $box/commit-message)
summary=$(first_line $box/summary)
cp -R $box $RESCRIBE_RUN_DIR/handover
rm -rf $box

# A meeting indexed again may leave nothing to commit: its notes on origin/main are already its own.
git add -A
# What steers the human's later agents, which have a shell (CLAUDE.md, AGENTS.md, and hidden files:
# settings, hooks, commands), is not the call's to write: put back as it is on origin/main (the
# agent's version kept in the run's set-aside/) and named.
for touched in ${(0)"$(git diff --cached --name-only -z)"}; do
  if [[ /$touched == */.* || ${touched:t} == (CLAUDE.md|CLAUDE.local.md|AGENTS.md|AGENTS.override.md|GEMINI.md) ]]; then
    if [[ -f $touched ]]; then
      mkdir -p $RESCRIBE_RUN_DIR/set-aside/${touched:h}
      cp -p $touched $RESCRIBE_RUN_DIR/set-aside/$touched
    fi
    git reset --quiet HEAD -- $touched
    git checkout --quiet HEAD -- $touched 2>/dev/null || rm -f -- $touched
    problems+=("$touched was changed by the agent and left out")
  fi
done
# Anything new at the top of the repository is named: the notes have a structure, and a file outside
# it would otherwise be pushed without a word.
for added in ${(0)"$(git diff --cached --name-only --diff-filter=A -z)"}; do
  if ! git cat-file -e "origin/main:${added%%/*}" 2>/dev/null; then
    problems+=("$added is new at the top of ${repo:t}")
  fi
done
if git diff --cached --quiet; then
  pushed="Nothing new to push"
  say "${repo:t} already has everything from this meeting"
else
  git commit --quiet -m "${subject:-notes ${${target:t}%.md}}" -m "Indexed by Rescribe ($workflow, run $RESCRIBE_RUN_ID)."
  pr=''
  for attempt in 1 2 3; do
    if ! git pull --quiet --rebase origin main; then
      git rebase --abort 2>/dev/null || true
      fail "Rebasing on origin/main conflicted; the commit is on $branch in $work"
    fi
    if [[ -n $github ]]; then
      git push --quiet origin "HEAD:refs/heads/$branch" || fail "Could not push $branch; the work is in $work"
      pr=$(github_cli pr create --repo "$github" --base main --head "$branch" \
        --title "Meeting notes for ${target:t:r}" --body "Transcript and notes indexed by Rescribe.") ||
        fail "Could not open a pull request for $branch in $github; the work is in $work"
      github_cli pr merge "$pr" --repo "$github" --merge --match-head-commit "$(git rev-parse HEAD)" ||
        fail "Could not merge $pr; the work is in $work"
      break
    fi
    git push --quiet origin HEAD:main && break
    ((attempt < 3)) || fail "The push to origin/main was refused three times; the commit is on $branch in $work"
  done
  git fetch --quiet origin main
  git merge-base --is-ancestor HEAD origin/main || fail "The commit is not on origin/main; it is on $branch in $work${pr:+ ($pr)}"
  if [[ -n $pr ]]; then
    say "merged $pr"
    summary="${summary:+$summary · }$pr"
  fi
  pushed="Pushed $(git log -1 --format='%h %s')"
fi

# The human's clone: fast-forwarded when it is on main and nothing in it is in the way.
if [[ $(git -C $repo symbolic-ref --quiet --short HEAD || true) == main ]]; then
  if git -C $repo merge --ff-only --quiet origin/main 2>/dev/null; then
    say "fast-forwarded $repo"
  else
    say "$repo not fast-forwarded (local changes in the way); a git pull there brings it"
  fi
fi

cd /
git -C $repo worktree remove --force $work
git -C $repo branch --quiet -D $branch

[[ -n $summary ]] &&
  print -r -- "$summary${problems:+ To look at: ${(j:; :)problems} (in $RESCRIBE_RUN_DIR/handover).}" >$RESCRIBE_RUN_DIR/summary.txt
print -r -- "$pushed${problems:+; to look at: ${(j:; :)problems}}"
