#!/usr/bin/env node
// A small stateful stand-in for ynm, for ask.sh's tests: memories live in $STUB_DIR/ynm.json. It understands
// remember, forget and recall (by namespace and tags), which is all memory.sh asks of it for a report.
// STUB_FAIL=ynm makes every call fail.
const fs = require("node:fs");
const f = `${process.env.STUB_DIR}/ynm.json`;
const db = fs.existsSync(f) ? JSON.parse(fs.readFileSync(f, "utf8")) : [];
const a = process.argv.slice(2);
const opt = (n) => {
  const i = a.indexOf(`--${n}`);
  return i < 0 ? undefined : a[i + 1];
};
fs.appendFileSync(`${process.env.STUB_DIR}/ynm.log`, `ynm ${a.join(" ")}\n`);
if (process.env.STUB_FAIL === "ynm") {
  console.error("store locked");
  process.exit(1);
}
if (a[0] === "remember") {
  const m = {
    memoryId: `M${db.length + 1}`,
    namespace: opt("namespace") ?? "common",
    tags: (opt("tags") ?? "").split(","),
    subject: opt("subject"),
    content: opt("content"),
    data: JSON.parse(opt("data") ?? "{}"),
    updatedAt: new Date(Date.UTC(2026, 10, 1, 0, 0, db.length + 1)).toISOString(),
  };
  db.push(m);
  fs.writeFileSync(f, JSON.stringify(db));
  console.log(JSON.stringify({ memoryId: m.memoryId }));
} else if (a[0] === "forget") {
  db.find((m) => m.memoryId === opt("memory-id")).tombstoned = true;
  fs.writeFileSync(f, JSON.stringify(db));
} else if (a[0] === "recall") {
  const ns = opt("namespace");
  const tags = opt("tags");
  console.log(
    JSON.stringify(
      db
        .filter(
          (m) =>
            !m.tombstoned &&
            (!ns || m.namespace === ns) &&
            (!tags || tags.split(",").every((t) => m.tags.includes(t))),
        )
        .reverse()
        .map((m) => ({ ...m, content: `${m.content}\n${Object.values(m.data).join(" ")}` })),
    ),
  );
}
