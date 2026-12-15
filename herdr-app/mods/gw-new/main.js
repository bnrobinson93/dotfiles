// New Git worktree via Worktrunk (`wt`). Enter creates from main (`^`);
// Shift/secondary Enter stacks on the current branch. Also accepts existing
// branches and `pr:<N>` / PR URLs. Opened with a key via `mod.open:gw-new`.

import { View, div } from "gpui-kit";
import { v_flex, h_flex, InputState, Input } from "gpui-base";
import { exec, run, spaces, focused, theme, props, closeOverlay, notify } from "herdr";

const DEFAULT_BRANCHES = new Set(["main", "master"]);

function isExistingTarget(input) {
  return /^(?:pr:|mr:|https?:\/\/)/.test(input);
}

export default class GwNew extends View {
  init(_props, cx) {
    this.busy = false;
    this.fetching = false;
    this.msg = "";
    this.branch = "";
    this.branchLoading = true;
    this.handle = cx.focus_handle();
    this.input = InputState.new({ placeholder: "branch, worktree, or pr:123…" });
    this.input.on("submit", (event, cx) => {
      if (event.secondary || event.shift) this.submitStack(cx);
      else this.submitMain(cx);
    });
    this.input.focus();
    cx.timer.after(300, () => this.input.focus());

    const cwd = this.cwd();
    cx.spawn(async (cx) => {
      if (!cwd) { this.branchLoading = false; return cx.notify(); }
      const current = await exec("git", ["branch", "--show-current"], { cwd }).catch(() => ({ code: 1, stdout: "" }));
      const name = current.code === 0 ? current.stdout.trim() : "";
      if (name && !DEFAULT_BRANCHES.has(name)) this.branch = name;
      this.branchLoading = false;
      this.msg = "";
      cx.notify();
    });
  }

  cwd() {
    return focused()?.cwd || spaces().find((s) => s.active)?.folder || undefined;
  }

  submitMain(cx) { this.submit(cx, "^", "main"); }

  submitStack(cx) {
    if (!this.branch) {
      this.msg = this.branchLoading ? "Still checking the current branch…" : "No current feature branch to stack on.";
      return cx.notify();
    }
    this.submit(cx, this.branch, this.branch);
  }

  submit(cx, base, label) {
    if (this.busy) return;
    const target = this.input.value().trim();
    if (!target) return this.close();

    this.busy = true;
    this.msg = "";
    cx.notify();
    cx.spawn(async (cx) => {
      const cwd = this.cwd();
      if (!cwd) { this.busy = false; this.msg = "No focused workspace directory."; return cx.notify(); }

      this.fetching = true;
      cx.notify();
      const fetch = await exec("git", ["fetch", "origin"], { cwd, timeout: 120000 }).catch((e) => ({ code: 1, stderr: String(e) }));
      if (fetch.code !== 0)
        notify({ title: "git fetch failed", body: `${(fetch.stderr || "").trim()}\nCreating ${target} from local ${label}.`, level: "warning" });
      this.fetching = false;
      cx.notify();

      const exists = isExistingTarget(target)
        || (await exec("git", ["show-ref", "--verify", "--quiet", `refs/heads/${target}`], { cwd }).catch(() => ({ code: 1 }))).code === 0;
      const args = exists
        ? ["switch", target, "--no-cd", "--yes", "--format", "json"]
        : ["switch", "--create", target, "--base", base, "--no-cd", "--yes", "--format", "json"];

      const res = await exec("wt", args, { cwd, timeout: 180000 }).catch((e) => ({ code: 1, stdout: "", stderr: String(e) }));
      if (res.code !== 0) {
        this.busy = false;
        this.msg = (res.stderr || "").trim() || "wt switch failed";
        return cx.notify();
      }

      let created;
      try { created = JSON.parse(res.stdout); } catch { created = null; }
      const path = created?.path;
      const spaceName = (created?.branch || target).replace(/^\/+|\/+$/g, "").replace(/[\/\s]+/g, "-");
      if (!path) {
        this.busy = false;
        this.msg = `created ${target}, but could not read worktree path`;
        return cx.notify();
      }

      this.close();
      run("space.new", { folder: path, name: spaceName });
    });
  }

  close() { closeOverlay(props().overlay); }

  render() {
    const t = theme();
    const button = (id, label, bg, fg, onClick, disabled) =>
      h_flex().id(id).h(32).px(14).items_center().rounded(8).border_1().border_color(bg).bg(bg)
        .text_color(fg)
        .when(disabled, (el) => el.opacity(0.6))
        .when(!disabled, (el) => el.cursor_pointer().hover((s) => s.opacity(0.88)).on_click((_e, cx) => onClick(cx)))
        .child(div().min_w(0).max_w(260).truncate().child(label));
    const status = this.msg || (this.busy
      ? (this.fetching ? "fetching…" : "creating…")
      : this.branchLoading
        ? "Checking the current branch…"
        : this.branch
          ? `Enter creates from main. Shift/secondary Enter or Stack creates from ${this.branch}.`
          : "Enter creates from main. No current feature branch to stack on.");

    return v_flex()
      .id("gw-new").track_focus(this.handle)
      .size_full().min_h(0).p(18).gap(12).bg(t.popover).text_size(13)
      .on_key_down((e, cx) => {
        if (e.key === "escape") { this.close(); cx.stop_propagation(); }
      })
      .child(h_flex().items_center()
        .child(div().flex_1().text_size(15).font_semibold().text_color(t.foreground).child("New Git worktree"))
        .child(div().text_size(11).text_color(t.dim).child("Esc")))
      .child(h_flex().h(36).flex_none().px(10).items_center().rounded(9).border_1().border_color(t.accent).bg(t.background)
        .child(Input.new(this.input).flex_1().h_full().text_size(12.8).text_color(t.foreground)))
      .child(div().text_size(11).text_color(this.msg ? t.blocked : t.dim).child(status))
      .child(h_flex().justify_end().gap(8).text_size(12)
        .when(Boolean(this.branch), (el) => el.child(button("stack", this.busy ? "creating…" : `(⇧↵) Stack on ${this.branch}`, t.raised, t.foreground, (cx) => this.submitStack(cx), this.busy)))
        .child(button("main", this.busy ? "creating…" : "Create on main", t.solid, t.solid_foreground, (cx) => this.submitMain(cx), this.busy)));
  }
}
