# Manual Android Test Checklist

Use this checklist only after downloading the debug APK artifact from the latest successful GitHub Actions run.

Home’s **Daily quest** uses saved or loaded GitHub data. Progress uses
  the same daily evidence: waiting text is distinct from an observed zero,
  and saved quest completions remain visible. Home announces changes to the
  confirmed completion count when evidence is available. For the offline
review, expand **Today’s quest details** and verify the requirements remain
readable at maximum font size; unavailable sources must not show fabricated
progress. After a local date change, background and reopen the app and verify
that the same panel evaluates the new day without requesting another refresh.

## Build configuration preflight

The public CI debug APK deliberately has no live Firebase or GitHub identity
configuration. It supports the local preview and the credential-free emulator
regression only. For a live check, build the **exact review SHA** in a separate
local checkout or approved trusted runner using a dedicated Firebase test project:

1. Enable Firebase email/password in that test project. Create a test account
   and provide the matching Android `google-services.json` locally (gitignored).
2. Set up a GitHub OAuth App with Device Flow enabled. Its public client ID is
   passed at build time as `--dart-define=GITHUB_OAUTH_CLIENT_ID=<public-client-id>`.
   No OAuth client secret belongs in the Flutter application or debug APK.
3. Check out the full review commit reported by GitHub, with a clean source
   tree. Run the following in Bash from the repository root. Use the expected
   commit from the review (not an abbreviated identifier). The tool only reads
   Git and `pubspec.yaml`; ignored local Firebase configuration is not part
   of the source stamp.

   ```bash
   source tool/review_build_info.sh &&
   oscc_prepare_review_build "<full-review-commit-from-GitHub>" &&
   flutter build apk --debug --build-name="$oscc_build_name" \
     --build-number="$oscc_build_number" "${oscc_review_defines[@]}" \
     --dart-define="GITHUB_OAUTH_CLIENT_ID=<public-client-id>" &&
   python3 tool/verify_review_apk.py build/app/outputs/flutter-apk/app-debug.apk \
     "$oscc_revision" "$oscc_version" > build/app/outputs/flutter-apk/build-evidence.txt
   ```

4. Install the resulting debug APK and verify its revision in the app. Use
   two consenting test identities to verify account switching. The operator
   must approve real GitHub device codes in their browser.

If using the repository's optional trusted VPS workflow, follow its own secret
and variable setup; its default branch selector is not a substitute for building
the specific review SHA. Keep Firebase config, signing keys, credentials, access
tokens and device codes out of chat, Git history, and evidence screenshots.

## Check release signing separately

The release variant is **unsigned by default** and never falls back to the
Android debug signing configuration. Debug and the public review APK continue
to use the disposable Android debug key. For a trusted local release build,
supply all four environment variables from your own secret store:

- `OSCC_ANDROID_RELEASE_STORE_FILE` (absolute path to the private keystore)
- `OSCC_ANDROID_RELEASE_STORE_PASSWORD`
- `OSCC_ANDROID_RELEASE_KEY_ALIAS`
- `OSCC_ANDROID_RELEASE_KEY_PASSWORD`

Keep the keystore outside the checkout and do not paste values into commands,
chat, CI logs or checked-in properties. Supplying only part of the configuration
fails. Verify the real output’s release signing certificate against the
independently trusted certificate before distribution. For an APK, use:

```bash
python3 tool/verify_android_apk_signer.py --apk /path/to/artifact.apk \
  --expected-cert-sha256 "<fingerprint from your trusted signing record>" \
  --expected-package "<application ID from your release record>" \
  --apksigner /path/to/Android/Sdk/build-tools/VERSION/apksigner \
  --aapt2 /path/to/Android/Sdk/build-tools/VERSION/aapt2
```

Do not take the expected fingerprint from the APK you are checking. If a store
re-signs the artifact, use that store’s app-signing certificate (not the
upload certificate) when checking the actual store-provided APK. The helper
requires one valid APK signer, the expected signed package ID, and a
non-debuggable manifest. Do not use `--allow-debuggable` for a release; it is
only for known debug review APKs and marks the report accordingly. When the
trusted build or distribution record also supplies an independently obtained
SHA-256 for the exact APK, pass `--expected-apk-sha256` and its 64 hexadecimal
digits. A same-signer, same-package build with different bytes will then fail.
Do not derive the expected digest from the file being checked. A channel that
re-signs or repackages builds needs the trusted digest for its output, not the
upload artifact. Without this input the report explicitly states that no
trusted artifact digest was supplied. If checking the build number from a
trusted release record, additionally pass `--expected-version-code` with the
positive Android `versionCode` shown in that record. The result distinguishes a
match from a versionCode that was only inspected. This is the base Android
manifest versionCode, not the display version or Android longVersionCode.
The helper does not verify store distribution
or configured-device behavior, and is not an AAB verifier.

The CI policy test uses
a disposable key with `signingReport` only: it checks the unsigned default and
configuration behavior without building or signing a release artifact. It does
not satisfy the release-signing or distribution gate. The separate signer
verification regression uses the disposable, exact debug APK only.

## Prepare a manual QA report

The review workflow uploads the CI archive only after the exact debug APK
passes its native startup and theme-restart check. Download it from a
**successful workflow run** so the separate phone/tablet integration checks
also passed. The archive contains:

- `app-debug.apk` and its `build-evidence.txt` with the source SHA, version,
  and SHA-256 of the raw APK.
- `emulator-smoke-evidence.md` with the same identity and what the exact APK
  demonstrated on the disposable CI emulator. This is not physical, TalkBack,
  live sign-in, or release-signing evidence.
- A blank, separate `manual-android-qa.md` for the operator's checks.

Before extracting or installing the APK, check the original, unmodified ZIP
using the verifier from the same review revision:

```bash
python3 tool/verify_android_review_archive.py --archive /path/to/download.zip \
  --revision "<full-review-commit-from-GitHub>" \
  --archive-sha256 "<published-SHA-256-of-the-original-ZIP>" --require-painted-theme --require-system-restart
```

Use the exact branch-push run, not the pull-request merge candidate. Supply
the trusted workflow's ZIP digest when available (not the APK digest); omit
`--archive-sha256` and its value if unavailable. Omit `--require-painted-theme`
only for an older archive that predates the Settings palette check. Use
`--require-system-restart` for new archives; omit it only for earlier
artifacts that only verified explicit Light. Without the trusted digest, the helper checks
only that the files agree with each other and the expected revision. It checks
the build stamp and APK bytes, matching CI emulator evidence and an untouched
manual checklist. It does not identify the signer, rerun the emulator, install
anything, or mark any manual gate complete. If it stops, get a fresh original
artifact from the successful run rather than editing one of its evidence files.

