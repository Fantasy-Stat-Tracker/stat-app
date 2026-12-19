class EspnSyncService
  attr_reader :espn_s2, :swid, :league_id, :season_year

  def initialize(league:, season_year:, http_client: HTTParty)
    @league = league
    @season_year = season_year
    @http_client = http_client
  end

  def call
    players_response = fetch_players_response
    games_response = fetch_games_response

    return if games_response.values.empty?
    schedule = games_response.fetch('schedule')

    ActiveRecord::Base.transaction do
      year_season = create_or_find_season
      process_players(players_response, year_season)
      process_games(schedule, year_season)
      season_complete = schedule.any? && schedule.all? { |game| !paired_game?(game) || completed_game?(game) }
      if season_complete && year_season.games.exists?(game_type: 'Playoffs')
        year_season.clean_playoffs
      end
      refresh_member_season_stats(year_season)
    end
  end

  private

  def fetch_players_response
    fetch_response('mTeam')
  end

  def fetch_games_response
    fetch_response('mMatchup')
  end

  def fetch_response(view)
    response = @http_client.get(endpoint(view), headers: { "Cookie": cookie })
    @season_year < 2018 ? response.first : response
  end

  def endpoint(view)
    if @season_year < 2018
      "https://lm-api-reads.fantasy.espn.com/apis/v3/games/ffl/leagueHistory/#{@league.espn_league_id}?seasonId=#{@season_year}&view=#{view}"
    else
      "https://lm-api-reads.fantasy.espn.com/apis/v3/games/ffl/seasons/#{@season_year}/segments/0/leagues/#{@league.espn_league_id}?view=#{view}"
    end
  end

  def cookie
    "espnAuth={\"swid\":\"#{@league.swid}\"}; espn_s2=#{@league.espn_s2};"
  end

  def create_or_find_season
    Season.find_or_create_by!(year: @season_year, league_id: @league.id)
  end

  def process_players(players_response, year_season)
    year_season.member_seasons.update_all(is_winner: false)

    players_response['teams'].each do |player|
      member = find_or_map_member(player['primaryOwner'])
      next unless member

      member_season = MemberSeason.find_or_initialize_by(
        season_id: year_season.id,
        member_id: member.id,
        espn_team_id: player['id']
      )
      member_season.is_winner = player['rankCalculatedFinal'] == 1
      member_season.save!
    end
  end

  def find_or_map_member(primary_owner)
    if primary_owner == '{36344C0F-14C1-4EB8-B569-EFC4DDD513A8}'
      @league.members.find_by(espn_id: '{672670FB-77F1-4338-8186-1E308855B6BE}')
    else
      @league.members.find_by(espn_id: primary_owner)
    end
  end

  def process_games(schedule, year_season)
    completed_games = schedule.select { |game| completed_game?(game) }
    completed_week_numbers = completed_games.map { |game| game['matchupPeriodId'] }.uniq.sort
    refresh_recent_weeks_only = year_season.games.joins(:week).where(weeks: { number: completed_week_numbers }).exists?
    weeks_to_import = refresh_recent_weeks_only ? completed_week_numbers.last(3) : completed_week_numbers

    remove_unplayed_weeks(schedule, year_season)

    weeks_to_import.each do |week_number|
      week = Week.find_or_create_by(
        number: week_number,
        season_id: year_season.id
      )
      week.games.destroy_all

      completed_games.select { |game| game['matchupPeriodId'] == week_number }.each do |game|
        playoff = week_number > (year_season.regular_season_matchup_count || 14)
        next if playoff && game['playoffTierType'].present? && game['playoffTierType'] != 'WINNERS_BRACKET'

        create_game(game, week, year_season)
      end
    end
  end

  def completed_game?(game)
    paired_game?(game) && %w[HOME AWAY TIE].include?(game['winner'])
  end

  def paired_game?(game)
    game.dig('home', 'teamId').present? && game.dig('away', 'teamId').present?
  end

  def remove_unplayed_weeks(schedule, year_season)
    schedule.group_by { |game| game['matchupPeriodId'] }.each do |week_number, games|
      next if games.any? { |game| completed_game?(game) }

      week = year_season.weeks.find_by(number: week_number)
      next unless week

      week.games.destroy_all
      week.destroy!
    end
  end

  def create_game(game, week, year_season)
    home_user_season = year_season.member_seasons.find_by(espn_team_id: game['home']['teamId'])
    away_user_season = year_season.member_seasons.find_by(espn_team_id: game['away']['teamId'])
    unless home_user_season && away_user_season
      raise ActiveRecord::RecordNotFound, "ESPN matchup in week #{week.number} contains an unmapped team"
    end

    Game.create!(
      game_type: week.number > (year_season.regular_season_matchup_count || 14) ? 'Playoffs' : 'Regular',
      week: week,
      home_score: game['home']['totalPoints'],
      away_score: game['away']['totalPoints'],
      home_id: home_user_season.member_id,
      away_id: away_user_season.member_id
    )
  end

  def refresh_member_season_stats(year_season)
    year_season.member_seasons.find_each(&:save!)
  end
end
