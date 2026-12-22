---
name: device-debug
description: Diagnose an iOS app or app extension failing on a physical device — crashes, silent process deaths, an extension that vanishes, App Attest refusing in one process but not another, or behaviour that differs from the Mac. Covers wireless install with devicectl, reading the kernel log, pulling crash reports, collecting the device's stored log after the fact (over a cable, and why NSLog from an extension is not in it), adding a breadcrumb trail that survives the process being killed, and which extension types can use App Attest. Use when something works on a Mac or simulator but not on device, when an extension dies with no crash report, when attestation fails only in an extension, or when a bug can only be reproduced by a person holding a phone.
license: Same terms as the repository
compatibility: Requires macOS with Xcode command line tools (xcrun devicectl). pymobiledevice3 is optional and used for crash reports and the live log; install with pipx or brew.
metadata:
  author: eyelock
  version: "1.2"
allowed-tools: Bash(xcrun:*) Bash(pymobiledevice3:*) Bash(make:*) Bash(git:*) Bash(grep:*) Read Write Edit
---

# Debugging on a real iOS device

The expensive failures are the ones that look like something else. Everything
below was learned by getting it wrong first.

## The governing rule

**Never conclude from an absence.**

"No crash report" is not evidence of anything. A jetsam kill — the OS killing a
process for exceeding its memory limit — writes **nothing** to the crash report
store. Reading that absence as "so it isn't memory" sent one investigation
badly wrong, twice, on the same bug.

Before theorising, get a signal that would be present either way.

## Install and run

```sh
xcrun devicectl list devices                    # UDID of a connected device
xcrun devicectl device install app --device <udid> /path/to/App.app
```

This works **wirelessly** — no cable needed once the device is paired.

Two traps:

- **A live log capture holds the device's remote service connection**, and
  `install` then fails with `Failed to allocate RSD device`. Stop the capture,
  install, restart the capture.
- **Verify what you installed.** Compare the binary's timestamp against the
  source you changed, and have the app log its own build time, so "was my fix
  actually on the phone?" is never a variable:

```sh
stat -f "%Sm" -t "%H:%M:%S" /path/to/App.app/PlugIns/Ext.appex/Ext
```

## Choosing a signal

| Symptom | Where the evidence is |
| --- | --- |
| Crash with a backtrace | Crash report (`.ips`) |
| Process vanishes, no report | **Kernel log** — jetsam writes only there |
| Extension never appears | Live log, plus the built `Info.plist` |
| Wrong values, no crash | An in-app trail (below) |

### Crash reports

```sh
pymobiledevice3 crash ls | grep -i <AppName>
pymobiledevice3 crash pull --erase <dir>
```

The `.ips` is a header line followed by JSON. Read `exception`, `termination`,
and the triggered thread's frames. `EXC_BREAKPOINT` / `SIGTRAP` is a **Swift
runtime trap** — a force unwrap, an array bound, a precondition, or a failed
numeric conversion — not a hardware fault.

Check timestamps against when the failure happened. A report from three hours
ago is not your bug.

### The kernel log

The only place a memory kill is recorded:

```
kernel: memorystatus: <Process> exceeded mem limit: ActiveHard 220 MB (fatal)
Process exited: <RBSProcessExitStatus| domain:jetsam(1) code:per-process-limit(7)>
```

Capture it live, and **supervise the capture** — a wireless log connection
drops its socket without warning, so one verified alive can be dead seconds
later:

```sh
while true; do pymobiledevice3 syslog live --native >> "$LOG" 2>/dev/null; sleep 0.3; done
```

Check it is still alive *and still growing* immediately before asking someone
to reproduce, and again after. A dead capture costs a whole test cycle.

A capture can also be **alive and empty**: the process running, no reconnects,
nothing matching your filter — while the lines you wanted were written all
along. "Still growing" means growing with *unfiltered* output, not the grep.

### After the fact: the device's stored log, over a cable

The device keeps its unified log, so a reproduction the live capture missed is
usually still there. Collect it afterwards rather than asking for another run:

```sh
pymobiledevice3 syslog collect --start-time $(( $(date +%s) - 900 )) out.logarchive
log show --archive out.logarchive --predicate 'category == "Spike"' --style compact
```

**Use a cable for this.** Over Wi-Fi the collection dropped twice mid-transfer
and left an empty archive; over USB the same command brought back 270 MB at
once. Live capture works wirelessly; bulk collection, in practice, does not.

### What reaches the stored log, and what does not

**`NSLog` from an app extension never appeared in the collected archive.** A
probe that ran three times — confirmed by the alerts it raised and by Wallet's
own daemon logging the extension's queries at those moments — left no `NSLog`
line at all. `Logger` from the same extension did:

```swift
private let log = Logger(subsystem: "com.example.app", category: "Spike")
log.notice("result \(text, privacy: .public)")
```

`privacy: .public` matters: interpolated values are redacted to `<private>`
by default, which tells you a line ran and nothing about what it saw.
Filter by `category` afterwards — it is exact, where matching message text is
not.