You can verify the extracted APK again and generate a fresh manual report
without connecting a device. The checker reads the stamp and hashes the same
open APK, rejects ambiguous or oversized kernels, and stops if the APK
changes during verification. This is a point-in-time check, not signer verification.
To bind the report to known bytes, also use `--expected-apk-sha256` with the
raw APK digest from a trusted build receipt or established release record, not
a digest taken from the APK you are checking or its untrusted companion receipt.
This is not the review ZIP digest. The report only states that the independently
expected digest matched when you supply it. A mismatch stops before any ADB call:

```bash
python3 tool/prepare_android_qa.py --apk /path/to/extracted/app-debug.apk \
  --receipt /path/to/extracted/build-evidence.txt \
  --revision "<full-review-commit-from-GitHub>" > /path/to/qa-review.md
```

After you manually install that single APK, you can add
`--serial "<selected-ADB-device>"` to the same command. Choose a device you
control from your local `adb devices` list; never share the serial. The helper
does not install or modify anything. On a shared Android device, switch to the
same Android user who will perform manual QA before running preflight. The
helper checks that user’s installed Command Center base APK path and SHA-256
via the device you selected. It checks the app path and user again before
reporting a match. The report never includes the Android user number, device
serial, file path, or account data. A missing app for that user, a detectable
user switch or reinstall, split installs, an unreadable APK, or any
revision/digest mismatch stop preflight instead of creating evidence.
A report generated without ADB explicitly leaves installed bytes unchecked.
A device match records a point-in-time file comparison, not device attestation.

Fill in the physical device context and perform the manual gates below.
Run preflight again if you reinstall or switch builds. A configured live-sign-in
build has different bytes from the public CI APK, even at the same source
revision; use a separate receipt and QA report. Avoid account identifiers,
device serials and unredacted screenshots in any shared report.

## Install and launch

- [ ] Download and extract the debug APK built from the expected commit. For a
  draft review head use the exact branch **push** build; a pull-request run
  may build GitHub's test merge commit instead.
- [ ] Read the accompanying `build-evidence.txt`; verify its source revision
  against the expected full SHA and its APK SHA-256 against the downloaded
  `app-debug.apk` (e.g. `sha256sum app-debug.apk` or `shasum -a 256 app-debug.apk`).
  The ZIP preflight checks the matching SHA, app version, and digest in
  `emulator-smoke-evidence.md`. Stop if the reports differ. Do not transfer
  automated results to the physical-device checklist.
- [ ] Install `app-debug.apk` on the Android device.
- [ ] Launch the app and confirm the splash/login flow opens without a crash.
- [ ] Under **Profile → Settings → About**, compare **Source revision** with
  the full expected SHA. Use **Copy build fingerprint** to record the version
  and Git revision in the QA report. Wait for the copy confirmation. While
  copying, the button keeps keyboard focus but ignores duplicate activation.
  This works in offline local preview.
  If the app reports no source stamp or the revision differs, do not attribute
  results to that commit. The fingerprint does not identify a signature or
  environment configuration; the receipt's hash identifies the APK bytes.
- [ ] Close and reopen the app; confirm startup remains stable. With animations
  enabled or disabled, a ready session should open Login or Home without
  waiting for the decorative animation. Widget tests verify both ready session
  paths start without advancing the clock; this is not a device timing benchmark.
  The hosted artifact check also installs the exact downloadable debug APK
  in a fresh API 34 emulator and confirms the normal Login and local-preview
  controls appear in airplane mode. It then fully stops the app process
  before launching the same package and observing those controls in a
  different process. This does not replace the physical startup check.

## Authentication and settings

- [ ] If this debug APK has no Firebase configuration, choose **Preview app (local demo)** to inspect navigation, layouts, themes, and empty states. This is a temporary local preview only; it does not authenticate with Firebase or enable live GitHub sync.
- [ ] Sign in with a valid Firebase email/password account.
- [ ] Confirm invalid credentials and invalid form input show readable errors.
  Quickly submit the valid form twice while sign-in is pending. Only one
  provider request should run. **Signing in…** remains visible and is a
  live accessibility announcement, not just a spinner. If rejected, the
  pending label disappears, the error appears next to the sign-in action
  and stays visible until retry or navigation. TalkBack should announce it.
  A deliberate retry replaces the old error with the pending label. The installed synthetic Login scenario
  uses two taps before the first rebuild and does not use live Firebase.
- [ ] Create an account in the test Firebase project. Quickly submit the valid
  form twice. **Creating account…** stays visible and announces the pending
  state; only one provider request runs. A rejected attempt clears the label
  and permits retry. The installed synthetic form test covers that sequence
  and a successful retry without contacting Firebase.
- [ ] On Create Account, activate the checkbox using the Terms of Service
  and Privacy Policy label. With TalkBack, the same control announces the
  label and checked state. Submission without consent or with a mismatched
  confirmation displays an error and makes no account request. The installed
  synthetic route checks both errors and the checkbox semantics; physical
  TalkBack speech remains a manual check.
- [ ] With TalkBack active, check that the password button says **Show
  password** when masked and **Hide password** when visible. Create Account
  names confirmation separately. Toggling either field leaves the other
  masked. The installed synthetic route checks button labels and editor
  masking; physical TalkBack announcements still require verification.
- [ ] Request a password-reset email and confirm the UI shows the pending
  state, prevents duplicate taps, and reports success only when the request
  succeeds. Success or failure stays beside **Forgot Password?** and is
  announced as a live status, without a disappearing notification. Editing
  the address clears an old result; a response for an earlier address must
  not reappear. In the test project, verify receipt separately. The installed
  offline suite covers invalid input, duplicate taps, failure, success, and a
  late reset response after sign-in using a fake provider; it sends no email.
- [ ] Switch Dark, Light, and System themes; navigate between screens and
  fully stop/reopen the app to verify the preference persists. If local storage
  rejects a write, the previous theme stays active and Settings offers a retry.
  While System is
  selected, switch Android's theme to Dark and back to Light in system settings.
  The app should follow both changes without changing its saved selection.
  The downloadable APK smoke also selects Light through Android's real
  offline preview controls and checks that Settings still shows Light
  after a full stop and restart in a new Android process. A small sample of
  the painted Settings scaffold also matches Light after restart. A separate
  System selection check force-stops the app again, changes Android to Light
  while the app is stopped, and verifies the new process still follows Android
  back to Dark without reselecting System. It does not verify the complete
  palette or the physical-device check.
