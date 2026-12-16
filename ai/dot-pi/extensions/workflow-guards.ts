import { isToolCallEventType, type ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { refusalFor } from "../../shared/workflow-guards.mjs";

export default function (pi: ExtensionAPI): void {
	pi.on("tool_call", async (event, ctx) => {
		if (!isToolCallEventType("bash", event)) return;
		const reason = await refusalFor(event.input.command, ctx.cwd);
		if (reason) return { block: true, reason };
	});
}
