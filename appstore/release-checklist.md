# Progressive Lift 1.0: what's left before submitting

_Updated 2026-12-12 against build 1.0 (20) on branch `release-prep`, after a read-only check of App Store Connect in the owner's browser. The owner sets the order and dates._

## State of App Store Connect (read 2026-12-12)

| Item | State |
|---|---|
| Name, subtitle, keywords, promo text, description, support URL | Done, match `listing.md` |
| Copyright | `2026 Reed Rawlings` (the in-app copyright line says "Future Selves"; both are fine) |
| Categories | Health & Fitness, secondary Productivity |
| Age rating | Done: 9+ (Health or Wellness Topics, because the app suggests weights). 4+ on OS versions earlier than 26 |
| App Privacy | Done: Data Not Collected, privacy policy URL set |
| Price and availability | Done: Free; US and UK only. "Available on Apple silicon Macs" and Apple Vision Pro are on (app not tested there) |
| App Compliance | DSA: non-trader (fine, the EU is not in availability). Not a regulated medical device |
| App Review contact | Done. "Sign-in required" is off (correct, the app has no account) |
| App Review notes | Done 2026-12-12: the text from `listing.md`, entered on the owner's yes and read back |
| Screenshots | 6 uploaded (iPhone 6.3"). iPhone Duo screenshots are not required until April 2027 |
| **Build** | **None attached.** Build 20 is VALID in TestFlight |
| Release | "Automatically release after App Review" is selected |
| Accessibility labels | Not filled in. Optional |
| Apple Developer membership | **Expires 2026-12-26.** Renew before you submit, or the app cannot go live |

## Done in the repo

- Copy that contradicted iCloud sync is fixed (listing, support FAQ, review notes); support and privacy pages are live.
- fastlane: `fastlane check` and `fastlane upload`. The upload lane now exports with the Apple account signed in to Xcode, the same way build 20 was made (2026-12-01), so it can run end to end.
- Build number 20 in all eight build configs.

## Screenshots: optional retakes

Six shots are uploaded in App Store Connect (iPhone 6.3" slot, the only iPhone size it asks for now), so screenshots do not block submission. What follows is optional polish. Build 19 changed only Settings → About and the privacy screen, and none of the six shots shows those, so nothing is out of date with the build. They don't follow the order planned in `listing.md`, though, and three planned shots don't exist (progression suggestion, rest-timer Live Activity, routines).

| Shot | Keep? | Why |
|---|---|---|
| 4-track (bench press, sets with checkmarks) | Keep, lead with it | The core "log a set" screen |
| 3-workout (today's list, PR trophy, Vol/E1RM arrows) | Keep | Shows PRs and progress at a glance |
| 2-insights | Retake | Volume trend dives at the end and PRs show a red "↓ -27%". Use a period where the trend climbs |
| 5-history | Retake | The header says "2 sets • 16 reps" while four sets are listed below, because only two were checked. Check all four first |
| 6-plates | Keep | Distinct, useful feature |
| 1-home | Drop or retake | Goals card is the empty state ("Set your first goal") and the routine card is cut off by the tab bar |

Recommended order (first three show in search results):
1. Track: "Log a set in seconds"
2. Progression suggestion, new shot (the Track screen when the app suggests a heavier weight): "Know when to add weight". If it's hard to stage, use 3-workout here
3. Rest timer Live Activity on the Lock Screen, new shot (works in the Simulator): "Rest timer on your Lock Screen"
4. Insights, retaken: "See your strength trend"
5. Workout list with PR, or Routines: "Plan your week once"
6. History or plate calculator

Captions aren't overlaid yet; whether to frame or caption them is the owner's call.

## Owner checklist

### 1. Debug build on your iPhone (creates the CloudKit Development schema). Done 2026-12-12 with `-initCloudKitSchema`; all 9 record types incl. BodyMetric
- [ ] Your iPhone is signed in to iCloud, with iCloud Drive on.
- [ ] Open `FitNotes.xcodeproj`, scheme FitNotes, Debug, run on the phone. (Demo data only seeds in the Simulator, so the phone starts empty.)
- [ ] Use every kind of record: finish onboarding; add a custom exercise; start a workout and log and check sets (with a note, RPE and a superset link); finish it; create and schedule a routine; add a goal; change a preference (units).
- [ ] Wait a minute with the app open, then in the CloudKit Console (Development) check that record types such as `CD_Exercise`, `CD_Workout`, `CD_WorkoutExercise`, `CD_WorkoutSet`, `CD_Routine`, `CD_RoutineExercise`, `CD_FitnessGoal`, `CD_UserPreferences` exist.
- Note: `BodyMetric` is in the schema, but nothing in the app creates one, so its record type won't appear this way. Fields that were empty on every saved record may also be missing. A one-off DEBUG call to the CloudKit schema initializer would create all of them; ask for it before step 2 if you want it.

### 2. Deploy the schema to Production
- [x] CloudKit Console → container `iCloud.Future-Selves.FitNotes` → Deploy Schema Changes → Production. Done 2026-12-12. Without this, TestFlight and App Store builds don't sync, and they don't show an error.

### 3. Sync test (after a new build ≥ 20 is uploaded; builds 17 to 19 predate the deploy and can be reused, but a fresh one is cleaner)
- [ ] Two devices, same Apple Account, install from TestFlight. On the first launch of the second device, the built-in exercise library shows once, not twice.
- [ ] Log a workout on device A: it appears on B. Edit a set on B and delete a set on B: both show on A.
- [ ] Log on both devices on the same day before they sync: you end up with one workout for that day, nothing lost.
- [ ] A device signed out of iCloud: the app works normally and logs workouts (the review notes now say the app works without iCloud; this test proves it).
- [ ] Upgrade over build 17 or 18 with existing workouts: after installing the new build, every workout, routine and PR is still there.

### 4. App Store Connect
- [x] Name, subtitle, keywords, promo text and description (entered 2026-11-28).
- [x] Privacy label "Data Not Collected", age rating 9+, copyright, support and privacy URLs, price Free, US and UK availability, App Review contact.
- [x] Screenshots: six uploaded. Retakes above are optional.
- [x] App Review notes from `listing.md` (entered 2026-12-12).
- [ ] Optional: turn off Mac and Apple Vision Pro availability for 1.0 (Pricing and Availability), because nobody has tested the app there.
- [x] Old Supabase project deleted (2026-11-29).

### 5. Upload
- [x] fastlane installed with Homebrew (2026-12-01).
- [x] `CURRENT_PROJECT_VERSION` is 20 in all eight build configs, committed (`0c170af`). Unit tests pass.
- [x] Build 20 uploaded 2026-12-01 and processed (VALID in App Store Connect). `fastlane upload` archived it but could not sign the export: the App Manager API key can't use the cloud-managed distribution certificate. What worked: `xcodebuild -exportArchive -allowProvisioningUpdates` with the Apple account signed in to Xcode, then `xcrun altool --upload-app` with the API key. The lane needs the same change before it can be used end to end.
- [ ] Attach build 20 (or later) to version 1.0 once the sync tests pass.

### 6. Submit
- [ ] Renew the Apple Developer membership (expires 2026-12-26).
- [ ] Merge `release-prep` into `main`.
- [ ] Click Add for Review, then Submit for Review.
