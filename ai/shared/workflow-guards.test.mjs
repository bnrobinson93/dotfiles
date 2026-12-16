import assert from "node:assert/strict";
import { chmodSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, test } from "node:test";
import opencodePlugin from "../dot-opencode/plugins/workflow-guards.js";
import { refusalFor } from "./workflow-guards.mjs";

const root = mkdtempSync(join(tmpdir(), "workflow-guards-"));
after(() => rmSync(root, { recursive: true }));

const dirs = {};
for (const name of ["bin", "plain", "pinned", "work", "personal"]) {
  dirs[name] = join(root, name);
  mkdirSync(dirs[name]);
}
writeFileSync(join(dirs.pinned, "mise.toml"), "");

const fakeJj = join(dirs.bin, "jj");
writeFileSync(
  fakeJj,
  `#!/bin/sh
case "$*" in
  *"remote list"*) [ "\${PWD##*/}" = work ] && echo "origin git@github.com:virtru/x.git" || echo "origin git@github.com:me/x.git" ;;
  *" log "*) echo "$FAKE_BOOKMARK" ;;
esac
`,
);
chmodSync(fakeJj, 0o755);
process.env.PATH = `${dirs.bin}:${process.env.PATH}`;

const MISE = /mise exec --/;
const TEMP = /temp\/\.\.\./;
const cases = [
  ["pinned", "buf generate", "", MISE],
  ["pinned", "go vet ./... && sqlc generate", "", MISE],
  ["pinned", "mise exec -- buf generate", "", undefined],
  ["pinned", "echo buf", "", undefined],
  ["plain", "buf generate", "", undefined],
  ["plain", "cd ../pinned && buf generate", "", MISE],
  ["work", "jj git push -c @", "", TEMP],
  ["work", "jj git push -b temp/abc", "", TEMP],
  ["work", "jj git push -b feat/1-x", "", undefined],
  ["work", "jj push", "", TEMP],
  ["work", "jj push", "temp/abc", TEMP],
  ["work", "jj push", "feat/1-x", undefined],
  ["personal", "jj git push -c @", "", undefined],
  ["plain", 'cd "../work" && jj git push -c @', "", TEMP],
];

for (const [dir, command, bookmark, expected] of cases) {
  test(`${dir}: ${command} [${bookmark}]`, async () => {
    process.env.FAKE_BOOKMARK = bookmark;
    const reason = await refusalFor(command, dirs[dir]);
    if (expected) assert.match(reason, expected);
    else assert.equal(reason, undefined);
  });
}

test("OpenCode refuses through the execute.before hook", async () => {
  const hooks = {};
  await opencodePlugin.setup({
    location: { directory: root },
    tool: { hook: async (name, callback) => (hooks[name] = callback) },
  });
  const run = (command, workdir) =>
    hooks["execute.before"]({ tool: "shell", input: { command, workdir } });
  await assert.rejects(run("buf generate", "pinned"), MISE);
  await run("buf generate");
});
