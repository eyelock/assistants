// The matcher script-coverage.test.mjs uses must treat a script's file name as literal text.
import assert from "node:assert/strict";
import { test } from "node:test";
import { escapeRegExp, namesScript } from "./lib/names-script.mjs";

test("a plus in the name is literal, not a quantifier", () => {
  assert.equal(namesScript("run fake+one.sh now", "fake+one.sh"), true);
  assert.equal(namesScript("run fakeone.sh now", "fake+one.sh"), false);
});

test("brackets and parentheses in the name neither throw nor match loosely", () => {
  assert.doesNotThrow(() => namesScript("x", "fake(1)[a].sh"));
  assert.equal(namesScript("see fake(1)[a].sh", "fake(1)[a].sh"), true);
  assert.equal(namesScript("see fake1a.sh", "fake(1)[a].sh"), false);
});

test("a backslash in the name is literal", () => {
  assert.equal(namesScript("see fake\\one.sh", "fake\\one.sh"), true);
  assert.equal(namesScript("see fake\\\\one.sh", "fake\\one.sh"), false);
  assert.equal(escapeRegExp("a\\b"), "a\\\\b");
});

test("a dot in the name is literal", () => {
  assert.equal(namesScript("see fake.sh", "fake.sh"), true);
  assert.equal(namesScript("see fakexsh", "fake.sh"), false);
});

test("the name is not matched inside a longer one", () => {
  assert.equal(namesScript("see other-fake.sh", "fake.sh"), false);
  assert.equal(namesScript("see my_fake.sh", "fake.sh"), false);
  assert.equal(namesScript("fake.sh", "fake.sh"), true);
  assert.equal(namesScript("bash scripts/fake.sh", "fake.sh"), true);
});
