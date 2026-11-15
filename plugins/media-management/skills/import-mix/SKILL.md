---
name: import-mix
description: >-
  Import a DJ mix recorded in DJ software (a WAV + CUE sheet) into Apple Music
  and the NAS: encode a tagged 320k MP3, stage the WAV, CUE and MP3 to the
  archive, and add the MP3 to Apple Music, refusing a mix that is already
  imported. Use when the user has just recorded or finished a mix ("I did a
  mix", "import my latest recording", "get my set into Apple Music") or can't
  find where a recording went. Stops after the import so the user can listen;
  it never touches a website (publish-mix does that). Not for purchases
  (process-album) or CDs (rip-cd).
allowed-tools: Bash Read
---

## Setup

Resolve paths with the setup skill's checker, which applies the plugin's one
resolution order (the `MEDIA_MGMT_*` env var first, then config.json at
`$MEDIA_MGMT_CONFIG_PATH`, default `~/.config/media-management/config.json`):

```bash
bash ../setup/scripts/check-config.sh
```

This skill needs `library_import`, `library_storage` and `archive_workdir`
(required) and `mix_recordings` (the folder the DJ software records to). If a
required key is `missing`, stop and run the `setup` skill rather than guessing a
path. If `mix_recordings` is missing, ask the user for it; when the user names a
folder, use that folder. The tag defaults `mix_artist`, `mix_album`,
`mix_genre` and `mix_grouping` are optional and come from the same checker.

Scripts are in `scripts/` relative to this skill directory. Run each as one
call by its absolute path; they print JSON to stdout and progress to stderr.

## Scripts

- **`find-mixes.sh <recordings_folder>`**: list the WAV recordings (searched
  recursively), newest first, with each mix's id, CUE sheet and track count.
- **`check-mix-imported.sh <id> [--library D] [--archive D] [--site D] [--apple-music]`**:
  has this mix been imported already? Exit 3 means yes.
- **`import-mix.sh <wav> --id ... --artist ... --album ... --archive D --import D [options]`**:
  encode, tag, stage, hand to Apple Music. `--dry-run` prints the plan and
  writes nothing.
- **`set-mix-grouping.sh <id> <album> <grouping>`**: set Grouping on the
  imported track in Apple Music (an MP3 file can't carry it for Apple Music).
  Run `--help` on any of them.

## Workflow

**Step 1: Find the recording**
```bash
bash scripts/find-mixes.sh "$MIX_RECORDINGS"
```
Show the list (id, tracks, size, recorded). With one new recording, confirm it
is the one; with several, ask which. If the user only wanted to know where a
recording went, give the path and stop. Never move, rename or delete the recording.

**Step 2: Is it already imported? (the duplicate guard)**
```bash
bash scripts/check-mix-imported.sh "$ID" --library "$LIBRARY_STORAGE" --archive "$ARCHIVE_WORKDIR" --apple-music [--site "$SITE_ROOT"]
```
Pass `--site` only when `site_root` is set. Exit 3 means it is already
imported: show what was found and **stop**. Do not offer `--force` unless the
user asks to re-import and says why; a re-import never overwrites a file, so
anything that exists must be dealt with by the user first. If `skipped` lists
`apple-music: Music is not running`, tell the user and offer to open Music
before the check, since that is the one place a mix imported on another day
shows up.

**Step 3: MANDATORY tag confirmation: STOP AND ASK USER**
Show the tags the mix will get and ask the user to confirm or change each:
title (the id), artist, album, genre, year (from the recording), and the
grouping to set in Apple Music afterwards. There is no track number unless the
user asks for one. Take defaults from `mix_artist`, `mix_album`, `mix_genre`,
`mix_grouping`; ask for any that are not configured and never invent one. **Do not proceed without
confirmation.**

**Step 4: Preview**
```bash
bash scripts/import-mix.sh "$WAV" --id "$ID" --artist "$ARTIST" --album "$ALBUM" \
  --genre "$GENRE" --archive "$ARCHIVE_WORKDIR" \
  --import "$LIBRARY_IMPORT" --library "$LIBRARY_STORAGE" --apple-music --dry-run
```
Exit 6 is the expected result of a dry run. Show `will_write`.

**Step 5: Import**
Run the same command without `--dry-run` and with `--wait 60`. A 1-hour mix
takes about a minute to encode: run it in the background if needed.
Exit codes: 3 already imported (stop), 4 a destination exists (nothing was
overwritten; tell the user which), 5 encoding or copying failed (the archive
copies may be in place; say which).

**Step 6: Set the grouping**
Only when `picked_up` is `true` and a grouping was confirmed:
```bash
bash scripts/set-mix-grouping.sh "$ID" "$ALBUM" "$GROUPING"
```
Exit 3 means Apple Music does not hold exactly one track of that name and album
yet (it may still be ingesting: wait a few seconds and retry once); nothing was
changed. It only edits that library entry and never removes anything.

**Step 7: Verify and hand over: STOP**
Check `picked_up` is `true` (if `false`, Apple Music is probably not running)
and that the archive paths in the output exist. Tell the user:
> The mix is in Apple Music and staged to the NAS. Listen to it, and when you
> are happy say so and I'll put it on the site.

Do **not** publish, copy to a site or deploy from this skill.
