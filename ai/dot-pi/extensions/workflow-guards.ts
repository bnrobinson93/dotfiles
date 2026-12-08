import { existsSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, resolve } from "node:path";
import { isToolCallEventType, type ExtensionAPI } from "@earendil-works/pi-coding-agent";

const WORK_REMOTE_RE = /virtru|opentdf/i;
const MISE_PINNED_TOOL_RE = /(?:^|[;&|]\s*|&&\s*|\|\|\s*)(?:sqlc|buf)\b/;
const MISE_EXEC_RE = /\bmise\s+(?:exec|x)\b/;
const JJ_PUSH_RE = /\bjj\s+(?:git\s+push|push)\b/;
const JJ_TEMP_PUSH_RE = /\bjj\s+git\s+push\b[^\n]*(?:\s-c\b|\s--change\b|\btemp\/)/;

function expandHome(path: string): string {
	if (path === "~" || path === "$HOME") return homedir();
	if (path.startsWith("~/")) return resolve(homedir(), path.slice(2));
	if (path.startsWith("$HOME/")) return resolve(homedir(), path.slice(6));
	return path;
}

function resolveCommandCwd(command: string, fallbackCwd: string): string {
	const match = command.match(/^\s*cd\s+(?:"([^"]+)"|'([^']+)'|([^\s;&|]+))/);
	const target = match?.[1] ?? match?.[2] ?? match?.[3];
	if (!target) return fallbackCwd;
	return resolve(fallbackCwd, expandHome(target));
}

function hasMiseConfig(startDir: string): boolean {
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

async function isWorkJjRepo(pi: ExtensionAPI, cwd: string): Promise<boolean> {
	const remotes = await pi.exec("jj", ["--ignore-working-copy", "git", "remote", "list"], {
		cwd,
		timeout: 3_000,
	});
	return remotes.code === 0 && WORK_REMOTE_RE.test(remotes.stdout);
}

async function closestPushableBookmark(pi: ExtensionAPI, cwd: string): Promise<string> {
	const result = await pi.exec(
		"jj",
		[
			"--ignore-working-copy",
			"log",
			"-r",
			"closest_pushable(@)",
			"--no-graph",
			"-T",
			'bookmarks.map(|b| b.name()).join(" ")',
		],
		{ cwd, timeout: 3_000 },
	);
	if (result.code !== 0) return "";
	return result.stdout.trim().split(/\s+/)[0] ?? "";
}

export default function (pi: ExtensionAPI): void {
	pi.on("tool_call", async (event, ctx) => {
		if (!isToolCallEventType("bash", event)) return;

		const command = event.input.command;
		const effectiveCwd = resolveCommandCwd(command, ctx.cwd);

		// Guard 1: enforce `mise exec --` for pinned codegen tools when mise.toml is present.
		if (MISE_PINNED_TOOL_RE.test(command) && !MISE_EXEC_RE.test(command) && hasMiseConfig(effectiveCwd)) {
			return {
				block: true,
				reason:
					"Repository pins tool versions in mise.toml. Prefix `sqlc` and `buf` with `mise exec --` (for example, `mise exec -- sqlc generate`).",
			};
		}

		// Guard 2: block `temp/...` pushes in virtru/opentdf JJ repos.
		if (JJ_PUSH_RE.test(command) && (await isWorkJjRepo(pi, effectiveCwd))) {
			const isExplicitTemp = JJ_TEMP_PUSH_RE.test(command);
			let missingNamedBookmark = false;
			if (!isExplicitTemp && /\bjj\s+push\b/.test(command)) {
				const bookmark = await closestPushableBookmark(pi, effectiveCwd);
				missingNamedBookmark = !bookmark || bookmark.startsWith("temp/");
			}
			if (isExplicitTemp || missingNamedBookmark) {
				return {
					block: true,
					reason:
						"Work repo (virtru/opentdf): do not push auto-generated `temp/...` bookmarks. Create or rename a bookmark as `<type>/<ticket>-<short-kebab-summary>` first.",
				};
			}
		}
	});
}
