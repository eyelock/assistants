# Setting up releases, once

Everything Apple needs before the pipeline can upload anything. It is done
once per account, takes about half an hour, and almost all of it happens in a
browser rather than here.

Identifiers below are placeholders. Substitute your own; none of the real ones
belong in this repository.

## 1. The app record

**appstoreconnect.apple.com → Apps → + → New App**

| Field | Value |
| --- | --- |
| Platforms | iOS |
| Name | the name shown on the App Store |
| Primary Language | English (U.K.) |
| Bundle ID | your app's bundle id, from the dropdown |
| SKU | anything unique and internal, e.g. `myapp-ios` |

Nothing can be uploaded until this exists.

**The store name is reserved globally, across every developer account.** If it
is taken you find out at this moment. It does not have to match the name on
the home screen — `CFBundleDisplayName` is separate — so a clash costs you a
store listing name and nothing else.

If the bundle ID is missing from the dropdown, the App ID has not been
registered at developer.apple.com. Enable every capability the app uses (App Groups, App Attest, Wallet, CarPlay and so on).

## 2. An Apple Distribution certificate

A development certificate cannot archive for the App Store, and the two are
easy to confuse because both carry the same account name.

**Xcode → Settings → Accounts → the Apple ID → the team → Manage
Certificates… → + → Apple Distribution**

Then export it *with its private key*:

**Keychain Access → login → `My Certificates` → right-click the Apple
Distribution row → Export…** → `.p12`, with a password.

> **Export from `My Certificates`, not `Certificates`.** They look almost
> identical. In `Certificates` the row is the certificate on its own, and the
> `.p12` you get has no private key in it. Nothing complains until CI, where
> the failure names neither the file nor the cause. In `My Certificates` the
> row has a disclosure triangle with the key underneath.

### Checking it without knowing the password

A PKCS#12 keeps its key in a bag whose OID is in the clear even though the key
itself is encrypted, so the file can be checked without unlocking it:

```sh
xxd -p cert.p12 | tr -d '\n' | grep -q 2a864886f70d010c0a0102 \
  && echo "private key present" || echo "NO PRIVATE KEY"
```

`1.2.840.113549.1.12.10.1.2` is `pkcs8ShroudedKeyBag`. The `…0101` variant is
an unshrouded key and is equally fine.

Or, knowing the password:

```sh
openssl pkcs12 -legacy -in cert.p12 -nocerts -noout && echo "key present"
```

## 3. An App Store Connect API key

**Users and Access → Integrations → App Store Connect API**

First time, the page offers **Request Access** rather than a key list. Only
the Account Holder can accept, and access is granted immediately — it is not
a review.

Then **Team Keys → + → App Manager**.

- **Team Keys**, not Individual Keys. An individual key carries one person's
  permissions and dies with their account; a team key belongs to the team,
  which is what CI should authenticate as.
- **App Manager**, not Admin. It is the narrowest role that can upload builds,
  manage TestFlight, and create the provisioning profiles
  `-allowProvisioningUpdates` fetches. Developer can upload but cannot manage
  testers. Admin additionally hands over users, agreements and banking.

Collect three things:

| | Where |
| --- | --- |
| Issuer ID | a UUID at the top of the page, shared by every key on the team |
| Key ID | ten characters, in the key's row, and in the downloaded filename |
| `AuthKey_XXXXXXXXXX.p8` | **downloads once, ever** |

Put the `.p8` somewhere durable — a password manager — before deleting it from
Downloads. It cannot be fetched again; losing it means revoking the key and
making another. The `.p12` is less precious, being reproducible from the
keychain.

It should be an EC P-256 key, which is what ES256 requires:

```sh
openssl pkey -in AuthKey_XXXXXXXXXX.p8 -noout && echo valid
```

## 4. Load them

Names must match `.github/workflows/release.yml` exactly; a typo produces an
empty string at run time rather than an error.

```sh
base64 -i cert.p12 | tr -d '\n' | gh secret set APPLE_DISTRIBUTION_CERT_P12
gh secret set APPLE_DISTRIBUTION_CERT_PASSWORD          # prompts
gh secret set APP_STORE_CONNECT_KEY_ID --body XXXXXXXXXX
gh secret set APP_STORE_CONNECT_ISSUER_ID               # prompts
gh secret set APP_STORE_CONNECT_PRIVATE_KEY < AuthKey_XXXXXXXXXX.p8
```

`gh secret list` shows the names and when they were set. Values cannot be read
back by anybody, which is the point and also why a typo is invisible until a
run fails.

## 5. Flip the switch

```sh
gh variable set RELEASE_ENABLED --body true
```

Deliberately separate from loading the credentials, so putting them in place
cannot start a build on its own. Until this is set the macOS half of the
release workflow does not run at all.

## 6. Become a tester

**TestFlight → Internal Testing → a group → add yourself.** As Account Holder
you are already a team member, so you qualify as an internal tester.

**Being a team member is not enough to see the app in TestFlight.** An internal tester is someone in an Internal Testing group that has the build in it, and the group is made by hand: TestFlight tab, Internal Testing, **+**, name it, tick automatic distribution for new builds, then add the testers and the build. Until that is done the TestFlight app lists nothing for this app, even though the build has processed. A second person needs an App Store Connect user first (Users and Access), and an Apple ID they will accept the invite with.

Internal testing needs **no Beta App Review**: a build is installable minutes
after processing. External testers — up to 10,000, invited by email or a
public link — need Beta App Review on the first build of each version.

**TestFlight builds are Release configuration.** There is no debug build and
Apple will not accept one. In this app that costs nothing, because diagnostics
is a runtime toggle in Settings rather than a build flag, and symbols are
uploaded so crash reports come back readable.

**Builds expire after 90 days.** TestFlight is a testing channel with a timer,
not a distribution channel.

## What happens then

A merge to main whose pull request title is `feat:` or `fix:` computes a
version, builds, uploads, and tags what shipped. `docs:`, `chore:` and `ci:`
merges produce no build.

Submitting to the App Store stays manual. See [the skill](../SKILL.md) for why,
and for what to check when a merge does not produce the build you expected.