- [ ] From Profile or Settings, sign out. **Signing out…** stays visible
  with the current account while the request runs, and rapid taps start only
  one request. A failure keeps the session and offers **Retry sign-out**.
  A queued dismissal from an earlier failure must not hide a newer retry.
  On success, Login opens even if you switch tabs. Both Android emulator
  profiles exercise these transitions with a synthetic auth adapter. Live
  Firebase sign-out still needs a configured-device check.

## Hosted Android dependency failures

Hosted CI can reuse an exact-key, read-only copy of Gradle's public Maven
downloads and dependency metadata. The key covers the runner architecture,
pinned Flutter SDK, dependency lock, Gradle wrapper and Android build inputs.
Only this repository's own successful push quality job stages and saves that
cache. Pull-request jobs may restore an exact match but never publish one.
The cache contains no app APKs, task outputs, Gradle settings, signing keys,
or local-store data. It never replaces a build, install, or test.

A cold branch or missing dependency still resolves against the normal
repositories. GitHub may not expose a sibling branch's cache. If Maven Central
rate-limits a Gradle dependency download with HTTP 429 before Flutter builds
or installs the APK, the hosted build and emulator jobs
wait 45 seconds and try the same command once. Other errors and failures after
APK creation or test start are not retried. If the retry fails, the check
remains failed; inspect the reported cause instead of treating an incomplete
run as verified.

## Automated installed preview smoke

The read-only hosted Flutter quality workflow installs a debug integration APK
on fresh API 34 emulators configured by Android as a 320 dp phone (default
text) and an 800 dp tablet (130% system text), both with airplane mode on and
Wi-Fi and mobile data disabled. It checks real app startup
without Firebase configuration, the four destination tabs, absence of provider
authorization actions in preview, stamped About details and Android clipboard,
return to the login screen on sign-out, and confirms the helper can match the
installed integration APK's bytes on that emulator. Both profiles also switch
Android's own day/night setting while the route is open: explicit Dark stays
Dark, System follows Light and Dark, and a new Flutter app root reloads System
from preferences. This does not stop or restart the entire Android process. CI does not complete any of
the manual gates on the report.
A separate check installs the downloadable APK built from `lib/main.dart`,
matches the installed file to its receipt, and reads the actual Android
accessibility hierarchy before and after a full process stop and restart.
It also checks the explicit Light selection again through Settings without
reselecting it, and samples the painted scaffold beside the Theme row in
Dark, Light, and restarted Light. It then checks System across a second
force-stop and in-process Android palette update. Only representative RGB
values are recorded; screenshots are not included. New CI archives require
both sets of samples. The preflight can still read older selection-only and
explicit-theme-only archives, without treating them as System restart proof. This runs only on a fresh disposable
CI emulator; it does not certify other painted surfaces, TalkBack operation,
or live sign-in. It does not replace a configured-device
run: live GitHub
authorization, airplane-mode cached refresh, screen-reader interaction,
and release signing remain manual gates. To repeat the Flutter integration
suite on your own debug emulator:

    flutter test -d emulator-5554 integration_test/preview_smoke_test.dart

The same emulator also exercises the production routes and Android preferences
plugin with synthetic Firebase and GitHub adapters: restore while the provider
fails, relaunch, filter saved calendar periods without an extra provider request,
check repository workload and Activity each keep their own saved/synced
status, search saved Activity by title and repository without a request,
manually retry, simulate Flutter background/foreground events, then disconnect
and reconnect as a replacement identity. It also scrolls both the sample and
a full 30-event loaded feed, checking that distant cards are not initially built
and no extra requests occur while scrolling. It verifies one network-only
foreground retry without touching rate-limited or mixed failures. The adapters
are test-only and never contact either provider. This is
not a real OAuth/Firebase connection, Wi-Fi recovery, or physical-device check.

## GitHub and local-first data

- [ ] Start **Connect GitHub** and confirm the code, expiry note, and
  **Copy device code**, **Open GitHub**, **Copy verification link**, and
  **Cancel** actions appear. On a
  compact phone with large text, confirm the actions wrap instead of clipping.
  Verify that copying keeps the full code intact. Routed widgets measure the
  expiry note and action labels at 4.5:1 or better in both themes at
  320 dp/200% text. The installed airplane-mode suite copies a fake code to Android's clipboard,
  checks reachable 48 dp actions and tap semantics, and cancels using a
  synthetic provider. It verifies the separate link clipboard action copies
  only the verification address, with no code, and never opens the link.
  While copying, both clipboard buttons wait for confirmation so a rapid
  second click cannot overwrite the chosen value. If the clipboard rejects a
  write, the card shows a readable, announced retry message at 320 dp/200%
  text; the code and previously copied value stay intact. A successful retry
  replaces the failure without leaving GitHub setup.
  Rapid repeated **Open GitHub** while the system launcher is pending should
  send only one browser request and announce **Opening GitHub…**. A failed
  launch re-enables retry without hiding the code.
  If the device browser does not open, use **Copy verification link** and
  paste into a browser manually; confirm launch failure leaves the code visible.
  If you cancel, the card announces **Cancelling authorization…** and disables
  its actions while waiting for the provider. Rapid repeat activation should
  cancel only once; the app returns to **Connect GitHub** when the flow settles.
- [ ] Complete authorization in the browser and return to the app.
- [ ] Confirm the connected username/profile, repository list, activity feed, contribution calendar, and progress values use real data.
- [ ] In **Activity**, use **Activity dates** with a saved feed. **Today** and
  **Last 7 days** use reported local dates, include today only up to now,
  and never use a fallback timestamp. Open the date menu with Enter; focus
  returns to the date button after Escape or choosing a date scope.
  **Date not reported** shows just
  those undated rows. Combine the filter with search, event type and a
  repository scope. It does not fetch or persist, returns to **All loaded**
  when scope or account changes, and recalculates on foreground return.
  With the date menu closed, focus the existing search again and replace its
  text; results should follow both the new query and the selected date.
  Both CI emulators type and replace synthetic queries through Android key
  events, not the Flutter test text-input stub.
- [ ] Tap **Refresh GitHub data** in Home, Activity, or Progress while online, including
  when the feed is already current. During sync the action indicates progress
  and is disabled; existing data remains usable. The app shares this refresh
  across its tabs and does not start requests just because you change tabs.
  The action is not available in local preview.
