import { resolve } from "node:path";
import { refusalFor } from "../../shared/workflow-guards.mjs";

export default {
  id: "dotfiles.workflow-guards",
  async setup(ctx) {
    await ctx.tool.hook("execute.before", async ({ tool, input }) => {
      if (tool !== "shell") return;
      const cwd = resolve(ctx.location.directory, input.workdir ?? "");
      const reason = await refusalFor(input.command, cwd);
      if (reason) throw new Error(reason);
    });
  },
};
