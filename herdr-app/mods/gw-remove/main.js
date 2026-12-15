// Remove Git worktree via Worktrunk (`wt remove`) for the focused space, then
// close that space. Refuses the main worktree. Opened with a key via
// `mod.open:gw-remove`. y/Enter confirms, Esc/n cancels.

import { View, div } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { exec, run, spaces, focused, theme, props, closeOverlay } from "herdr";

export default class GwRemove extends View {
  init(_props, cx) {
    this.loaded = false;
    this.busy = false;
    this.err = "";
    this.target = "";
    this.label = "";
    this.root = "";
    this.defaultRoot = "";
    this.isDefault = false;
    this.spaceId = focused()?.space ?? spaces().find((s) => s.active)?.id;
    this.handle = cx.focus_handle();
    this.handle.focus();
    cx.spawn(async (cx) => {
      const cwd = focused()?.cwd || spaces().find((s) => s.active)?.folder || undefined;
      const list = await exec("wt", ["list", "--format", "json", "--minimal"], { cwd }).catch((e) => ({ code: 1, stdout: "", stderr: String(e) }));
      if (list.code !== 0) {
        this.err = (list.stderr || "").trim() || "not inside a Git repository";
        this.loaded = true;
        return cx.notify();
      }
      let data;
      try { data = JSON.parse(list.stdout); } catch { data = null; }
      const items = data?.items || [];
      const cur = items.find((item) => item.worktree?.current);
      const main = items.find((item) => item.worktree?.main);
      if (!cur?.worktree?.path) {
        this.err = "could not identify the current worktree";
        this.loaded = true;
        return cx.notify();
      }
      this.root = cur.worktree.path;
      this.defaultRoot = main?.worktree?.path || "";
      this.isDefault = Boolean(cur.worktree.main);
      this.target = cur.branch || cur.worktree.path;
      this.label = cur.branch || this.root;
      this.loaded = true;
      cx.notify();
    });
  }

  remove(cx) {
    if (this.busy || this.err || this.isDefault || !this.loaded) return;
    this.busy = true;
    cx.notify();
    cx.spawn(async (cx) => {
      // Run from the main worktree so wt isn't inside the directory it deletes.
      const r = await exec("wt", ["remove", this.target, "--foreground", "--yes"], { cwd: this.defaultRoot || undefined }).catch((e) => ({ code: 1, stderr: String(e) }));
      if (r.code !== 0) { this.busy = false; this.err = (r.stderr || "").trim() || "wt remove failed"; return cx.notify(); }
      this.close();
      if (this.spaceId) run("space.close", { id: this.spaceId, confirmed: true });
    });
  }

  close() { closeOverlay(props().overlay); }

  render() {
    const t = theme();
    const body = () => {
      if (!this.loaded) return div().text_color(t.dim).child("Checking worktree…");
      if (this.err) return div().text_color(t.blocked).child(this.err);
      if (this.isDefault) return div().text_color(t.blocked).child("Refusing to remove the main Git worktree.");
      return div().text_color(t.muted).child(`Remove worktree “${this.label}” at ${this.root}? This closes its space.`);
    };
    const canRemove = this.loaded && !this.err && !this.isDefault;
    const button = (id, label, bg, fg, onClick) =>
      h_flex().id(id).h(32).px(14).items_center().rounded(8).border_1().border_color(bg).bg(bg).text_color(fg).cursor_pointer().hover((s) => s.opacity(0.88)).on_click((_e, cx) => onClick(cx)).child(label);
    return v_flex()
      .id("gw-remove").track_focus(this.handle)
      .on_key_down((e, cx) => {
        const k = e.key;
        if (k === "escape" || k === "n") this.close();
        else if ((k === "y" || k === "enter") && canRemove) this.remove(cx);
        else return;
        cx.stop_propagation();
      })
      .size_full().min_h(0).p(18).gap(12).bg(t.popover).text_size(13)
      .child(h_flex().items_center()
        .child(div().flex_1().text_size(15).font_semibold().text_color(t.foreground).child("Remove Git worktree"))
        .child(div().text_size(11).text_color(t.dim).child("Esc")))
      .child(div().flex_1().min_h(0).child(body()))
      .child(h_flex().justify_end().gap(8).text_size(12)
        .child(button("no", "Cancel", t.raised, t.foreground, () => this.close()))
        .when(canRemove, (el) => el.child(button("yes", this.busy ? "removing…" : "Remove", t.blocked, t.solid_foreground, (cx) => this.remove(cx)))));
  }
}
