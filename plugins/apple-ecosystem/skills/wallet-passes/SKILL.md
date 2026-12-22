---
name: wallet-passes
description: Build and reason about Apple Wallet passes — pass.json structure, the fields Wallet displays, and the full SemanticTags list (Apple's page cannot be fetched). Covers which tag carries which fact, what has no tag (how many people a ticket admits), why seating is never fabricated, how Wallet decides two passes are the same, how one booking's passes are grouped (groupingIdentifier, which every multi-pass booking must carry and the app's list groups by), how to tell whether a pass reached Wallet after Apple's Add sheet closes (the sheet never says; an extension needs the entitlement), and which keys need iOS 18. Use when changing a field on a pass, placing an extracted detail, checking for a tag, debugging why Wallet does not surface a pass, making, splitting, listing or grouping several passes from one booking, or anything that depends on whether the person tapped Add or Cancel.
license: Same terms as the repository
compatibility: Describes the pass format as of iOS 18 and later. Some event-ticket semantic tags do not exist before iOS 18 and are ignored on older systems rather than rejected.
metadata:
  author: eyelock
  version: "1.2"
allowed-tools: Read Bash(make:*) Bash(swift:*) Bash(plutil:*)
---

# Wallet passes

A pass is a signed bundle. `pass.json` holds two quite different things, and
confusing them is the commonest mistake:

**Fields are what a person sees.** Primary, secondary, auxiliary and back
fields, in the order Wallet lays them out. If a steward at a gate needs to
read it, it is a field.

**Semantic tags are what the system reads.** Machine-readable metadata Wallet
and Siri use to offer the pass at the right moment and suggest actions. A
person never sees a semantic tag. Anything that must be seen has to be a
field *as well*.

[references/semantic-tags.md](references/semantic-tags.md) is the complete
tag list, with one app's emitted tags marked as an example.

## Things Apple has no tag for

The list is long and looks exhaustive, which makes the gaps surprising.

**How many people a ticket admits.** There is no `numberOfPeople`,
`quantity` or `partySize`. A booking for two on a single barcode can only be
expressed as free text in `additionalTicketAttributes`, or implied by the
length of `seats` — and the second is only honest when the document actually
states seating.

## Seating is never fabricated

A general-admission ticket has no seat. `PassBuilder` refuses to emit
`seats`, `seatSection`, `seatRow` or `seatNumber` unless the source document
states them, because a pass showing "Seat —" reads as a failure to extract
rather than as an absence, and because an invented seat number is worse than
none at a gate.

This is why an array of two empty seats is not used to express "admits two",
even though the array length would carry it.

## How Wallet decides two passes are the same pass

`passTypeIdentifier` and `serialNumber` together. Adding a pass with a serial
Wallet already holds **replaces** it rather than adding a second — which is
what makes "share the same ticket again and it updates the pass you already
have" work, and what would make two passes carrying one barcode need two
serials, and therefore look to Wallet like two independent tickets.

## One booking, several passes: `groupingIdentifier`

Passes sharing a `groupingIdentifier` are stacked together, which is how
several passes from one booking stay one thing rather than several loose
cards. **Every booking that becomes more than one pass must carry one.** It
was once missing for a whole class of booking, and nothing noticed: the
passes still worked, they just arrived as strangers.

A booking becomes several passes in two ways, and they share different things:

| How | What they share | Identifier |
| --- | --- | --- |
| Several codes in one order, one per admission | The order number | the order number |
| One code split so each person holds a copy | The code itself — there is no order number | the barcode payload |

`PassBuilder.groupingIdentifier(for:)` is the single place that decides it.
Use it; don't derive grouping anywhere else.

**The app's own list groups by the same identifier**, so the list and Wallet
always agree on what a booking is — `StoredPass.bookingKey` and
`Booking.grouping`. A pass made before the identifier was recorded falls back
to its barcode, which only split copies can share.

Grouping never replaces the serial. Each pass in a booking keeps its own, or
Wallet would keep only the last one added.

## Did the pass actually reach Wallet?

`PKAddPassesViewController` **never says whether the person tapped Add or
Cancel.** Its delegate gets `addPassesViewControllerDidFinish` either way.
Anything that depends on the answer — charging only for passes that reach
Wallet, recording a pass only once it is there — has to ask Wallet
afterwards. Two things make that answer trustworthy, and both were measured
on a device rather than assumed (iPhone Duo, iOS 27.1, October 2026).

### 1. The asking process needs the pass-type entitlement

Without `com.apple.developer.pass-type-identifiers`, `PKPassLibrary` does
**not fail**. It reports that our passes are not there, which is
indistinguishable from a true answer. The app always had the entitlement;
the extension — where most passes are built — did not, so
`WalletPasses.canAnswer` returned false there.

**An Action extension can carry it.** Adding it to the extension's
entitlements in `project.yml` and building with `-allowProvisioningUpdates`
enabled the Wallet capability on the extension's App ID; the regenerated
profile grants `<TEAM>.*`. Afterwards the extension saw all of our passes in
Wallet (seven, on the test device).

Verify what was built, not what was written — both the signature and the
profile, because either can silently lack it:

```sh
codesign -d --entitlements - --xml <App>.app/PlugIns/<Ext>.appex | plutil -p - | grep -A2 pass-type
security cms -D -i <App>.app/PlugIns/<Ext>.appex/embedded.mobileprovision \
  | plutil -extract Entitlements xml1 -o - - | grep -A3 pass-type
```

### 2. "This serial is in Wallet" is not "this pass was added"

Re-signing a pass that is already in Wallet — after editing it — reuses its
serial, because the serial comes from the barcode. Cancel the sheet, and
Wallet still holds the *older* copy under that serial. Asking only "is the
serial there?" says yes, and the person is charged for a pass they declined.

**Stamp each build** with a random value in `pass.json`'s `userInfo`, which
Wallet never displays, and compare after the sheet closes:

```swift
let inWallet = PKPassLibrary().pass(withPassTypeIdentifier: type, serialNumber: serial)
let added = inWallet?.userInfo?["build"] as? String == thisBuild
```

`userInfo` survives the round trip: `PKPassLibrary` hands back the same
value that was signed into the pass. Measured across three tries with the
same ticket, the older copy already in Wallet each time:

| Sheet | Wallet's build | This build | Verdict |
| --- | --- | --- | --- |
| Cancel | `B6D822` | `38C244` | not added — correct |
| Add | `229D04` | `229D04` | added — correct |
| Cancel | `229D04` | `10A9BF` | not added — correct |

Not exercised on the device: a pass never in Wallet, then cancelled. There
the lookup returns nil, which is the plainest of the three answers.

## Dates

`eventStartDate` and `eventEndDate` are ISO 8601 strings, and `duration` is
seconds. Wallet uses the start date for relevance, so a pass with no date
cannot surface at the right time however good the rest of it is.

## Versions

`attendeeName`, `admissionLevel`, `admissionLevelAbbreviation`,
`additionalTicketAttributes` and `entranceDescription` arrived in **iOS 18**.
Older systems ignore unknown tags rather than refusing the pass, so emitting
them is safe.