- [ ] In **Activity**, open an account without any loaded activity. On the
  first sync and after an explicit retry, the loading or failure status should
  be available as a live region while no rows exist. A failed retry restores
  the error and Retry, not an empty-feed message. TalkBack announcement on
  physical hardware remains a manual check.
- [ ] In **Activity**, retry a failed refresh with a saved feed. While checking
  for updates, the notice should stop reporting the old failure, no second
  retry is available, and the saved feed is still searchable inside its
  repository filter. If it fails again, the actionable error returns. The
  installed airplane-mode suite checks this with a held synthetic request.
- [ ] In **Progress**, retry a failed refresh without leaving the screen.
  Existing metrics stay visible and the live status says that GitHub is
  being checked; no second request starts while the first is pending.
  A rate limit is reported differently from a connection error. The installed
  check uses a saved synthetic snapshot and simulates both failures.
- [ ] In Profile, distinguish **Connected** from data freshness. An
  incomplete refresh should not look live or stay stuck in progress. Check
  **No complete sync yet** on a first failure and **Last complete sync**
  after a previously successful sync, including during retry. Only a complete
  refresh should be called synced. The installed synthetic account scenario
  exercises first offline restore, a partial refresh, and a pending/recovered
  Profile refresh without visiting GitHub.
- [ ] In Profile, expand **GitHub data sources** after a partial refresh.
  Profile, Repositories, Activity and Contribution calendar report their
  own availability rather than inheriting the overall connection status.
  The announced summary counts loaded, saved and unavailable sources; it
  becomes a checking message while a refresh is pending.
  A saved empty repository page or activity feed is distinct from one never
  loaded. During retry, previously known sources stay visible while missing
  sources say **Checking…**. The expanded panel gives a separate live
  update about the refresh. Expand the disclosure offline without requests,
  and confirm it is absent in preview, while disconnecting and after cleanup.
- [ ] In Profile, check **Contribution summary** against the active account's
  available annual calendar. Recorded zero and no observations must be
  distinct, and the date range should end at the snapshot rather than imply
  current data. **Open contribution history** takes you to Contributions
  without refreshing, sharing, or changing the selected calendar period.
  No personal counts or shortcut appear while disconnecting or in local preview.
  When a different account connects without a calendar, its history can be
  opened to check availability, but no previous counts appear. The installed
  synthetic check covers saved zero, explicit refresh, retrying disconnect,
  and replacement.
- [ ] In **Profile**, compare **Achievements** with the active account's
  Progress unlock count. Tap the card offline to read its earned badges,
  including historical unlocks, without fetching. Unavailable progress is
  different from zero earned; local preview and disconnected accounts have
  no active badge view. Disconnecting or replacing the account removes
  its badges from an already open dialog. A queued Close from an earlier
  dialog cannot close a newer one. The installed synthetic fixture
  checks the real Profile workflow and account isolation.
- [ ] In **Profile**, open **Share GitHub profile** offline. Check that only the
  current connected account's canonical GitHub URL is shown. **Close** has
  initial keyboard focus; pressing Enter closes without changing the clipboard.
  A delayed Close from an earlier dialog must leave a newly opened preview
  unchanged. **Copy public link** copies exactly
  that URL without sending it, opening a browser, or refreshing. The action
  is unavailable in local preview and when disconnecting or disconnected.
  Reconnecting as another account must not offer the old link. The installed
  airplane-mode fixture exercises both profiles and the Android clipboard.
- [ ] On **Home**, check that **Today** separates the current local date’s
  contribution calendar count from loaded public events with a recorded date.
  A same-day calendar with no count says it was checked rather than
  presenting a zero. Events do not replace or
  add to that count. Counts need a valid same-day fetch time. A missing or
  future calendar check time is announced with the unavailable count. Old, future and
  undated events are not today's tally. New dates after a foreground return
  and later successful refresh should update both rows without extra requests.
  No personal values appear in local preview or after GitHub disconnect; the
  confirmation is scrollable at 200% text. The installed synthetic fixture
  covers the saved/live and disconnect flows.
- [ ] On Home, open **Streak details** while offline. Only the current
  account’s reported work contributes. A fallback event time, a future event,
  and an unobserved calendar day do not sustain a run. The saved label,
  last recorded day, and longest observed run should remain readable. Return
  on the next local day and verify the current streak is recalculated without
  a new request. Preview and disconnect do not show personal streak values.
- [ ] On **Home**, check that **Recent events** lists only the three newest
  loaded public events (including when offline), labels the source as saved or
  synced, and does not imply a full GitHub history. Each event is read as
  one item with the full title, type and repository, even if the title is
  visually shortened. Home’s activity metrics read the label and count
  together and keep numeric text readable over tinted fills. **View loaded activity**
  switches to the account-wide local feed without starting a refresh. A known
  empty snapshot offers **View activity status** without fetching; a first
  failed fetch does not. **Retry activity refresh**
  stays on Home, names the activity-specific failure, and keeps saved rows
  visible while the existing refresh runs. Repeated taps do not start a
  second refresh. Preview/disconnecting
  states do not show another account's events. The installed airplane-mode
  suite checks the real Home-to-Activity route with stored synthetic data.
- [ ] In Activity, search by title, repository, or issue/PR number and
  combine that search with a type filter. Reopen the date menu to see the
  selected option checked visually and exposed as selected to a screen reader.
  Search only covers loaded public
  events, does not query GitHub, and should not carry across account switches.
  Use a hash-prefixed number such as `#42` for an exact issue or pull-request
  reference. It excludes `#421` and titles that only mention `#42`. Combine
  it with an owner/repository term when multiple repositories are loaded.
  For a one-token exact repository reference, enter `owner/repo#42`.
  The qualifier matches the complete loaded repository, not a name prefix.
  Paste a long official GitHub issue/PR link with a query or comment anchor:
  the full reference should remain intact and match loaded data only.
  The same pull request can be found from its Files changed, Commits or
  Checks tab link; an issue URL cannot use those PR-only tabs.
  With matching results visible, **Reset activity filters** clears search,
  type and dates together. On a repository feed, it keeps the repository
  selected and leaves the remembered main-feed type unchanged. The action
  disappears once no activity filters remain. With no search terms, the
  no-match status describes the selected date or type and date filters.
  On keyboard activation, focus
  returns to Activity search; a touch reset does not open the soft keyboard. A change to no matching
  results is announced separately from the Reset action, without moving focus.
