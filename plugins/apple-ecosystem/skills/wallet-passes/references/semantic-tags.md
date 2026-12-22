# Apple Wallet semantic tags

The complete `SemanticTags` object, transcribed from Apple's documentation.

**Transcribed because it cannot be fetched.** The documentation page renders
client-side, so fetching it returns a title and nothing else. There is an
undocumented JSON endpoint behind it, which works today and is not a contract.
Two attempts were wasted on this before the list was written down here.

Source: `developer.apple.com/documentation/walletpasses/semantictags`.
Available iOS 12.0+, with several event-ticket keys added in 18.0.

## Example: what one event-ticket app emits

| Tag | From |
| --- | --- |
| `eventName` | the extracted title |
| `venueName` | the extracted venue |
| `eventStartDate` `eventEndDate` | the extracted date, and duration if stated |
| `admissionLevel` | admission type, such as VIP |
| `attendeeName` | ticket holder, when the document names one |
| `orderNumber` `confirmationNumber` | the references printed on the booking |
| `performerNames` | when the document names any |
| `seats` | only when the document states seating |

Deliberately absent: seating is never fabricated for a general-admission
ticket, which is why an array of empty seats is not used to carry a count.

## There is no key for how many people a ticket admits

Checked against the full list below. No `numberOfPeople`, `admitCount`,
`quantity`, `partySize` or equivalent exists. The nearest options:

- **`seats`** is an array, so its *length* implies a count — but only
  honestly when the document actually states seating.
- **`additionalTicketAttributes`** is free text, described by Apple as
  "additional ticket attributes that other tags or keys in the pass don't
  include". This is the intended home for it.
- **A visible field** on the pass front, because a count matters to the
  person at the gate reading it, and no semantic tag is ever read aloud to a
  steward.

## Event tickets

| Key | Type | Meaning |
| --- | --- | --- |
| `additionalTicketAttributes` | localizable string | Attributes no other tag covers |
| `admissionLevel` | localizable string | General admission, VIP, and so forth |
| `admissionLevelAbbreviation` | localizable string | GA, VIP |
| `attendeeName` | localizable string | The person the ticket admits |
| `entranceDescription` | localizable string | Long description of entrance information |
| `eventName` | localizable string | Full name of the event |
| `eventType` | string | `PKEventTypeGeneric`, `LivePerformance`, `Movie`, `Sports`, `Conference`, `Convention`, `Workshop`, `SocialGathering` |
| `eventStartDate` `eventEndDate` | ISO 8601 string | When it starts and ends |
| `eventStartDateInfo` | `EventDateInfo` | Structured information about the start |
| `duration` | number | Seconds. Also used for transit |
| `genre` | localizable string | Such as classical |
| `performerNames` | [localizable string] | Performers and opening acts, most significant first |
| `artistIDs` `albumIDs` `playlistIDs` | [localizable string] | Apple Music persistent IDs |
| `seats` | [`Seat`] | One object per seat. Also used for transit |
| `silenceRequested` | boolean | Whether the device stays silent during the event |
| `tailgatingAllowed` | boolean | Whether tailgating is permitted |
| `wifiAccess` | [`WifiNetwork`] | Networks associated with the event. Any pass type |

## Venue

| Key | Type | Meaning |
| --- | --- | --- |
| `venueName` | localizable string | Full name |
| `venueLocation` | `Location` | Coordinates, for the map |
| `venueRegionName` | localizable string | City or hosting region |
| `venueRoom` | localizable string | Room the event takes place in |
| `venuePhoneNumber` | localizable string | For enquiries |
| `venueEntrance` | localizable string | Full entrance name, such as Gate A |
| `venueEntranceDoor` `venueEntranceGate` `venueEntrancePortal` | localizable string | The specific door, gate or portal |
| `venueOpenDate` | ISO 8601 string | When the venue opens, if no more specific tag applies |
| `venueDoorsOpenDate` `venueGatesOpenDate` | ISO 8601 string | Doors and gates |
| `venueCloseDate` | ISO 8601 string | When it closes |
| `venueBoxOfficeOpenDate` `venueFanZoneOpenDate` `venueParkingLotsOpenDate` | ISO 8601 string | Box office, fan zone, parking |

