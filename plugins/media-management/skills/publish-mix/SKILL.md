---
name: publish-mix
description: >-
  Publish a DJ mix that is already imported (import-mix) to a website: build a
  markdown post with the tracklist from its CUE sheet, copy the MP3 and the post
  into the site project folder, and optionally run the user's own deploy
  command. Use when the user has listened to an imported mix and says it is
  good ("put it on the site", "publish the mix", "make the page for it"). Works
  with any site that takes a markdown post and an MP3 in folders; it does not
  need any particular site generator. Not for importing a new recording
  (import-mix).
allowed-tools: Bash Read
---

## Setup

Resolve paths with the setup skill's checker, which applies the plugin's one
resolution order (the `MEDIA_MGMT_*` env var first, then config.json at
`$MEDIA_MGMT_CONFIG_PATH`, default `~/.config/media-management/config.json`):

```bash
bash ../setup/scripts/check-config.sh
```

This skill needs `archive_workdir` (where import-mix staged the mix),
`site_root`, `site_assets_folder` and `site_content_folder`. It reads the
optional `mix_artist`, `mix_album`, `mix_genre`, `mix_title_prefix`,
`mix_post_tags`, `mix_post_intro` and `site_deploy_command`. If a needed key is
`missing`, ask the user for it or run the `setup` skill; never guess a path.
When the user names a folder explicitly, use that folder.

Scripts are in `scripts/` relative to this skill directory. Run each as one
call by its absolute path.

## Scripts

- **`build-mix-post.sh <cue> --id ID --date ISO --out FILE [options]`**: write
  the markdown post from the CUE sheet. Never overwrites.
- **`publish-mix.sh <mp3> <post> --site D --assets REL --content REL [--dry-run]`**:
  copy the MP3 and the post into the site folder. Never overwrites; never
  builds or deploys. Run `--help` on either.

## Workflow

**Step 1: Find the imported mix**
The mix must already be imported. Its files are in the archive:
`$ARCHIVE_WORKDIR/mp3/<artist>/<album>/<id>.mp3` and
`$ARCHIVE_WORKDIR/wav/<artist>/<album>/<id>.cue`. If they are not there, say so
and offer `import-mix`; do not encode anything here. Publish from the archived
MP3, so the file on the site is exactly the one the user listened to.

**Step 2: MANDATORY confirmation: STOP AND ASK USER**
Ask whether they have listened to it and want it published. **Do not proceed
without a yes.** Publishing is the point where it becomes public.

**Step 3: Gather the post details**
- **Subtitle**: ask for it. The CUE sheet only carries the id, so never invent
  one; if the user has none, the id is used.
- **Date**: the recording date. Use the recorded time `import-mix` showed, or
  ask; use today's date only if the user says so.
- Confirm title prefix, intro, tags and genres from `mix_title_prefix`,
  `mix_post_intro`, `mix_post_tags`, `mix_genre`; ask for any not configured.

**Step 4: Build the post and show it**
Write it to a temp file, not into the site yet:
```bash
bash scripts/build-mix-post.sh "$CUE" --id "$ID" --date "$DATE" --subtitle "$SUBTITLE" \
  --title-prefix "$PREFIX" --intro "$INTRO" --tags "$TAGS" --genres "$GENRES" \
  --out "$WORK/$ID.md"
```
Read the file and show it, especially the tracklist. Fix any track the user
points out by editing the temp file, and ask them to approve it.

**Step 5: Preview, then copy**
```bash
bash scripts/publish-mix.sh "$MP3" "$WORK/$ID.md" --site "$SITE_ROOT" \
  --assets "$SITE_ASSETS_FOLDER" --content "$SITE_CONTENT_FOLDER" --dry-run
```
Exit 6 is the expected result; show `will_copy`. Exit 4 later means a file is
already there: stop and tell the user rather than forcing. Then run it without
`--dry-run`.

**Step 6: Deploy: only with a yes**
If `site_deploy_command` is not set, report that the files are in place and
stop: the user deploys their own way. If it is set, show the exact command and
the folder it runs in (`site_root`) and ask for confirmation. **Do not run it
without a yes.** Run it from `site_root`, report its result, and never run a
different or more public target than the one configured.

**Step 7: Report**
List what was copied and whether it was deployed. Do not commit to git or touch
anything else in the site.