- [ ] Open **View activity details** on a saved result with a long title in a
  searched, repository-scoped feed. The read-only sheet shows the complete
  stored event, repository/reference, and localized date and clock time if
  reported. Legacy cached events without timestamp provenance say it was not
  recorded; refresh to obtain the original event time when available. Closing
  returns to the same filtered feed without a provider request. Opening by
  keyboard and closing returns focus to the same event action, if it still
  exists, and Enter opens it again. While
  disconnecting, signing out, or after an account change, an open sheet must
  hide the title, reference, and timestamp. The same account reconnecting
  cannot revive the old sheet; close it and open the current event again.
  Refreshing the same authorized feed still updates a matching event.
  Installed Android fixtures exercise these cases and offline navigation.
- [ ] In Home, open **View count coverage** under **Repository workload**.
  Compare the reported/open, reported zero, and count unavailable groups with
  the loaded page. The repository and its count are read together, with
  unavailable distinct from zero. All groups use the same
  saved or freshly loaded snapshot as the total. In the main workload list,
  pressing Enter on **Show more repositories** focuses the first new activity
  action, including after the last batch. Viewing more rows never
  fetches another page or opens GitHub. With a keyboard, **Show more count
  rows** moves focus to the first newly revealed View activity action. The
  group reports how many loaded rows are shown, including an accessible empty
  status when the selected group has no loaded repositories. Open **View activity** on a reported
  zero and a second-page unreported row. Only that repository's loaded
  public events show, not similarly named repositories or assigned work.
  One Back returns to the same group, expanded rows, and scroll position,
  even after rapid taps. No provider fetch or browser opens. Disconnecting
  clears the disclosure and ignores callbacks from old rows.
- [ ] In **Profile → Repositories**, use **Browse loaded repositories** with
  one or two saved entries. Search and filter the list offline. No-match
  feedback names the loaded list, not the whole account. When an update
  date was reported, the compact badge still shows the short age/date.
  Long-press or hover the badge to see the exact local date; the badge
  announces that date once instead of reading only the short label.
  Unreported dates show no badge or tooltip. Inspect
  **View activity** on a result. When no repository matches, **Reset
  repository search and filters** restores the loaded list in the same sort
  order without fetching. Back from Activity restores the search and
  filters. If **View activity** was opened with a keyboard, Back restores
  focus to the same repository action. Back from Repositories goes to Profile. Reopen to confirm search
  and filters clear. With no repository rows, **View repository status** opens
  the same account-scoped screen without fetching; distinguish a reported
  empty page from an unavailable source.
  While the browser is open, start a sign-out or disconnect GitHub. The
  list and search must disappear and stay unavailable on that route if sign-out
  fails or the same account reconnects. Back to Profile and a fresh open should
  load only the current saved/loaded page. The installed synthetic offline
  test exercises those cases, filters, scoped Activity, and account replacement.
  Browsing makes no provider calls. For an account with no saved repository
  page and a failed first refresh, verify **Retry GitHub refresh** starts one
  explicit retry, says no saved page can be shown while checking, and never
  appears on a
  reported empty page or a redacted route.
- [ ] In Home, check the Repositories section during the first load, after
  a failure with no loaded page, and after a successful empty result. A failed
  page must be **Unavailable**, not **None found**. The retry action identifies
  the repository refresh, and browsing or changing tabs does not fetch.
- [ ] In Home, open **Explore loaded repositories**, scroll to the last loaded
  card, and continue to repository workload in the same scroll view. Verify
  search and sorting work offline. **Back to recent repositories** clears the
  search and returns to the unchanged recent preview. With a keyboard, the
  opposite view toggle is visible and focused after switching in either direction. Reopen the explorer
  after an offline relaunch: the selected sort should remain, search should
  be empty, and results must still cover only the loaded page. Only the
  device's sort preference is saved, never its query or account identifiers.
  Combine **Filter repositories** (visibility and repository type) with search
  and sort; inspect the counts and active selections. **Clear repository
  filters** keeps search and sort, while canceling does not apply draft changes.
  With a keyboard, closing the filter dialog returns focus to its opener.
  Closing the explorer or changing account clears search and filters. Only the
  loaded page is narrowed; filters do not change GitHub visibility or fetch.
  From an expanded result, choose **View activity** on a repository without
  an open-work count. Only that repository's already loaded events appear.
  Back returns to the same expanded search and sort; this drill-down does not
  fetch, open a browser, or add the repository name to the route URL.
- [ ] With three or fewer loaded repositories, use **View activity** on a
  recent repository without a reported workload count. No expanded explorer
  is necessary. Back returns to the same Home card without a provider request.
  The installed airplane-mode suite checks a saved two-repository replacement
  account, exact Activity scoping, and one Back even after rapid taps.
- [ ] From **Home → Repository workload**, use **View activity** to open the
  recent local feed for that exact repository. Similar names must not match.
  Check saved data while offline; the shortcut should not fetch, populate the
  repository's own full timeline, or carry over to a replacement account.
  **Clear repository filter** returns to the account-wide feed. A previously
  queued Clear cannot reset a new account-wide search or date selection.
- [ ] After a successful sync, enable airplane mode and tap the same refresh
  action. Confirm cached data remains visible with a saved/offline notice.
  Re-enable networking, wait for it to connect, and tap refresh again without
  leaving the screen. Confirm the feed shows current data and any repository
  filter stays active.
- [ ] With a signed-in, connected session, cause a network-only refresh
  failure. Restore networking while the app is in the background, then return
  and verify one recovery attempt without leaving Activity. During a separate
  outage, confirm repeated returns do not poll and manual refresh stays usable.
  Opening and closing a transient overlay while the app remains visible must
  not count as a background return. Do not expect this in local preview or
  after rate-limit, authorization, or mixed failures.
- [ ] Restart while offline and confirm cached data can be restored.
- [ ] In **Progress**, use **Copy progress summary** while viewing saved
  data. Confirm the text reports that refresh is incomplete and includes the
  last complete sync when known. Refresh successfully without leaving the
  screen and copy again; it should include the newly displayed numbers
  and no stale warning. While clipboard confirmation is pending, it is
  announced without moving keyboard focus; repeated activation still copies
  only once. Copy is unavailable during app sign-out, while
  removing GitHub, and after a removal failure until resolved. The installed
  offline test uses Android's clipboard and synthetic data only.
