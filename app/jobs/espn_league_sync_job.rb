class EspnLeagueSyncJob < ApplicationJob
  queue_as :default

  def perform(season_year: nil)
    today = Time.current.in_time_zone('America/Indiana/Indianapolis').to_date
    season_year ||= today.month == 1 ? today.year - 1 : today.year
    failed_league_ids = []

    League.where(source: 'espn').where.not(espn_league_id: [nil, '']).find_each do |league|
      begin
        EspnSeasonLeagueMetadataSyncService.new(league: league, season_year: season_year).call
        EspnSyncService.new(league: league, season_year: season_year).call
      rescue StandardError => error
        failed_league_ids << league.id
        Rails.logger.error("ESPN sync failed for league #{league.id}: #{error.class}")
      end
    end

    raise "ESPN sync failed for league IDs: #{failed_league_ids.join(', ')}" if failed_league_ids.any?
  end
end