When your own lines are missing, **the system's lines still say what
happened**: `passd` logs each `PKPassLibrary` connection from your process,
and the extension logs `Requesting remote view controller PKService…` each
time Apple's Add sheet opens and `View service session ended` when it
closes — the latter on every close, Add or Cancel, so it is not an error.

## The trail that survives

Live logs drop and killed processes write nothing, so the channel that actually
works is a file the app appends to itself:

- Append and flush **one line at a time** — open, seek to end, write, close.
  Whatever was written survives the process disappearing by any means.
- Put the **process memory footprint on every line**
  (`task_info` / `TASK_VM_INFO` → `phys_footprint`). That is the number the OS
  measures against the limit, and it turns "did we run out of memory?" into a
  reading.
- **Stamp the build time** at the start of each run.
- For an extension, write to the **App Group container** and show the trail in
  the containing app, since the extension has no UI after it dies.
- Give the reader **one button that copies the whole thing**. Text selection
  cannot cross two views, and asking someone to copy in pieces wastes a cycle.
- Keep it **off by default** behind a setting, and suppress the *recording*
  rather than just hiding the viewer: the trail contains whatever the app read.

The last line before a gap is where it died.

## App Attest, and which process is asking

**App Attest does not work in a Share Extension.** `DCAppAttestService`
reports `isSupported == false` there. It works in the app and in an **Action**
extension — Apple's supported list is Action, extensible SSO and watchOS, and
share extensions are not on it.

This was measured, not assumed, and measuring it is the point:

```
attest: isSupported=false in the extension
attest: isSupported=true  in the app
```

Two readings from the same phone ninety seconds apart. One reading on its own
says nothing about *which half* is broken, so log the value **and the process**
together.

`isSupported` alone is not enough either. Apple's wording is that unsupported
extensions fail "even if isSupported returns true", so a probe that actually
calls `generateKey` is what settles it. Converting the extension to
`com.apple.ui-services` fixed it, and an action extension reported true *and*
generated a key.

**Log every App Attest call and how it failed.** The whole exchange happens
before the first network request, so when it fails there is nothing in the
server's logs either — the trail simply stops, and "the last line before a gap
is where it died" stops working. Log the DeviceCheck error **code**:
`localizedDescription` says only "The operation couldn't be completed"
whatever went wrong, and `invalidKey` and `serverUnavailable` need different
fixes.

**An action extension does not inherit the app's icon.** A share extension
does. Convert one to the other and it draws as a broken placeholder until
given its own — as a *template* image, black on transparent, because iOS uses
the alpha as a mask.

## Extension-specific

- **Memory.** An extension's limit is far below an app's — read the actual
  number from the log (`Memory Limits: active N`) rather than assuming. Two
  live MapKit views, or one full-resolution image decode, can exceed it.
- **`extensionContext.open()` does not work from a Share Extension.** It is a
  Today-widget API and returns `false`. Build the UI inside the extension.
- **Not appearing in the Share Sheet** is usually the activation rule, and it
  fails silently. Verify what was actually built, never what you wrote:

```sh
plutil -extract NSExtension.NSExtensionAttributes.NSExtensionActivationRule raw -o - \
    /path/to/Ext.appex/Info.plist
```

  To find out what a host app really offers, set the rule to `TRUEPREDICATE`
  temporarily and log every attachment's `registeredTypeIdentifiers`. Guessing
  a predicate wastes days. **Put it back before shipping** — appearing for
  something you cannot handle is worse than not appearing.
- **Entitlements fail quietly too.** A missing one often makes an API report
  *nothing found* rather than refusing. Confirm it survived signing:

```sh
codesign -d --entitlements - --xml /path/to/App.app | plutil -convert xml1 -o - -
```

## When the device disagrees with the Mac

Assume the platforms differ before assuming your logic is wrong. Real examples:

- **PDFKit returns different text on iOS than macOS for the same file** — 42
  usable lines on a Mac, 27 on a phone, losing an entire header.
- **The same model gives different answers** on device and on desktop from an
  identical prompt.

So: log the **input**, not just the verdict. If a value is wrong, the question
is whether the data reaching the device was the same data at all — and only the
input dump answers that.

## Working with a person holding the phone

They are the slowest part of the loop, so spend their cycles carefully:

1. Get the capture running and **prove it is alive** first.
2. Ask for one reproduction, and say exactly what to do afterwards.
3. Say in advance what each possible result would mean. It keeps you honest
   about whether the evidence can actually distinguish your theories — and if
   it can't, add logging before asking.
4. If a capture died, say so plainly and set it up again. Guessing from a dead
   capture burns trust as well as time.
5. **Read the evidence yourself; don't make them transcribe it.** Logs you can
   collect, or the in-app Diagnostics → Copy, are fast. Asking them to
   screenshot or read out an on-screen readout after every attempt is slow,
   and was rejected as such. A probe's output belongs in a `Logger` line you
   collect, not in an alert they have to capture.
6. **Get the logging right before the run, not after.** Every probe that fails
   to report costs them another full reproduction. Check that the kind of line
   you are about to add is one that already reaches the stored log from that
   same process.
