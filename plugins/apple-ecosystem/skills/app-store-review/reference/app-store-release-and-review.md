# App Store releases, submission and review

*General guidance, not yet proven in a real submission. Confirm against Apple's current documentation, and promote items with evidence.*

## Distribution routes, from lightest to heaviest

| Route | Who | Needs |
| --- | --- | --- |
| Development install | You and registered devices | Cable or wireless install, Developer Mode on the phone, a development profile. No store checks |
| TestFlight internal | Up to 100 members of your App Store Connect team | A processed build. No review. Testers must be added under Users and Access |
| TestFlight external | Up to 10,000 by email or public link | First build of a version needs Beta App Review |
| App Store | Everyone | Full App Review, listing, privacy details, compliance answers |

**What internal testing does not need:** screenshots, a description, keywords, a privacy policy URL, age rating, App Review information. Those belong to the App Store listing and to external testing. The per-build export-compliance question is skipped when the app sets `ITSAppUsesNonExemptEncryption` to `false`.

**What external testing does need** (so Beta App Review can start): a beta app description, a feedback email, contact details including a phone number, and short review notes. These are typed into Apple's form only, never into the repository. The first build of each version is reviewed; it is usually quick but not guaranteed, so start it early when there is a deadline.

Pick the lightest route that reaches the audience. A gift or family test usually only needs internal TestFlight, or a development install on a phone you can plug in.

## Before the first submission

- **App record** exists in App Store Connect with the final bundle id. The bundle id cannot be changed later.
- **Signing**: distribution certificate and App Store profile. Automatic signing can create development certificates as a side effect; clean up stale ones so you do not hit certificate limits.
- **Compliance questions**: export compliance (set `ITSAppUsesNonExemptEncryption` in Info.plist when the answer is no, to skip the prompt on every build) and content rights.
- **Privacy**: the privacy nutrition label, a privacy policy URL, and a privacy manifest where the SDKs you use require one. Required-reason APIs need declared reasons.
- **Listing**: name, subtitle, description, keywords, screenshots for each required device size, support URL, age rating, category.
- **Capabilities**: each one the app uses is enabled on the App ID *and* present in the built entitlements.
- **Minimum OS and device family** match what you actually tested.

## Common review rejection themes

- **Crashes or broken flows** on the reviewer's device. Test the exact build you submit, fresh install, no sign-in history.
- **Placeholder content** or features that are visibly unfinished.
- **Login required with no demo account**: provide review credentials, or avoid forcing sign-in.
- **Permission prompts** without a clear purpose string, or asking early without context.
- **Metadata mismatch**: screenshots or description claiming things the app does not do.
- **Missing privacy information** or tracking without the required disclosure.
- **Content you do not hold rights to.** For an app that plays media, say where the content comes from and that you may distribute it.
- **Entitlements or capabilities declared but unused**, or used without the approval they need (CarPlay, for example, needs Apple's entitlement approval before any CarPlay scene ships).

When rejected: read the guideline number in Resolution Center, answer there, and resubmit. Do not re-upload a new binary if only the metadata needs a change.

## Release hygiene

- One tag per shipped build, made by the pipeline, not by hand.
- The release pipeline should be idempotent about versions: refuse to reuse a build number.
- Keep a short "what to test" note per TestFlight build; testers read it.
- Phased release and manual release gate are worth turning on for the first public version.
- Keep an App Store Connect API key (key id, issuer id, private key) as CI secrets only. The private key can be downloaded once; losing it means issuing a new one.