- [ ] In **Profile → Settings → Progression**, rapidly activate Reset twice.
  Only one confirmation should open; Cancel has initial keyboard focus. Press
  Enter without moving focus: the dialog closes and history stays. Confirm a reset and check that **Clearing history…** cannot
  be repeated while storage is pending. A failure leaves the history usable
  and offers another attempt, without a success message. Retrying clears
  only the current account after storage acknowledges it; current activity
  still earns progress. The installed fixture uses synthetic history and
  the Android preferences plugin, not a real account.
  An open reset confirmation becomes close-only if app sign-out or removal
  of GitHub access starts. It stays close-only even if sign-out fails.
  Failed GitHub removal does not erase history or reenable reset. The
  installed fixture verifies retained history during these transitions;
  a separate test confirms a queued clear rechecks session access after
  earlier writes settle.
- [ ] Disconnect GitHub and confirm the token, connection metadata, snapshots,
  and account-scoped progression history are cleared. Profile announces
  **Disconnecting GitHub…** until local removal finishes. If credential removal
  fails, Profile and the shared GitHub error cards offer **Retry disconnect**,
  not a new connection. Browse Activity and Contributions: navigation should
  not recheck credentials or refresh GitHub, and the retry should remain
  available. The installed synthetic check retries from Activity and verifies
  that snapshots stay intact after the failed attempt and are cleared only
  after a successful retry.
- [ ] Open Profile’s **Disconnect GitHub?** dialog and review the named
  account. Rapidly opening the action twice still shows only one dialog.
  Cancel closes it and leaves access alone. If the connection changes while
  the dialog is open, it offers only **Close**; even an old queued action
  cannot detach the replacement. Restoring the same saved connection also
  requires a fresh confirmation. A fresh confirmation still disconnects
  the named account, and checking for updates alone does not invalidate it.
  The installed offline scenario uses synthetic connections only.
- [ ] Reconnect with another account and confirm the previous account's data does not appear.

- [ ] In **Contributions**, retry a failed refresh of a saved calendar. The
  notice says the app is checking GitHub and the saved calendar remains
  usable, including its current history page. Only one request runs; a failure
  returns the retry action. After a failed disconnect, **Retry disconnect**
  replaces generic refresh actions. The installed airplane-mode check
  exercises this with synthetic data and holds the retry at the transport.
- [ ] If Activity and Contributions fail differently in the same refresh, each
  screen shows its own reason. The installed offline suite verifies an Activity
  network failure and a Contributions rate limit with a known reset time. The
  saved calendar remains usable; switching tabs does not retry. A subsequent
  successful refresh clears the calendar warning.
- [ ] If a new account has repositories or Activity but no calendar snapshot,
  retry the first failed calendar request. Contributions says it is loading
  and does not claim there is no history or show another Retry while waiting.
  A retry uses the same shared refresh; only a successful empty calendar is
  labeled empty. The installed offline suite checks failure, pending retry,
  and recovery for a synthetic replacement account.
- [ ] In **Contributions**, choose **This Month** while offline. Change tabs,
  return, and reopen the app to verify the same display period and saved
  date-range total, without another refresh when opening that tab. Only the
  period preference is stored. Earlier annual history pages are not saved and
  no calendar/account data is written by selecting a period. Both Android
  profiles exercise the real tab and an offline Flutter app recreation using
  the native preferences plugin; separately verify a full physical restart.
- [ ] In **Contributions**, compare **Peak reported day** in week, month and
  annual views. The card uses the selected period, not just the current
  heatmap page. Only positive reported days can win; ties show the latest
  and coverage distinguishes known zero from missing. **Show peak in
  heatmap** jumps to the right week and highlights the exact cell with a
  distinct border and accessible label, with no new provider request.
- [ ] On a saved Contributions calendar, **Refresh calendar** checks GitHub;
  after a failure, **Retry calendar refresh** identifies the action without
  relying on surrounding text. The retry status is announced separately.
- [ ] Toggle **Reported dates only** in **View daily counts**. The sheet
  announces the number of reported dates shown (or that none were reported)
  and announces when all dates are shown. When none were reported, it tells
  you how to show all dates again. The original page coverage is unchanged.
- [ ] In **Contributions**, rapidly activate **View daily counts**: only one
  sheet should open, one Back should close it, and it should reopen normally.
  A queued Close from the old sheet must not dismiss the reopened sheet,
  change its reported-date coverage, or fetch GitHub data.
- [ ] In **Contributions**, open **View daily counts** in a saved or synced
  calendar. Check the source and distinguish an observed zero from missing data
  or a date outside the selected period. The coverage line uses the opened
  page only: explicit zeros count as reported; future, padding and other
  pages do not count toward the denominator. **Reported dates only** hides missing,
  future or outside-period dates but leaves an observed zero visible. Reopening
  starts with all dates again. Close it, change period or history
  page, and reopen to inspect that view only. The sheet never refreshes GitHub.
  If the provider account is detached while this sheet is open, it must
  replace rows and the data-source label with an unavailable message. The
  close control must return to Contributions without reopening old data.
  Installed offline fixtures cover a pending removal, a failed attempt that
  requires retry, and a confirmed disconnect with the same modal still open.

- [ ] In Progress, check **Weekly consistency** against the latest seven
  completed days in the available GitHub calendar. The card labels its source
  and states how many days were reported. After a contribution calendar
  refresh fails, its local notice announces the failure and preserves the
  saved coverage. The notice clears after the calendar refresh succeeds.
  One or more contributions is an
  active day; each active day counts once. Seven explicit zeros yield 0%;
  any unreported day leaves the score unavailable. The current partial day
  is excluded. Opening **How this score works** makes no provider request,
  and the card is unavailable in preview and after disconnect.
- [ ] In **Progress**, compare **Level milestones** with current tracked XP.
  The nearest unmet checkpoint states how much XP remains and its total target.
  **View milestone path** lists Levels 2, 5 and 7 with reached, next, and
  upcoming text. A screen reader reads the level, title, status, and XP target
  together for each checkpoint. It uses saved progress offline, makes no request when
  expanded, and disappears while disconnecting or when progress is
  unavailable. After refresh, use the new current XP, not an unlock history.
- [ ] Weekly quests keep one completion through the local Monday–Sunday
  window, including daylight-saving changes. The installed fixture checks
  previously recorded Sunday/Tuesday aliases, a settled duplicate key, no
  extra XP from revisiting the same week, and a new reward only after the
  next local Monday. It also verifies persisted history when offline. Hosted
  timezone regressions exercise the real fall-back and spring-forward dates
  separately, without changing the Android emulator's clock or timezone.
