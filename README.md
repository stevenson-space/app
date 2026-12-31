# Stevenson Space

iOS bell-schedule app for Adlai E. Stevenson High School (D125). One glance answers:
**what period is it, how long until it changes, and what's next** — especially on the
days the normal times are wrong (Late Arrival, assemblies, e-learning days).

Developed by [Shankar Krishnamurthy](https://github.com/ShankarK2009)
 and [Rishabh Sinha](https://github.com/RishabhSinha2009).

Stevenson Space is an independent app. It is not affiliated with or endorsed by
Adlai E. Stevenson High School.

The full app name and App Store listing name are **Stevenson Space**. The Home
Screen icon uses **SHS Space**. Set the **Name** field in App Store Connect to
`Stevenson Space`; it is separate from the installed app's display name.
[App Store name](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information/),
[Home Screen display name](https://developer.apple.com/documentation/bundleresources/information-property-list/cfbundledisplayname).

The bundle identifiers, App Group, Keychain service, and `stevenson-space` URL
scheme retain their existing values so the name change preserves app identity
and access to saved data. The target rename did change the Swift module name
(`Stevenson_Space_Companion_App` → `Stevenson_Space`) and the executable name.
Nothing persisted depends on either today; keep it that way, or pin
`PRODUCT_MODULE_NAME`, before storing module-qualified type names such as
`NSKeyedArchiver` class names.

## Architecture

```text
Packages/ScheduleKit/          Schedule logic and shared presentation helpers.
  Sources/ScheduleKit/
    Models/                    PeriodID, DayKey, Block, BellSchedule, UserConfig, DayTimeline…
    Catalog/                   Bundled bell tables + school-year boundaries
    Parsing/                   Day-type map and lunch menu parsers for the website API
    Resolution/                resolveDay(...) priority chain + momentState(at:)
    Sync/                      Day-type map and lunch fetches (ETag), last-good cache semantics
    Storage/                   App Group store + read-only widget snapshot + Keychain SecretStore
    Presentation/              Shared role colors, emoji, and time formatting
    Widgets/                   Pure seven-day timeline planner
    Notifications/             Pure NotificationPlanner (56 alerts + 1 refresh reminder)
    Resources/                 bell-schedules.json
  Tests/ScheduleKitTests/      The quality gate — run with `swift test`
Packages/StudentIDKit/         Student ID logic — no UI.
  Sources/StudentIDKit/
    Code39.swift               Encoder; Code39Decoder is the reader
    Code39Layout.swift         Pixel-snapped sizing so bars stay scannable
    StudentIDExtractor.swift   Screenshot → barcode, name, grade, year, photo
    StudentIDCard.swift        The model; its initializer is internal by design
    StudentIDPhotoStore.swift  The cropped headshot, on disk with complete file protection
  Tests/StudentIDKitTests/     Includes a Vision round-trip on rendered symbols
Stevenson Space/               SwiftUI app target: onboarding, Home, Lunch, ID, Settings
ScheduleWidgets/              Schedule and lunch widgets; Control Center controls
```

Two pure functions are the heart of everything; the app and widgets must go through them so all surfaces agree:

```swift
resolveDay(day, inputs:)          // date → personalized DayTimeline
momentState(at: now, in: timeline) // instant → what's happening right now
```

**Resolution priority:** manual override → remote JSON map → outside-school-year
(never defaults to Standard) → bundled break ranges → weekend → Standard weekday
(by design, not a guess). All date math in `America/Chicago` via calendar
components — never `+24h` arithmetic (DST-safe).

## First-run onboarding

A new install opens on the last three seconds before a bell. The bell strikes,
and the same light becomes every scene that follows until it lands on Home as
the real countdown dial. Three scenes show what the app does, two make it the
student's own, and four show where those classes turn up outside the app, before
all four gather into a grid. The app works with no setup at all (the bell tables
are bundled), so every answer only personalizes. It ends on Home, or on the ID
tab if the student asked to add theirs. The bar at the top shows those as three
stages: Discover, Personalize and Explore. **Skip**, there from the first frame,
goes on to the next stage, or from the last one to the app.

1. **The countdown** — the present moment during school, or a moment of the
   next school day when school is out.
2. **The day** — a bell schedule as curtains of light, one per period. Drag
   across it to read each period's times, which it first does by itself; tap
   another schedule to see it move.
3. **The ID** — an invented barcode that the beam reads once by itself, or a
   finger can scan, and an offer to open the ID tab at the end.
4. **Lunch** — tap the world for 4th, 5th or 6th, then how much of it is lunch
   and what the other half is. The answer is one `LunchPlacement` (ScheduleKit),
   saved as it is chosen.
5. **Classes** — type a name and pick a match from Stevenson's own courses
   (`CourseCatalog` in ScheduleKit, which knows "apush" and "calc bc"), or keep
   what was typed. The light forms the class's emoji. Rooms are optional, and any
   period can be free, skipped or gone back to. **Next** on the keyboard goes on
   to the next period and stays up; a swipe down puts it away.
6. **Widgets** — a phone drawn in light: the widgets drop onto its Home Screen,
   then it turns into the Lock Screen.
7. **Controls** — where the three controls can go, on a phone of light again: they
   land in Control Center, travel to the Lock Screen's corners, then the phone
   turns to show its side, where they take turns on the Action button. Swipe to
   put another one on it.
8. **Siri** — a voice of light goes round five App Shortcut phrases with the app's
   own answers. Asked for the student ID, it becomes the barcode.
9. **Notifications** — a bell swings and rings as one drops in, over the same
   choices as in Settings: how long before a class ends, and what time the night
   before and the morning of a special day. The example is one the choice would
   send. Tap the bell to ring it again.
10. **The grid** — those four at once, a tile each. A tile shows its scene again,
   which then leads back to the grid.

Scenes 6 to 10 use `SampleClass`: the student's first named class, or 2nd period
if they named none, a few minutes before its bell.

It never asks for an account, a name, an email, or a location. Notification
permission is requested only when a student taps **Turn on notifications**, and the
student ID is left to its own tab because it needs a screenshot nobody has to
hand. Settings → About → **Guided Setup** plays it all again.

The light is one Metal view (`Features/Onboarding/Light/`) that stays up behind
the scenes. `LightStage` decides what it should be and moves it there on its own
clock; `OnboardingLight.metal` computes every mote's place from its number, so
nothing is stored between frames; `LightRenderer` draws it, with half the motes
in Low Power Mode or when the phone is hot. Labels laid over the light use the
same coordinates as the shader, so a formation that moves there has to move in
its scene too. The opening countdown is skipped for VoiceOver.

With Reduce Motion on, the same show plays, sound and haptics included, but
nothing travels, spins, zooms or blurs: each picture fades out where it was as
the next fades in where it will be, and light only glows and shimmers in place.
`LightStage.isCalm` and `motion(u)` in the shader are the switch. The App
Store's Reduced Motion label depends on this, so a new effect needs a calm
version too.

`OnboardingFeel` plays the haptics, which swell as the light moves and land when
it settles, and a synthesized bell: a soft C major chord. The bell obeys the
silent switch and mixes with other audio; `playsSound` there turns it off for
good without touching the haptics.

Onboarding stands in for the tabs in `RootView` rather than covering them; the
screens are in `Stevenson Space/Features/Onboarding/`. Whether it is still owed
is one flag in the App Group store, `sk.onboardingCompleted`, decided the first
time `SharedStore.needsOnboarding()` is asked: an install that already holds
schedule data predates onboarding and is marked complete without seeing it, and
a new one is marked as waiting before its first sync can make it look used. A
widget link, a shortcut, or Siri asking for a screen hides onboarding for that
session without completing it. A student ID survives a reinstall in the
Keychain; onboarding still runs, without the offer to add one.

**Testing a fresh install in the Simulator:** deleting the app is not enough.
The Simulator keeps the App Group container, the Keychain, and the notification
permission after an uninstall, so the reinstalled app looks like an existing
install and skips onboarding. Clear them by hand, then install and launch:

```sh
xcrun simctl uninstall <device> space.stevenson.ios
xcrun simctl shutdown <device>
find ~/Library/Developer/CoreSimulator/Devices/<device>/data/Containers/Shared/AppGroup \
  -name group.space.stevenson.shared.plist -delete
xcrun simctl boot <device>
xcrun simctl keychain <device> reset   # skip this to keep a saved student ID
```

The notification permission is not reset by any of this; use a simulator that
has never been asked to see the system prompt.

## The Home tab

Home shows today's timeline with a countdown card that stays pinned while the
schedule scrolls. The day picker steps a day at a time or jumps to any date in
the school years the catalog knows, so students can check tomorrow's (or next
week's) schedule before it arrives.

## Schedule widgets

Small, medium, and large Home Screen widgets plus circular, rectangular, and inline
Lock Screen widgets show personalized periods, passing, and the next school day.
All but the inline widget count down with bounded system timers; the inline one,
beside the Lock Screen date, names the next bell's time.
They read the app's last successful cache through the App Group; no additional
networking is required. See [widget behavior and validation](docs/schedule-widgets.md).

## The Lunch tab

A week strip (Monday–Friday) over the menu for the chosen day. It opens on the
first day from today that has a menu, so on a weekend it opens on Monday.

The menus come from the website's API (`/api/v1/lunch.json`), which publishes one
menu per school day in a rolling window: a week behind the day the site was built
and three weeks ahead. The website resolves its own rotation, so the app does no
rotation math and carries no rotation dates. It looks each day up, leaves out the
kitchen's placeholder dishes, and applies its own calendar on top, so a student's
overrides still decide whether lunch is served.

No menu ships with the app. Until the first download the tab shows a loading
state, and a retry if the download failed. A response that fails validation never
replaces the last good menus, and days beyond the published window have no menu
until a later refresh brings them in.

The **Lunch Menu** widget offers a configurable small size for one station and
a large size showing all six categories. Both sizes share the app’s menu
cache and serving-day rules. See [lunch widget behavior](docs/lunch-widgets.md).

## The ID tab

The school stopped issuing physical IDs, so a student imports one screenshot of
the Infinite Campus Student Profile page. The app reads the Code 39 barcode, the
name, grade, and school year, crops the photo, and redraws the ID as a card whose
barcode is re-encoded from the same payload the school issued.

Two rules shape the code. **Nothing is typeable**: `StudentIDCard`'s initializer
is internal to StudentIDKit, so the only source of a name or number is
`StudentIDExtractor`, and the decoder re-validates stored values. And **the card
does not follow dark mode**: a printed card does not invert, and the barcode has
to stay black on white to scan.

Vision cannot create its barcode or face detectors in the iOS Simulator, so
StudentIDKit carries its own Code 39 reader and a geometric photo finder and
falls back to them. That keeps the feature testable and usable off-device, and
covers a device where Vision declines a symbol.

The source screenshot is never stored — only the extracted fields and the
cropped photo. The fields live in the Keychain (`sk.studentID`,
`WhenUnlockedThisDeviceOnly`: unreadable while locked and not migrated to another
device when restoring a backup, but restorable to the same device), and the
photo is a file in Application Support with complete file protection. The photo
is not excluded from Apple device backups and may be backed up depending on the
user’s settings; file protection does not prevent backup. See the
[privacy policy](docs/privacy-policy.md) for the user-facing explanation. Older
builds kept the card in `UserDefaults`; `SharedStore` moves it to the Keychain on
launch and deletes the plaintext copies only once the Keychain write succeeds.

## Feedback

**Settings → Questions & Feedback** opens the public iOS app board in
Safari inside the app. The app does not sign you in automatically.
Guests can browse, vote, comment, and post. To categorize a post, tap
**Submit feedback**, then tap the board name. Choose **Bugs & Issues** for
problems like an incorrect schedule or a missing menu, or **Feature Requests**
for new ideas and improvements. Posts and comments are public.

The app and website use separate UserJot workspaces. Each has two public
boards, which fits the [Free plan](https://feedback.userjot.com/help/articles/plans-and-pricing-guide).
Use the website feed when adding feedback to stevenson.space.

| Product | All posts | Report a problem | Suggest a change |
| --- | --- | --- | --- |
| iOS app | [All feedback](https://shs-space-ios.userjot.com/feedback) | [Bugs & Issues](https://shs-space-ios.userjot.com/feedback/bugs-issues) | [Feature Requests](https://shs-space-ios.userjot.com/feedback/feature-requests) |
| Website | [All feedback](https://shs-space.userjot.com/feedback) | [Bugs & Issues](https://shs-space.userjot.com/feedback/bugs-issues) | [Feature Requests](https://shs-space.userjot.com/feedback/feature-requests) |

## Data sources and the yearly update runbook

1. **Bell tables** (`Packages/ScheduleKit/Sources/ScheduleKit/Resources/bell-schedules.json`)
   — bundled, ship with the app. If the school changes bell times, edit this file
   and ship an update. The test suite checks block ordering and A/B tiling on every run.

2. **School-year boundaries** (`Packages/ScheduleKit/Sources/ScheduleKit/Models/SchoolYear.swift` →
   `SchoolYearCatalog`) — bundled Swift constants. **Each year, append the new
   `SchoolYear`** (first/last day, winter/spring break ranges, labeled days like
   Freshman Orientation). Outside these bounds the app shows Summer Break instead
   of guessing Standard.

3. **Day-type map** — live from the website's API:
   `https://stevenson.space/api/v1/schedule-dates.json`. The website's build
   generates the API (`ingest/api.ts` in `stevenson-space/shs`) from the same
   `schedule-dates.json` the website reads, and serves the map under
   `scheduleDates` inside an envelope of build metadata. It lists
   only exceptions (`Late Arrival`, `Activity Period`, `PM Assembly`,
   `No School`, `Asynchronous`). Unlisted in-session weekdays
   are Standard. Ranges use `"12/17/2026-12/18/2026"`. A weekend inside a range
   stays a weekend unless the range is `No School`; to schedule a weekend, list
   that date on its own. The app refetches with ETag on launch/foreground
   (throttled to 1 h after a successful check, 5 min after a failed one) and
   always keeps the last good copy if a fetch or parse fails.
   The site is rebuilt nightly, which restamps the file; a refresh counts as a
   change only when the dates differ.

4. **Lunch menu** — live from `https://stevenson.space/api/v1/lunch.json`,
   refetched with ETag on the same throttle (which applies only while there
   is a menu to show). **Nothing in the app needs a yearly update**: the
   rotation, its date range, and the semester switch live in the website
   (`src/data/lunch-rotating/` and `src/utils/food/rotating-map.ts`), and the
   API serves the resolved days. The window slides forward with each nightly
   build, so the cache holds about three weeks of menus from the last time the
   app was opened. Past that, the Lunch tab and widget report the menu as
   unavailable until the next refresh.

The app only fetches from `stevenson.space` (`SharedStore.allowedHosts`),
redirects included. The API's `signature.json` and `schedules.json` are not
used: each feed is already one small conditional request, and the bell tables
stay bundled (item 1).

Home and Lunch stay quiet about data freshness until their respective feed has
gone two days without a successful update check. A successful check clears
the reminder even when the data is unchanged. Installs that have never synced
get the same grace period from their first attempt; failed retries do not reset
it. Reminders offer **Check for Updates**, which bypasses the usual throttle,
and show a short failure message only after a student requests a check. Automatic
checks keep the reminder hidden while they run. Reminders use the real clock,
independent of the selected date or DEBUG time travel, and update at the two-day
deadline. Future timestamps cannot suppress a reminder after a clock correction.

## Development

- Logic tests (fast, no simulator): `swift test --package-path Packages/ScheduleKit`
  and `swift test --package-path Packages/StudentIDKit`
- App build: `xcodebuild -scheme "Stevenson Space" -destination 'generic/platform=iOS Simulator' build`
  Onboarding's shader needs Xcode's Metal Toolchain, a separate download:
  `xcodebuild -downloadComponent MetalToolchain`.
- **Time travel**: DEBUG builds have a Developer section in Settings — jump the
  app clock to any instant or use one-tap scenarios (Late Arrival, async
  days, breaks…). A purple banner shows whenever the clock is shifted.
- Pending-notification inspector: Settings → Developer — Notifications.

## Shortcuts, Siri, and controls

Eight actions open the student ID scanner or a selected tab, and return the
current class/period, next class, schedule, schedule type, and lunch menu.
Class results expose names, periods, saved rooms, and times to subsequent
Shortcuts actions.

Three controls (**Student ID**, **Schedule**, and **Lunch Menu**) open the
same screens from Control Center, the Lock Screen, or the Action button, with
no shortcut to build. See [implementation, Apple references, and validation](docs/app-intents.md).

## Deferred (architecture is ready for them)

Live Activities and Dynamic Island remain deferred. Their requirements and the
suspended-transition prerequisite are recorded in [the widget notes](docs/schedule-widgets.md).
BGAppRefresh and the ICS hint layer are also deferred.
