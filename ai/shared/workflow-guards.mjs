import { execFile } from "node:child_process";
import { existsSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, resolve } from "node:path";
import { promisify } from "node:util";

const execFileAsync = promisify(execFile);

const WORK_REMOTE_RE = /virtru|opentdf/i;
const MISE_PINNED_TOOL_RE = /(?:^|[;&|]\s*|&&\s*|\|\|\s*)(?:sqlc|buf)\b/;
const MISE_EXEC_RE = /\bmise\s+(?:exec|x)\b/;
const JJ_PUSH_RE = /\bjj\s+(?:git\s+push|push)\b/;
const JJ_TEMP_PUSH_RE = /\bjj\s+git\s+push\b[^\n]*(?:\s-c\b|\s--change\b|\btemp\/)/;

const MISE_REASON =
  "Repository pins tool versions in mise.toml. Prefix `sqlc` and `buf` with `mise exec --` (for example, `mise exec -- sqlc generate`).";
const TEMP_PUSH_REASON =
  "Work repo (virtru/opentdf): do not push auto-generated `temp/...` bookmarks. Create or rename a bookmark as `<type>/<ticket>-<short-kebab-summary>` first.";

function expandHome(path) {
  if (path === "~" || path === "$HOME") return homedir();
  if (path.startsWith("~/")) return resolve(homedir(), path.slice(2));
  if (path.startsWith("$HOME/")) return resolve(homedir(), path.slice(6));
  return path;
}

function resolveCommandCwd(command, fallbackCwd) {
  const match = command.match(/^\s*cd\s+(?:"([^"]+)"|'([^']+)'|([^\s;&|]+))/);
  const target = match?.[1] ?? match?.[2] ?? match?.[3];
  if (!target) return fallbackCwd;
  return resolve(fallbackCwd, expandHome(target));
}

function hasMiseConfig(startDir) {
  let dir = resolve(startDir);
  while (true) {
    if (existsSync(resolve(dir, "mise.toml")) || existsSync(resolve(dir, ".mise.toml"))) {
      return true;
    }
    const parent = dirname(dir);
    if (parent === dir) return false;
    dir = parent;
  }
}

async function jjOutput(args, cwd) {
  try {
    const { stdout } = await execFileAsync("jj", ["--ignore-working-copy", ...args], {
      cwd,
      timeout: 3_000,
    });
    return stdout;
  } catch {
    return "";
  }
}

async function closestPushableBookmark(cwd) {
  const names = await jjOutput(
    ["log", "-r", "closest_pushable(@)", "--no-graph", "-T", 'bookmarks.map(|b| b.name()).join(" ")'],
    cwd,
  );
  return names.trim().split(/\s+/)[0];
}

/** Returns why `command` must not run from `startDir`, or undefined when it may. */
export async function refusalFor(command, startDir) {
  const cwd = resolveCommandCwd(command, startDir);

  if (MISE_PINNED_TOOL_RE.test(command) && !MISE_EXEC_RE.test(command) && hasMiseConfig(cwd)) {
    return MISE_REASON;
  }

  if (!JJ_PUSH_RE.test(command)) return;
  if (!WORK_REMOTE_RE.test(await jjOutput(["git", "remote", "list"], cwd))) return;

  if (JJ_TEMP_PUSH_RE.test(command)) return TEMP_PUSH_REASON;
  if (!/\bjj\s+push\b/.test(command)) return;
  const bookmark = await closestPushableBookmark(cwd);
  if (!bookmark || bookmark.startsWith("temp/")) return TEMP_PUSH_REASON;
}
