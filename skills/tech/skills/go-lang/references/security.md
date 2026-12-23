# Security in Go code

Patterns for Go code that takes values from a request or creates a secret. Each one is short because
the standard library does most of the work.

## Cookies

Set and clear every cookie through one helper, so no call site can forget an attribute.

```go
// Bad: each call site picks its own attributes, and the clear has none.
http.SetCookie(w, &http.Cookie{Name: "session", Value: id, Path: "/", HttpOnly: true})
http.SetCookie(w, &http.Cookie{Name: "session", Path: "/", MaxAge: -1})

// Good: one place decides, and a clear is a set with a negative MaxAge.
func (s *server) setCookie(w http.ResponseWriter, name, value string, maxAge int) {
	http.SetCookie(w, &http.Cookie{
		Name: name, Value: value, Path: "/", MaxAge: maxAge,
		HttpOnly: true, Secure: s.secureCookies, SameSite: http.SameSiteLaxMode,
	})
}

func (s *server) clearCookie(w http.ResponseWriter, name string) { s.setCookie(w, name, "", -1) }
```

- A clear carries the same attributes as the cookie it removes.
- `Secure` is on unless the site's own public URL is plain `http://`, as in local development. Decide
  it from configuration, in the helper, and default to on.
- Use `SameSiteLaxMode` when sign-in returns from another site (OAuth, OpenID Connect): `Strict`
  drops the cookie on that return. Use `SameSiteStrictMode` when nothing links in from outside.

## Redirects to a place named by a request

A `next` or `return_to` value must stay on this site. Check it in one function, named `isLocalURL`,
and use that function at every redirect.

```go
func isLocalURL(p string) bool {
	if !strings.HasPrefix(p, "/") || strings.HasPrefix(p, "//") || strings.HasPrefix(p, `/\`) {
		return false
	}
	return !strings.ContainsFunc(p, func(c rune) bool { return c == '\\' || unicode.IsControl(c) })
}
```

Check the value again when it comes back from a cookie or a form: either can be set elsewhere.

## Files named by a request

Check the name's form first, then open it inside its directory.

```go
if !fs.ValidPath(name) { // no "..", no leading slash, no empty segments
	http.NotFound(w, r)
	return
}
f, err := os.OpenInRoot(dir, name) // Go 1.24+: a symbolic link cannot lead out of dir
```

`filepath.Join(dir, name)` followed by `os.Open` is not a check: `Join` resolves `..` and walks out.
When one check guards a file and another function serves it, give both the same cleaned name.

## Secrets the program creates

Never print or log a generated password, token or key: terminals, CI and log collectors keep it.
Write it to a new file only its owner can read, at a path the user gives.

```go
f, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
```

`O_EXCL` matters: opening an existing file keeps that file's permissions, whatever mode is passed.
Print the path, not the value.
