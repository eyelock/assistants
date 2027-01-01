// Whether a piece of text names a script by its file name. The name is matched literally: every
// regular expression metacharacter in it is escaped, not only the dot. A name must not sit inside
// a longer one, so the character before it cannot be a word character or a hyphen.

export function escapeRegExp(text) {
  return text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

export function namesScript(text, script) {
  return new RegExp(`(^|[^\\w-])${escapeRegExp(script)}`).test(text);
}
