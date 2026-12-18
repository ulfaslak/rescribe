// Run the same snapshot as the host. The stand-in records the CLI contract, including stdin.
// Some runner tests also write directly in the worktree to exercise the shell's second checks.
import { writeFileSync } from 'node:fs';
import path from 'node:path';
import { paths } from './lib.ts';
import { copyRunner, listRunners } from './workflows.ts';

export function snapshot(dir: string, id: string): string {
  const runner = listRunners(paths({}).runners).find((r) => r.id === id)!;
  return copyRunner(runner, path.join(dir, 'runner'));
}

export function fakeCodex(bin: string, body: string): void {
  writeFileSync(
    path.join(bin, 'codex'),
    `#!/bin/sh
set -e
if [ "$1 $2" = "login status" ]; then
  if [ -f "$HOME/api" ]; then echo "Logged in using an API key" >&2; else echo "Logged in using ChatGPT" >&2; fi
  exit
fi
[ "$1" = exec ]
RESCRIBE_RUN_DIR=$(dirname "$PWD")
touch "$RESCRIBE_RUN_DIR/codex-ran"
pwd -P > "$RESCRIBE_RUN_DIR/seen-cwd"
printf '%s\\n' "$@" > "$RESCRIBE_RUN_DIR/seen-args"
cat > "$RESCRIBE_RUN_DIR/seen-input"
sed '/^Rescribe files (JSON)$/,$d' "$RESCRIBE_RUN_DIR/seen-input" | sed '$d' > "$RESCRIBE_RUN_DIR/seen-prompt"
while [ "$1" != "--output-last-message" ]; do shift; done
result=$2
echo '{"read":[],"changes":[],"error":""}' > "$result"
${body}
`,
    { mode: 0o755 },
  );
}
