#!/bin/zsh
# Codex in a folder. The host checks the folder and snapshots the transcript. Only the
# checked edits in codex.ts can reach the notes. Keep the existing steering-file backup.
setopt err_exit no_unset pipe_fail
# Characters, not bytes, in the summary's length: the browser starts the host with no locale at all.
export LC_ALL=en_US.UTF-8

inbox=$RESCRIBE_RUN_DIR/recording
kept=$RESCRIBE_RUN_DIR/steering
fail() {
  print -r -- "$*"
  exit 1
}
# Every hidden file and agent instruction under the current directory, NUL-separated; .git is
# off limits to the file adapter, node_modules is nobody's notes.
steering() {
  find . \( -name .git -o -name node_modules \) -prune -o -type f \
    \( -path '*/.*' -o -name CLAUDE.md -o -name CLAUDE.local.md -o -name AGENTS.md -o -name AGENTS.override.md -o -name GEMINI.md \) -print0
}

[[ -d $RESCRIBE_FOLDER ]] || fail "$RESCRIBE_FOLDER is not there any more; nothing was done"
print -r -- "[codex] $RESCRIBE_WORKFLOW: codex exec (read-only) in $RESCRIBE_FOLDER, trace in $RESCRIBE_RUN_DIR/trace.jsonl"
cd $RESCRIBE_FOLDER
before=(${(0)"$(steering)"})
if (($#before)); then
  print -rN -- $before | tar -cf $RESCRIBE_RUN_DIR/steering.tar --null -T - ||
    fail "Could not keep a copy of the folder's hidden files and agent instructions; nothing was done"
fi
node ${0:A:h}/codex.ts folder || exit 1

# What steers later tools, as it was: changed or deleted ones put back, new ones set aside.
put_back=()
set_aside=()
mkdir -p $kept
if (($#before)); then tar -xf $RESCRIBE_RUN_DIR/steering.tar -C $kept; fi
for f in $before; do
  if [[ ! -f $f ]] || ! cmp -s $kept/$f $f; then
    mkdir -p ${f:h}
    cp -p $kept/$f $f
    put_back+=(${f#./})
  fi
done
for f in ${(0)"$(steering)"}; do
  if ((! ${before[(Ie)$f]})); then
    mkdir -p $RESCRIBE_RUN_DIR/set-aside/${f:h}
    mv $f $RESCRIBE_RUN_DIR/set-aside/$f
    set_aside+=(${f#./})
  fi
done
left_alone="${put_back:+ Put back as they were: ${(j:, :)put_back}.}${set_aside:+ Set aside in $RESCRIBE_RUN_DIR/set-aside: ${(j:, :)set_aside}.}"
if [[ -n $left_alone ]]; then print -r -- "[codex]$left_alone"; fi

# Its one line, for the notification and the row. Without one the work is done all the same.
summary=$(grep -m1 '[^[:space:]]' $inbox/summary 2>/dev/null | tr -d '\r' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' || true)
if [[ -n $summary ]]; then
  if ((${#summary} > 200)); then summary="${summary[1,199]}…"; fi
  print -r -- "$summary$left_alone" >$RESCRIBE_RUN_DIR/summary.txt
  print -r -- "Done: $summary$left_alone"
else
  print -r -- "Done in $RESCRIBE_FOLDER; Codex wrote no summary (see $RESCRIBE_RUN_DIR/trace.jsonl).$left_alone"
fi
