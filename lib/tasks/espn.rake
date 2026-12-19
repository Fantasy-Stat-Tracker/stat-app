namespace :espn do
  desc 'Sync the current season for every configured ESPN league'
  task sync_current_season: :environment do
    EspnLeagueSyncJob.perform_now
  end
end
