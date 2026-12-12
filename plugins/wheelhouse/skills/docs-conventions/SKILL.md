---
name: docs-conventions
description: House conventions for documentation a Wheelhouse seat produces, beside the Diataxis kinds - the main text is the working path, everything off it is a labelled panel (Note, Tip, Watch out, Danger, Known issue, Early access, Differs by version or vendor), terms are said in words and linked on first use, reference pages hold facts only, and no reason is invented for a design decision. Use when a seat drafts, edits or reviews any documentation page, tutorial, how-to or README, when choosing which panel a caveat belongs in, or when deciding whether a feature may be labelled Early access.
---

# Docs conventions

These rules sit beside the `diataxis` skill. Diataxis says what kind a page is; these say how the
page treats everything that is not the working path. Check every page against both before handing
it over.

## 1. The main text is the working path

The main text reads as if everything works. Anything off that path goes in a panel at the exact
point the reader meets it, never in the flow of the page.

## 2. Panels

A panel is a plain blockquote with a bold label (`> **Note:** ...`), so it renders anywhere
Markdown does. Pick the label by the reader's question:

| The reader asks | Panel | Use it for |
|---|---|---|
| Is there more I should know? | **Note** | anything else true here, with no consequence |
| Is there an easier way? | **Tip** | an easier or better way, optional |
| What will trip me? | **Watch out** | a hazard the reader can avoid: a refusal, a sandbox that cannot reach localhost, a rule a check cannot see |
| Can this hurt me? | **Danger** | an irreversible or security consequence: a delete or overwrite, a trust grant that lets code run commands |
| Why does it not do what the page says? | **Known issue** | the tool falls short of the page today and a fix is expected: say what the reader will see and what to do meanwhile, point at its limit page and its issue without copying them, and remove the panel when it is fixed |
| Can I try something new? | **Early access** | a feature shipped on purpose for people to try, with a request for help: say what has been run (and on what), what has not, and where to report what they find |
| Does this change with my setup? | **Differs by version** or **Differs by vendor** | only where a table or the site's tabs cannot carry it |

**Why** is not a panel: a how-to or reference page gives one line that links to the explanation
page.

Keep each panel to a few lines. A panel that needs a section belongs on another page.

## 3. Early access is decided, not applied

The owner of the roadmap (the programme manager) says which features ship as early access. A
documenting seat never uses the label to soften a claim nobody has run.

A claim that nobody has run and that is not decided as early access is a finding: mark it
"intended, not run" on the page and hand it to the desk for the programme manager, who decides
whether it is early access or a gap to close before release.

## 4. Say a term in words, then link it

A term the reader may not know (a harness, a delegate, a snapshot, a limit's number) is said in
words in a clause on its first use on each page, and linked to where it is explained. Never a bare
limit number: say the limit in words, then link it. If the explanation has no page of its own, say
so, link the nearest section and raise the gap.

## 5. Reference pages hold facts only

Steps live in how-tos and reasons in explanation. A reference page may carry one-line panels and
nothing longer.

## 6. A page ahead of the behaviour says so

A how-to for what is wanted, or a tutorial to be run later, marks each claim "run" or "intended,
not run", says what it was checked against and when, and lists the discrepancies as findings for
the desk to hand on. Never present intent as verified.

## 7. No invented reasons

Where the record does not give the reason for a design decision, cut the sentence or say the
record does not say, and ask the designer one question. Never supply a plausible reason.

## Before handing a page over

- The main text alone, read cold, is a working path.
- Every caveat is in a panel with the right label, at the point of use.
- No panel reads Early access without a recorded decision.
- Every unfamiliar term is said in words and linked once per page.
- Each claim that nobody has run is marked.
