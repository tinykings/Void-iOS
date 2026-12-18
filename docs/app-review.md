# [void] — Guideline 2.1 resubmission

## Before submitting (internal checklist)

- Compare these notes with the exact build selected in App Store Connect. They describe the current source, which may differ from the earlier submission.
- Test the release build on supported physical devices. Try a fresh library without iCloud, relaunch to verify persistence, then check sync with iCloud enabled and the production CloudKit schema. Verify live search, artwork, trailers, Stream and Deals without a personal API key.
- Record on a physical iPhone running the latest public iOS. Start on the Home Screen, launch [void], then follow steps 1–4 below in order. Show the results of each action. Finish with Settings → iCloud status. Avoid showing personal information or keys.
- Replace both bracketed instructions below. Test the recording link in a signed-out browser. Verify rights for each provider, including artwork, embedded trailers and HowLongToBeat data. Supply applicable terms, licenses or written permissions; attribution and API access alone do not establish distribution rights. Never send API secrets.
- Paste only the completed notes below into **App Store Connect → App Review Information → Notes**, attach supporting documents as applicable, and resubmit.

## App Review Notes

1. Screen recording

[Insert accessible video URL, physical iPhone model, iOS version and build number.]

2. Purpose and audience

[void] is a personal organizer for movie fans, TV viewers and gamers. It brings separate watchlists and game backlogs into one Playlist, keeps a History of completed titles, and helps people decide what to watch or play next using streaming availability, recommendations and game prices. It does not stream full movies or shows, distribute games or sell subscriptions.

3. Setup and walkthrough

Use an internet connection for catalog searches and current availability and prices. No demo credentials, sample files or personal API keys are required. The iPhone app does not create accounts or have a login or account deletion flow. It saves the library locally without iCloud and syncs automatically when iCloud is available. The companion website is optional. Lists are private; there are no public posts, messaging or other users to report or block. No features require payment.

1. Search opens automatically for an empty library. Otherwise, tap the magnifying glass at bottom right. Search for Stranger Things, tap the show poster, and tap + Playlist. Dismiss the details and tap Done to see the Playlist.
2. Open the bottom-left filter menu and select Stream to see US subscription services carrying Playlist titles. Tap the bookmark to return to Playlist.
3. Search for Hades, select the game and add it to Playlist. Leave it unpurchased. Close Search and select Deals from the bottom-left menu to see available Steam game prices. Tap the bookmark to return.
4. Open Stranger Things, tap Mark Played, then tap the heart. Dismiss the details and tap the clock icon to see History. The bottom-left menu includes Favorites and Recommendations based on favorite movies and shows. Settings in that menu shows iCloud sync status.

4. External services

- Apple iCloud / CloudKit: private library sync. The optional companion website uses the same Apple Account.
- Cloudflare Workers: backend for catalog, availability and price requests.
- TMDB: movie and TV metadata, artwork and recommendations. JustWatch via TMDB: streaming availability.
- IGDB (server authentication via Twitch): game metadata and artwork. HowLongToBeat: game completion times.
- GG.deals: Steam game prices and external deal links. Users may optionally supply their own GG.deals key in Settings, stored in iCloud Keychain.
- YouTube: embedded trailers where available.

5. Regions

The app offers the same features across regions. Stream always shows US availability, and Deals always shows US prices in USD for Steam games. These do not switch to the device's region. Third-party videos and linked services may have local restrictions.

6. Third-party material

[void] is not a regulated service. It displays third-party catalog information and artwork, embeds trailers and links to external services. It does not host full films, TV episodes or game downloads.

[Identify the permissions or applicable terms covering the material in this build and link to or name the supporting documents supplied with this submission.]
