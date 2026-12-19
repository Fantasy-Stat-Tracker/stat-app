# README

This README would normally document whatever steps are necessary to get the
application up and running.

Things you may want to cover:

* Ruby version

* System dependencies

* Configuration

* Database creation

* Database initialization

* How to run the test suite

* Services (job queues, cache servers, search engines, etc.)

* Deployment instructions

* ...

## ESPN league sync

Run `bin/rails espn:sync_current_season` to sync every league whose source is
`espn` and which has an ESPN league ID. The `clock` process in `Procfile` runs
the sync every Tuesday at 4:00 AM in `America/Indiana/Indianapolis`, following
daylight saving time. Deploy the code and enable exactly one `clock` process
in production; declaring the process does not start a Heroku dyno automatically.
The clock runs imports synchronously, so no separate queue worker is required.
Do not also configure an external scheduler for the same task.

For an existing season, each sync replaces the latest three completed ESPN
weeks so later score adjustments are captured. The first sync of a season
imports every completed week. Matchups that ESPN still marks `UNDECIDED` are
not recorded, and previously imported unplayed weeks are removed.

January runs refresh the previous football season; February through December
runs use the calendar year. To manually select a season, use
`EspnLeagueSyncJob.perform_now(season_year: 2026)` in the Rails console.
One league's failure does not block other leagues. Failures are logged by league
ID and the job reports an error after attempting every configured league.

ESPN playoff tiers exclude consolation matchups during the season. Once all
scheduled matchups are decided, the existing champion-bracket cleanup runs
before season statistics are rebuilt. Teams with no completed games have zeroed
statistics and do not appear in season or all-time record-book rankings.
