# Open Source Developer Command Center

A mobile-first Flutter app that turns open-source contribution into a personal developer adventure. Track GitHub activity, explore contribution history, and build momentum with locally calculated XP, levels, streaks, achievements, and quests.

The dashboard's repository workload summarizes GitHub's combined open issue
and pull-request counts for the loaded GitHub page (up to 30 owned repos). It works from
saved repository snapshots, displays which totals were reported, and opens
GitHub only when a repository shortcut is tapped. Repositories without a
reported count are not counted as zero. **View count coverage** shows exactly
which loaded repositories reported open items, reported zero or supplied no
count, without requesting GitHub or opening a browser. It does not sync assigned
tasks, notification inboxes, review requests, or CI checks.

## Product direction

- **Playful, colorful UI:** original cartoon-inspired visuals, warm accent colors, friendly progression feedback, and responsive layouts.
- **GitHub-connected:** authorized access to your profile, repositories, public activity, and contribution data.
- **Local-first:** preferences and progression live on the device; normalized GitHub snapshots are cached locally so the app can display last-known data offline and clearly label it as stale when refresh fails.
- **Privacy-aware:** GitHub credentials belong in device-secure storage, never in plain preferences or logs. Credential-deletion failures are surfaced, and a secure-storage tombstone blocks automatic restoration when the tombstone can be written.
- **Mobile-first and responsive:** designed for compact Android phones first, with adaptive layouts for larger screens.

## Current features