## Sports

`sportName`, `leagueName`, `leagueAbbreviation`, `homeTeamName`,
`homeTeamLocation`, `homeTeamAbbreviation`, `awayTeamName`,
`awayTeamLocation`, `awayTeamAbbreviation` — all localizable strings, sports
tickets only.

## Boarding passes, any kind

| Key | Type | Meaning |
| --- | --- | --- |
| `boardingGroup` `boardingSequenceNumber` `boardingZone` | localizable string | Boarding order. Do not include the word "zone" |
| `confirmationNumber` | localizable string | Booking or reservation number |
| `transitProvider` | localizable string | The company |
| `transitStatus` | localizable string | On Time, Delayed |
| `transitStatusReason` | localizable string | Why, such as Thunderstorms |
| `vehicleName` `vehicleNumber` `vehicleType` | localizable string | The vessel boarded |
| `ticketFareClass` | localizable string | Saver, Economy, First. Shows as a badge |
| `priorityStatus` | localizable string | Gold, Silver |
| `securityScreening` | localizable string | Such as Priority |
| `membershipProgramName` `membershipProgramNumber` `membershipProgramStatus` | localizable string | Loyalty programme |
| `carNumber` | localizable string | Passenger car, rail only |

## Airline

`airlineCode`, `flightCode`, `flightNumber` (number),
`departureAirportCode`, `departureAirportName`, `departureTerminal`,
`departureGate`, `destinationAirportCode`, `destinationAirportName`,
`destinationTerminal`, `destinationGate`.

`passengerName` is `PersonNameComponents`. `passengerCapabilities` is a list
from `PKPassengerCapabilityPreboarding`, `PriorityBoarding`, `Carryon`,
`PersonalItem`, `LapInfant`. `passengerAirlineSSRs`,
`passengerServiceSSRs` and `passengerInformationSSRs` are IATA SSR arrays.

`internationalDocumentsAreVerified` (boolean) shows a badge carrying
`internationalDocumentsVerifiedDeclarationName`, such as DOCS OK.

## Rail

`departureStationName`, `departurePlatform`, `destinationStationName`,
`destinationPlatform`, `carNumber`. Do not include the word "platform".

## Dates, times and locations

`originalDepartureDate` `originalBoardingDate` `originalArrivalDate` are the
schedule; `currentDepartureDate` `currentBoardingDate` `currentArrivalDate`
are the updated times, set only when they differ.

`departureLocation` and `destinationLocation` are `Location` objects — use
precise coordinates, such as the specific gate. `departureLocationDescription`
and `destinationLocationDescription` are short text, such as
"London, Heathrow". `departureCityName` and `destinationCityName` are the
display names. `departureLocationTimeZone` and `destinationLocationTimeZone`
are IANA names, such as `America/Chicago`.

`departureLocationSecurityPrograms`, `destinationLocationSecurityPrograms` and
`passengerEligibleSecurityPrograms` take
`PKTransitSecurityProgramTSAPreCheck`, `TSAPreCheckTouchlessID`, `OSS`, `ITI`,
`ITD`, `GlobalEntry`, `CLEAR`. A programme only appears in the interface when
it is in the passenger's eligible list *and* in at least one of the location
lists.

`loungePlaceIDs` holds MapKit Place IDs for provider lounges.

## Money, and any pass type

| Key | Type | Meaning |
| --- | --- | --- |
| `totalPrice` | `CurrencyAmount` | Total for the pass. Any pass type |
| `balance` | `CurrencyAmount` | Redeemable balance. Store cards only |

## Worth remembering

Semantic tags are **machine-readable metadata**, not display. Wallet and Siri
use them to offer the pass at the right moment and suggest actions; a person
never reads them. Anything that has to be seen must also be a field.

Several event-ticket keys — `attendeeName`, `admissionLevel`,
`additionalTicketAttributes`, `entranceDescription` — arrived in **iOS 18**.
They are ignored rather than rejected on older systems.