- [ ] In **Progress → Weekly Quests**, open **Weekly quest evidence** while
  offline. The local Monday–Sunday period and the Monday-through-today
  observation cutoff are both shown; saved, missing, and loaded sources are
  distinct. Reported zero counts as a calendar observation; missing days do
  not. A nonempty calendar is the Week Contributions source even if its
  recorded dates are outside this week; the explanation explicitly says why
  dated feed events do not fill that gap. An empty or missing calendar falls
  back to dated non-star public activity. The public feed is bounded. Totals
  with no usable evidence do not imply zero and previously earned rewards
  still show completed. Opening the panel should not refresh or award XP.
  The installed synthetic offline fixture exercises those source changes and
  verifies that the evidence disappears after disconnect.
- [ ] Leave **Progress** in the background across local midnight and return
  when GitHub data is unavailable. Daily quest and streak windows recalculate
  from the already loaded snapshot; the weekly window changes on Monday.
  Earned XP/history and saved-source indicators stay intact. Brief focus loss
  or returning again on the same date does not recalculate. The installed
  airplane-mode fixture crosses Sunday/Monday with a controlled app clock
  while the provider is rate-limited and verifies no additional request.
  This does not change the Android device clock or disable the existing
  network-recovery policy on other applicable foreground returns.

### In-app achievement notices

- [ ] Enable **Settings → Notifications → Achievement unlocked** and keep the
  app open. After the first complete sync, a newly earned and recorded badge
  on a later complete sync shows a dismissible notice. **Open Progress**
  closes it and opens Progress without refreshing. Dismiss only applies to
  the notice it came from, not a later award. Startup, saved history,
  incomplete sync, disabled notices, and progression reset should be silent.
- [ ] With a keyboard, activate **Achievement unlocked** and keep focus on
  the switch while **Saving preference…** is announced. Repeated activation
  before disk acknowledgment must not make another write. The switch shows
  its last confirmed value until the first write is acknowledged.
- [ ] Relaunch: the preference is still enabled, but the old notice does
  not replay. Background the app before the new badge finishes saving:
  there must be no notice after return. Verify across both sizes. This
  local feature does not ask for Android notification permission, register
  for push, request provider data by opening Settings, or deliver a notice
  outside Command Center.

### Inspecting a contribution date

- [ ] In **Contributions**, select a calendar period and choose **Inspect a
  date → Choose date**. Select an older positive day outside the visible
  weeks; the count is shown inline, and **Show date in heatmap** jumps to
  that week. A date may be both the inspected and peak day. Pick a reported
  zero and an unreported date and confirm they have distinct text and
  heatmap labels. The picker is bounded to the current period, works from
  saved data offline, and has no effect on provider requests or preferences.
  The weekday column labels speak full names and each week row speaks its
  full starting date, without making the visible date labels wider.
  In the annual history, **Oldest weeks** and **Latest weeks** jump directly
  to either end and announce the date range clipped to the selected period.
  With a keyboard, reaching either end via a step or a jump moves focus
  to the enabled step in the opposite direction. Press Enter again to move
  back one page without leaving the history controls. No new data is fetched.
- [ ] Cancel or change periods and confirm the old selection does not leak
  into the new window. With a keyboard, step to either allowed boundary and
  confirm focus moves to the still-enabled opposite day control. Keyboard
  **Clear date** announces that no date is selected and returns focus to
  **Choose date**; a queued clear for an
  earlier choice must not erase a newer selection. Same-account
  refresh can update the inspected count;
  disconnect hides the result and rejects an older open date dialog.
  Installed synthetic fixtures verify the real route and calendar control
  at both Android profiles; physical-device/TalkBack checks remain manual.

## Layout and accessibility

The real-App widget suite runs Home, Activity, Contributions, Progress,
Profile and Settings with synthetic saved provider data, a failing network
adapter, and Light and Dark themes. It reflows the same app across 390 × 844
dp (phone), 844 × 390 dp (landscape), and 800 × 1100 dp (tablet) at 130% text.
In Dark mode it also verifies startup, Home telemetry and Activity milestones
on 320 × 568 and 640 × 304 dp viewports at 200% text. A routed widget regression
rotates a saved Activity feed and verifies its search and selection survive,
with no provider request. Installed Android exercises the 320 dp phone and
800 dp tablet, and temporarily rotates a standard-phone viewport while Settings
or Activity remains open. The device reports its native portrait, landscape and
return-to-portrait metrics. The test checks the selected tab, reachable 48 dp
controls and their semantics as navigation switches to the rail and back, then
restores compact portrait for the stored-account journey. These emulator checks
do not replace physical-device orientation, text scaling, or TalkBack acceptance.

- [ ] Check a compact viewport around 320 logical pixels for horizontal overflow.
- [ ] Check a regular phone viewport and rotate to landscape.
- [ ] Check a tablet-width viewport if available.
- [ ] Repeat key screens in Light and Dark themes. In Activity, check that the
  sample or saved source, event type, timestamp, milestone and end-of-feed
  labels remain readable. Automated widgets check the relevant painted
  text/background pairs at 4.5:1 or better. In Contributions, check the five
  numeric ranges and matching dot/diamond marks, and distinguish an empty
  observed-zero cell from `?` or `–`. The heatmap tests check measured
  label/mark contrast in Light and Dark at 200% text. Overview numbers and
  sample change badges are checked against their painted backgrounds too. Progress’s daily and
  weekly reset badges, countdown, waiting label and XP reward pill also have
  routed checks against their painted backgrounds. Earned badge status, XP
  and unlock time in Profile, and locked badge status and XP in Progress,
  have the same checks. This is not a full audit.
- [ ] Increase system font size and confirm buttons, forms, cards, and bottom navigation remain readable and usable.

The installed checks confirm the app receives Android's viewport and system
font scale. They use actual navigation geometry and the accessibility tree
to verify the compact bottom tabs and the tablet rail, reachable 48 dp
targets, labels, actions and selection (including Settings under Profile).
The tablet splits page and rail semantics so route changes do not hide the
visible rail from the accessibility tree. Both profiles switch and save
Light and Dark and verify Android's actual motion preference: the phone
sets the transition animation scale to 0, and the tablet leaves normal
animations enabled. Widget tests exercise 320 dp with 200% text,
F6/Tab/Enter keyboard events, nonanimated F6 reveal in reduced motion, and
startup without a decorative session-check delay in either motion mode.
These checks do not replace stepping through the full product with TalkBack or
testing a real device in both orientations.

