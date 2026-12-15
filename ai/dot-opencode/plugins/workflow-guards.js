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

async function runJj(args, cwd) {
  try {
    const { stdout } = await execFileAsync("jj", args, { cwd, timeout: 3_000 });
    return { ok: true, stdout };
  } catch {
    return { ok: false, stdout: "" };
  }
}

async function isWorkJjRepo(cwd) {
  const remotes = await runJj(["--ignore-working-copy", "git", "remote", "list"], cwd);
  return remotes.ok && WORK_REMOTE_RE.test(remotes.stdout);
}

async function closestPushableBookmark(cwd) {
  const result = await runJj(
    [
      "--ignore-working-copy",
      "log",
      "-r",
      "closest_pushable(@)",
      "--no-graph",
      "-T",
      'bookmarks.map(|b| b.name()).join(" ")',
    ],
    cwd,
  );
  if (!result.ok) return "";
  return result.stdout.trim().split(/\s+/)[0] ?? "";
}

export const WorkflowGuardsPlugin = async ({ directory }) => {
  return {
    "tool.execute.before": async (input, output) => {
      if (input.tool !== "bash") return;

      const command = typeof output.args?.command === "string" ? output.args.command : "";
      if (!command) return;

      const baseCwd =
        typeof output.args?.workdir === "string" && output.args.workdir
          ? output.args.workdir
          : directory;
      const effectiveCwd = resolveCommandCwd(command, baseCwd);

      if (
        MISE_PINNED_TOOL_RE.test(command) &&
        !MISE_EXEC_RE.test(command) &&
        hasMiseConfig(effectiveCwd)
      ) {
        throw new Error(
          "Repository pins tool versions in mise.toml. Prefix `sqlc` and `buf` with `mise exec --` (for example, `mise exec -- sqlc generate`).",
        );
      }

      if (JJ_PUSH_RE.test(command) && (await isWorkJjRepo(effectiveCwd))) {
        const isExplicitTemp = JJ_TEMP_PUSH_RE.test(command);
        let missingNamedBookmark = false;
        if (!isExplicitTemp && /\bjj\s+push\b/.test(command)) {
          const bookmark = await closestPushableBookmark(effectiveCwd);
          missingNamedBookmark = !bookmark || bookmark.startsWith("temp/");
        }
        if (isExplicitTemp || missingNamedBookmark) {
          throw new Error(
            "Work repo (virtru/opentdf): do not push auto-generated `temp/...` bookmarks. Create or rename a bookmark as `<type>/<ticket>-<short-kebab-summary>` first.",
          );
        }
      }
    },
  };
};

export default {
  id: "dotfiles.workflow-guards",
  server: WorkflowGuardsPlugin,
  setup() {},
};
