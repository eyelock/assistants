// The apple-calendar harness is read only because a hook blocks every tool of its server except
// six. The server has no read-only mode, so this hook is the only barrier: a tool it
// misses is a tool that can write. These are the 29 tools che-ical-mcp 3.x registers.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const manifest = JSON.parse(
  readFileSync(
    join(root, "harnesses", "apple-calendar", ".agents", "harness", "plugin.json"),
    "utf8",
  ),
);
const guards = manifest.hooks.before_tool;
const matcher = new RegExp(guards[0].matcher);

const READ = [
  "list_calendars",
  "list_events",
  "list_events_quick",
  "search_events",
  "check_conflicts",
  "find_duplicate_events",
];
const BLOCKED = [
  "create_calendar",
  "update_calendar",
  "delete_calendar",
  "create_event",
  "create_events_batch",
  "update_event",
  "delete_event",
  "delete_events_batch",
  "move_events_batch",
  "copy_event",
  "undo",
  "redo",
  "undo_history",
  "list_reminders",
  "search_reminders",
  "list_reminder_tags",
  "create_reminder",
  "create_reminders_batch",
  "update_reminder",
  "complete_reminder",
  "delete_reminder",
  "delete_reminders_batch",
  "cleanup_completed_reminders",
];
// Claude Code names a server's tool either way, by how the server was registered. Codex may write
// the server's hyphen as an underscore.
const PREFIXES = [
  "mcp__apple-calendar__",
  "mcp__apple_calendar__",
  "mcp__plugin_apple-calendar_apple-calendar__",
];

// Run the hook as a vendor does: the pending call as JSON on stdin, exit 2 to block.
const run = (input, env = process.env) =>
  spawnSync("/bin/sh", ["-c", guards[0].command], { input, env, encoding: "utf8" });
const call = (toolName, toolInput = {}) =>
  run(JSON.stringify({ tool_input: toolInput, tool_name: toolName }));

test("the matcher needs no look-around and matches every tool of the server", () => {
  // Codex drops a matcher it cannot parse and runs on, unguarded.
  assert.doesNotMatch(guards[0].matcher, /\(\?<?[=!]/);
  for (const prefix of PREFIXES)
    for (const tool of [...READ, ...BLOCKED]) assert.match(prefix + tool, matcher);
});

test("the guard lets the six read tools through", () => {
  for (const prefix of PREFIXES)
    for (const tool of READ) assert.equal(call(prefix + tool).status, 0, prefix + tool);
});

test("the guard blocks every other tool of the server, and says why", () => {
  for (const prefix of PREFIXES)
    for (const tool of BLOCKED) assert.equal(call(prefix + tool).status, 2, prefix + tool);
  assert.match(call(`${PREFIXES[0]}delete_event`).stderr, /read only/);
});

test("the guard blocks a tool added later, because it allows only a list", () => {
  for (const tool of ["some_future_tool", "list_events_and_delete"])
    assert.equal(call(PREFIXES[0] + tool).status, 2, tool);
});

test("the guard is not fooled by a tool_name among the call's arguments", () => {
  const args = { tool_name: `${PREFIXES[0]}list_events` };
  assert.equal(call(`${PREFIXES[0]}delete_event`, args).status, 2);
});

test("the guard blocks when it cannot read the tool name", () => {
  assert.equal(run("").status, 2);
  assert.equal(run("not json").status, 2);
  assert.equal(run("{}").status, 2);
});

test("the guard blocks when jq is missing", () => {
  const input = JSON.stringify({ tool_name: `${PREFIXES[0]}list_events` });
  assert.equal(run(input, { PATH: "/nonexistent" }).status, 2);
});

test("the harness registers no tool the guard would not have seen", () => {
  assert.deepEqual(Object.keys(manifest.mcp_servers), ["apple-calendar"]);
});