- [ ] With Android Remove animations enabled, reopen the app. Confirm startup
  branding and its session status are static and login still opens. Where a
  hardware keyboard and navigation rail are available, F6 should still move
  focus between regions without animated scrolling.

## Results

Record the device/Android version, APK commit SHA, passed checks, failures, and screenshots of any layout or functional issues. Manual device testing is not considered complete until the failed items are fixed and retested.

### Refresh while browsing saved repositories
When Profile’s repository browser still shows a saved page after a failed
refresh, **Retry GitHub refresh** requests a new page without closing the
browser. The message describes the repository endpoint’s error, not another
source’s failure. Saved rows remain visible while it runs. The reason and action are hidden during
that request, after a fresh page is loaded, and on an expired account route.
Opening, searching, and navigating the saved list do not retry on their own.

A Contributions retry is valid only for the connection and calendar that
offered it. While the request runs, the saved figures stay visible. An
activation from a previous card after a successful refresh or account switch
does not refresh the replacement view. A first-load failure is announced
separately from a calendar that explicitly reports no observations.

Repository cards should announce privacy and fork status with the repository
name. Check that compact numeric badges announce star or fork units and
relative update dates announce their purpose. A reported zero remains zero;
a missing metric has no badge. Use TalkBack on a physical Android device
to verify the complete interaction.

When both repository filters are active, **Clear visibility filter** and
**Clear repository type filter** remove only the chosen filter. The current
search and sort remain in effect and no new GitHub request occurs. Test an
empty combination and check that clearing either filter restores the matching
loaded page without reopening the filter dialog. Use a keyboard to clear
either filter or all filters; focus should return to **Filter repositories**.
Activate **Clear search** with a keyboard, then type another query without
tabbing: focus returns to search while filters and sort stay selected.
On touch, dismiss the soft keyboard first, then tap **Clear search**. The
keyboard should stay dismissed and the filters and sort should not change.
From the no-match state, use the keyboard on **Reset repository search and
filters**. Focus returns to **Filter repositories**. The query and filters
clear but the chosen sort and saved data scope stay the same.
With TalkBack, active filter names remain separately readable; only the
changing result count or no-match message is a live announcement.

On Profile, screen readers should hear Level, XP and Streak as complete
values rather than separate unlabeled numbers. When provider data is
unavailable, the visual dash should be announced as “Level unavailable,”
“XP unavailable,” or “Streak unavailable,” never zero.

At large system text sizes on a narrow phone, Profile’s Level, XP and Streak
reflow into separate rows rather than sharing three narrow columns. Verify
long labels remain legible, all three values are reachable by scrolling, and
the wider Profile keeps the compact row when space permits.

Profile's Streak value needs dated evidence independently of Level and XP.
Repository metadata or unavailable/invalid/future calendar days alone do not
make a streak of zero. An explicitly observed zero calendar day can show
zero streak even when Level and XP are still unavailable.

In **Progress**, the Current Streak card and the local **Copy progress
summary** text both require dated evidence for a numeric streak. A connected
account with repository metadata but no observed dates can still copy its
available progress; the streak says it is unavailable and never invents
zero. A previously observed streak remains numeric while its saved evidence
is available. Copying does not contact GitHub.
From **Weekly consistency**, **View contribution calendar** opens the
existing saved or loaded calendar without refreshing. One Back returns to
the same score and expanded explanation; duplicate taps do not stack routes.
Expand **How this score works** to audit the exact seven dates. Missing
observations say **Not reported**, real zero stays zero, and the partial
snapshot date or days outside the window must not appear in the list. The
explanation names the first excluded date and advances it when a later
calendar refresh moves the scoring window.

In **Weekly quest evidence**, verify a refresh announces calendar coverage
and public activity as separate updates. An unavailable feed, a loaded empty
feed, and a feed with dated events should be distinguishable without moving focus.
**View loaded public activity** appears when a feed exists, including a known
empty one. It opens the account-wide loaded feed without fetching or changing
search preferences. One Back returns to the expanded evidence.

In **Level milestones**, compare the next target’s meter with current tracked
XP divided by the target XP. Its accessible label identifies the next level
and the exact tracked and target XP using local number formatting, including
“0 of 100 XP” when nothing is tracked. It retains the native numeric progress
range from 0 to 100. The meter disappears when all targets are reached and
returns if tracked XP drops.

Progress retry should act only on the currently displayed failed refresh.
A queued retry after successful refresh or while credential removal awaits
retry must not fetch another provider snapshot.

If the clipboard rejects a write, copy reports the failure without claiming
success, and the same action can be retried without fetching or losing navigation.
Rapid repeated activation while a write is pending should make only one
clipboard request; a later deliberate copy should still work.

For loaded public issue and pull-request events, **Copy reference** in
Activity details puts only the exact `owner/repo#number` on the local
clipboard. It can be pasted back into Activity search. While the clipboard
write is pending, the sheet shows **Copying reference…** and disables duplicate
copy requests; the same live status then reports the outcome. Check a saved event,
a refreshed event, and a sheet whose account ended: the old sheet cannot
copy. No request is made when copying; commit SHAs and missing or unrecognized
references do not offer this action. Close and reopen Activity details
from its focused row. A queued Close from the earlier sheet must leave the
reopened event, reference and provider request count unchanged.

Activity also accepts a copied `https://github.com/owner/repo/pull/42`
or `https://github.com/owner/repo/issues/42` as a local search term.
Check that the repository, issue/PR type and number must match a saved event.
A copied comment anchor or tracking query does not change the match. The
search does not open the link, fetch missing history, or change active filters.
With a search entered and type/date selected, activate **Clear activity
search** by keyboard. Focus returns to search while both filters and the
current Activity scope stay selected. Tapping Clear after dismissing the
keyboard leaves it dismissed. No refresh is triggered.

In Profile → Repositories, enter `branch:main` to find only loaded
repositories whose recorded default branch is exactly `main`. Combine this
with a word (such as `dart branch:main`) and the existing repository filters.
A repository with no reported default branch must not match. The search is
local and does not check remote branches or change repository settings.

In Profile → Repositories, paste a standard GitHub repository link such as
`https://github.com/owner/project`. The loaded list must match that precise
repository, ignoring link fragments and tracking queries. Lookalike domains
and links to issues, branches or other nested pages do not match. The link is
never opened and the search does not request more data from GitHub.
