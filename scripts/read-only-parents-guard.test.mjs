// sweep reads and respond drafts, and both open with a shell and the user's logins when run
// unattended. A before_tool hook is what stops the parent writing: it blocks every tool but a
// short list, so a tool it does not name is blocked.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");

const ALLOWED = [
  "Read",
  "Glob",
  "Grep",
  "Skill",
  "ToolSearch",
  "TodoWrite",
  "AskUserQuestion",
  "McpTaskCheck",
  // The delegate tools: as an installed harness's plugin server, and under --isolated-mcp.
  "mcp__plugin_sweep_ynh-delegates__delegate_to_github",
  "mcp__plugin_respond_ynh-delegates__delegate_to_slack",
  "mcp__ynh-delegates__delegate_status",
  "mcp__ynh-parent__ask_parent",
];
const BLOCKED = [
  "Bash",
  "Write",
  "Edit",
  "MultiEdit",
  "NotebookEdit",
  "WebFetch",
  "WebSearch",
  "Agent",
  "Task",
  "SendMessage",
  "ReadMcpResourceTool",
  "ReadEverything",
  "mcp__claude_ai_Gmail__send_message",
  "mcp__plugin_sweep_github__create_pull_request",
  "mcp__slack__chat_post_message",
  "mcp__other__ynh-delegates__x",
  "SomeFutureTool",
];

for (const name of ["sweep", "respond"]) {
  const manifest = JSON.parse(
    readFileSync(join(root, "harnesses", name, ".agents", "harness", "plugin.json"), "utf8"),
  );
  const guards = manifest.hooks.before_tool;

  test(`${name}: the guard lets reading, skills and the delegate tools through`, () => {
    const matcher = new RegExp(guards[0].matcher);
    for (const tool of ALLOWED) assert.equal(matcher.test(tool), false, tool);
  });

  test(`${name}: the guard blocks every other tool, including one added later`, () => {
    const matcher = new RegExp(guards[0].matcher);
    for (const tool of BLOCKED) assert.equal(matcher.test(tool), true, tool);
  });

  test(`${name}: the guard blocks with exit code 2 and says why`, () => {
    assert.equal(guards.length, 1);
    const res = spawnSync("sh", ["-c", guards[0].command], { encoding: "utf8" });
    assert.equal(res.status, 2);
    assert.match(res.stderr, new RegExp(name));
  });

  test(`${name}: the parent declares no server of its own the guard has not seen`, () => {
    assert.equal(manifest.mcp_servers, undefined);
  });
}