- Firebase email/password authentication.
- Dark, light, and system appearance modes.
- GitHub Device Authorization Flow integration.
- Dashboard, Activity, Contributions, Progress, Profile, and Settings screens. Open an Activity result to read its full stored title, repository/reference, and reported local date/time offline without resetting your filters.
- Activity announces a first load, its failure, and a retry without showing a false empty feed. Activity remembers the main event type on this device. Search text, date filters and repository-scoped filters are temporary. **Activity dates** narrows loaded events by today, the last seven local calendar dates (including today), or an unreported date. The date filter combines with search and type without fetching. Clearing a repository scope returns to the main type; **Reset activity filters** returns to **All** types and **All loaded** dates.
- In Home’s **Repository workload → View count coverage**, **View activity** opens the loaded public events for the selected repository even when its open count is zero or unavailable. Use Back to return to the same group and scroll position. This does not fetch, open a browser or represent assigned tasks.
- The dashboard previews three recent repositories. Use **Explore loaded repositories** to search by repository, owner, language, or description and sort by recent update, stars, or name. It searches the current GitHub page (up to 30 owned repositories) and works with cached data offline. **Filter repositories** combines public/private and original/fork choices with your search and sort without fetching. Closing the explorer resets its filters and search. In expanded results, **View activity** filters the already loaded public events for that repository; Back returns to the current search without fetching. With three or fewer loaded repositories, **View activity** is on the recent cards instead, even if a repository did not report workload totals.
- Home’s **Today** distinguishes GitHub’s calendar count from the number of loaded public events dated today. A missing calendar entry is not zero, and undated events do not count toward today.
- Home’s **Current streak** labels its saved or loaded evidence and distinguishes no loaded evidence from an observed zero. **Streak details** explains the longest observed run and last recorded day; opening it never refreshes GitHub.
- Home’s **Daily quest** shows the next goal it can track, or explains which data is missing. **Today’s quest details** lists each daily requirement and its observed status. Progress uses the same daily evidence, showing waiting text instead of an unobserved zero. It works from saved data, rechecks on returning after local midnight, and does not request GitHub on its own.
- Home previews the three latest loaded public events and identifies saved versus synced activity. **View loaded activity** takes you to the full local feed without fetching. If activity refresh fails, **Retry activity refresh** stays on Home and keeps the saved rows visible. If the first sync failed and there are no saved rows, Home explains the failure before the retry control and announces loading without showing an empty feed.
- **Peak reported day** identifies the strongest positive date in the selected Contributions period, shows how many dates were reported, and jumps straight to that day’s highlighted heatmap cell offline. Ties pick the latest reported date, while missing days never count as zero.
- **Inspect a date** checks any date within the selected contribution period, even outside the currently displayed heatmap weeks. It distinguishes a recorded zero from no calendar data, labels the saved or loaded source, and can jump to a separately outlined day without fetching or saving your date choice.
- Contributions explains the two seven-day trend windows and their coverage. **View comparison days** shows exact saved or loaded daily counts without mistaking unreported days for zeros.
- Profile’s **GitHub data sources** shows what each of the profile, repositories, activity and calendar can use: the latest loaded response, saved data, a check in progress, or unavailable data. An empty reported page is not an unavailable source. This view makes no GitHub requests.
- From **Profile → Repositories**, browse, search, sort and filter the connected account’s already-loaded repository page, even with only one or two entries. **View activity** opens that repository's loaded public events. Back preserves the current search while returning from Activity; leaving Repositories clears the search and filters. The explorer distinguishes a reported empty page from unavailable data. Browsing never refreshes automatically. After a failed first repository load, **Retry GitHub refresh** explicitly retries the shared GitHub sync without leaving the explorer.
- Profile’s **Contribution summary** shows the available 12-month calendar counts and source for the active account. **Open contribution history** opens the in-app calendar without fetching, sharing, or changing the saved display period.
- From Profile, **Share GitHub profile** previews and copies only the public GitHub link, even offline. It never sends a message or includes private account or progress data.
- Profile’s **Achievements** shows the current account’s loaded unlock count and opens its earned badges offline. It never reports a fake zero when progress is unavailable.
- **Level milestones** shows the next major XP checkpoint and the full path from Level 2 to Level 7 using the current account’s saved or loaded XP. The path is read-only and is not a permanent achievement record.
- Progress’s **Weekly consistency** gives an offline percentage of active days across seven completed calendar days. It shows coverage instead of an invented score when any day is unreported and makes no judgment about contribution quality.
- Local progression engine for XP, levels, streaks, achievements, and quests. On returning after a local midnight, quests and streaks update using the existing data even if GitHub cannot refresh. Weekly quests follow the local Monday through Sunday even across clock changes. Older duplicate date keys for the same quest and week count as one completion, without removing distinct weeks or rewriting saved history on read. The Weekly quest evidence panel shows the actual dates and data sources used by each goal, without inferring zero from a missing calendar day or making a provider request.
- **Settings → Notifications → Achievement unlocked** opts into foreground in-app notices for newly recorded badges on later complete syncs. **Open Progress** closes a notice and opens that tab without refreshing. The first complete sync after launch establishes a quiet baseline. Saved history, incomplete refreshes, background delivery, and progression resets do not show notices. The on-device preference is off by default; this is not Android push or a GitHub notification inbox.
- Responsive Flutter component and theme foundations.

Some integration features require external setup. The GitHub connection requires a GitHub OAuth App with Device Flow enabled. See [GitHub setup](docs/GITHUB_SETUP.md).

## Local development

Requirements: Flutter SDK compatible with the Dart constraint in `pubspec.yaml`, Android SDK/emulator for Android builds, and Git.

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

For GitHub authorization, pass the OAuth App client ID at build/run time:

```bash
flutter run --dart-define=GITHUB_OAUTH_CLIENT_ID=YOUR_CLIENT_ID
```

Do not commit OAuth secrets, Firebase private configuration, signing keys, or access tokens. Follow the repository's ignored-file rules and the setup guide.

## Architecture and plans

- [Product specification](PRODUCT_SPEC.md)
- [Architecture](ARCHITECTURE.md)
- [Development plan](DEVELOPMENT_PLAN.md)
- [GitHub integration setup](docs/GITHUB_SETUP.md)
- [Cartoon redesign and local-first architecture](docs/LOCAL_FIRST_CARTOON_DESIGN.md)

## Local-first promise and limitations

Core personal state should not require a paid app-owned database or custom server. GitHub data still requires internet access to refresh, and Firebase Authentication remains an external identity service in the current architecture. The app should show cached last-known data when possible and communicate clearly when it is stale.

## Project status

Active development. Changes are being made on feature branches and should be reviewed and tested before merging into `main`.
