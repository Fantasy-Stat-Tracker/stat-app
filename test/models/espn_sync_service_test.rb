require 'test_helper'

class EspnSyncServiceTest < ActiveSupport::TestCase
  class FakeHttpClient
    attr_reader :requests

    def initialize(responses)
      @responses = responses
      @requests = []
    end

    def get(url, headers:)
      @requests << { url: url, headers: headers }
      @responses.shift
    end
  end

  test 'records ESPN final standings champion for playoff cleanup' do
    league = League.create!(
      name: 'League', start_year: 2024, source: 'espn', espn_league_id: '12345',
      espn_s2: 'session-token', swid: '{member-id}'
    )
    champion = league.members.create!(first_name: 'Champion', last_name: 'Member', email: 'champion@example.com', espn_id: '{champion}')
    runner_up = league.members.create!(first_name: 'Runner', last_name: 'Up', email: 'runner-up@example.com', espn_id: '{runner-up}')
    http_client = FakeHttpClient.new([
      {
        'teams' => [
          { 'id' => 1, 'primaryOwner' => '{champion}', 'rankCalculatedFinal' => 1 },
          { 'id' => 2, 'primaryOwner' => '{runner-up}', 'rankCalculatedFinal' => 2 }
        ]
      },
      { 'schedule' => [] }
    ])

    EspnSyncService.new(league: league, season_year: 2024, http_client: http_client).call

    season = league.seasons.find_by!(year: 2024)
    assert_equal champion, season.winning_member
    assert_equal true, season.member_seasons.find_by!(member: champion).is_winner
    assert_equal false, season.member_seasons.find_by!(member: runner_up).is_winner
    assert_equal(
      'https://lm-api-reads.fantasy.espn.com/apis/v3/games/ffl/seasons/2024/segments/0/leagues/12345?view=mTeam',
      http_client.requests.first[:url]
    )
  end

  test 'uses the historical mTeam endpoint and unwraps its response' do
    league = League.create!(name: 'League', start_year: 2017, source: 'espn', espn_league_id: '12345')
    champion = league.members.create!(first_name: 'Champion', last_name: 'Member', email: 'champion@example.com', espn_id: '{champion}')
    http_client = FakeHttpClient.new([
      [{ 'teams' => [{ 'id' => 1, 'primaryOwner' => '{champion}', 'rankCalculatedFinal' => 1 }] }],
      [{ 'schedule' => [] }]
    ])

    EspnSyncService.new(league: league, season_year: 2017, http_client: http_client).call

    assert_equal champion, league.seasons.find_by!(year: 2017).winning_member
    assert_equal(
      'https://lm-api-reads.fantasy.espn.com/apis/v3/games/ffl/leagueHistory/12345?seasonId=2017&view=mTeam',
      http_client.requests.first[:url]
    )
  end

  test 'first sync imports every completed week and excludes future matchups' do
    league, home, away = create_league_and_members
    http_client = FakeHttpClient.new([
      players_response,
      {
        'schedule' => [
          matchup(week: 1, home_score: 101.5, away_score: 99.0),
          matchup(week: 2, home_score: 95.0, away_score: 110.0, winner: 'AWAY'),
          matchup(week: 3, home_score: 0.0, away_score: 0.0, winner: 'UNDECIDED')
        ]
      }
    ])

    EspnSyncService.new(league: league, season_year: 2026, http_client: http_client).call

    season = league.seasons.find_by!(year: 2026)
    assert_equal [1, 2], season.weeks.order(:number).pluck(:number)
    assert_equal 2, season.games.count
    assert_equal 101.5, season.games.find_by!(week_number: 1).home_score
    assert_equal 1, season.member_seasons.find_by!(member: home).wins
    assert_equal 1, season.member_seasons.find_by!(member: home).losses
    assert_equal 1, season.member_seasons.find_by!(member: away).wins
  end

  test 'existing season replaces only the latest three completed weeks and removes unplayed data' do
    league, home, away = create_league_and_members
    season = league.seasons.create!(year: 2026)
    home_season = season.member_seasons.create!(member: home, espn_team_id: 1)
    season.member_seasons.create!(member: away, espn_team_id: 2)
    old_week = season.weeks.create!(number: 1)
    old_week.games.create!(home_score: 80, away_score: 70, home_id: home.id, away_id: away.id, game_type: 'Regular')
    future_week = season.weeks.create!(number: 6)
    future_week.games.create!(home_score: 0, away_score: 0, home_id: home.id, away_id: away.id, game_type: 'Regular')
    home_season.save!

    http_client = FakeHttpClient.new([
      players_response,
      {
        'schedule' => [
          matchup(week: 1, home_score: 81, away_score: 70),
          matchup(week: 2, home_score: 82, away_score: 70),
          matchup(week: 3, home_score: 83, away_score: 70),
          matchup(week: 4, home_score: 84, away_score: 70),
          matchup(week: 5, home_score: 85, away_score: 70),
          matchup(week: 6, home_score: 0, away_score: 0, winner: 'UNDECIDED')
        ]
      }
    ])

    EspnSyncService.new(league: league, season_year: 2026, http_client: http_client).call

    assert_equal [1, 3, 4, 5], season.weeks.order(:number).pluck(:number)
    assert_equal 80, season.games.find_by!(week_number: 1).home_score
    assert_equal 83, season.games.find_by!(week_number: 3).home_score
    assert_equal 85, season.games.find_by!(week_number: 5).home_score
    assert_nil season.weeks.find_by(number: 6)
    assert_equal 4, season.member_seasons.find_by!(member: home).reload.wins
  end

  test 'removing the only unplayed games clears cached records and points' do
    league, home, away = create_league_and_members
    season = league.seasons.create!(year: 2026)
    week = season.weeks.create!(number: 1)
    week.games.create!(home_id: home.id, away_id: away.id, home_score: 5, away_score: 0, game_type: 'Regular')
    season.member_seasons.create!(member: home, espn_team_id: 1)
    season.member_seasons.create!(member: away, espn_team_id: 2)

    sync(league, [matchup(week: 1, home_score: 5, away_score: 0, winner: 'UNDECIDED')])

    assert_empty season.games
    season.member_seasons.each do |member_season|
      assert_equal [0, 0, 0, 0, 0, 0], member_season.attributes.values_at(
        'wins', 'losses', 'points', 'points_per_game', 'win_percentage', 'close_games'
      )
    end
    assert_empty season.member_seasons.with_games
  end

  test 'partial weeks and byes do not give idle teams records or abort the sync' do
    league, home, away = create_league_and_members
    idle = league.members.create!(first_name: 'Idle', last_name: 'Member', email: 'idle@example.com', espn_id: '{idle}')
    players = players_response
    players['teams'] << { 'id' => 3, 'primaryOwner' => idle.espn_id }
    bye = { 'matchupPeriodId' => 1, 'winner' => 'HOME', 'home' => { 'teamId' => 3, 'totalPoints' => 20 } }

    sync(league, [matchup(week: 1, home_score: 12, away_score: 10), bye], players: players)

    season = league.seasons.find_by!(year: 2026)
    assert_equal 1, season.games.count
    idle_stats = season.member_seasons.find_by!(member: idle)
    assert_equal [0, 0, 0, 0], [idle_stats.wins, idle_stats.losses, idle_stats.points, idle_stats.win_percentage]
    assert_equal [home.id, away.id].sort, season.member_seasons.with_games.pluck(:member_id).sort
  end

  test 'score corrections reverse winners without duplicates and failures roll back replacements' do
    league, home, away = create_league_and_members
    sync(league, [matchup(week: 1, home_score: 101, away_score: 100)])
    sync(league, [matchup(week: 1, home_score: 99, away_score: 100, winner: 'AWAY')])
    season = league.seasons.find_by!(year: 2026)

    assert_equal 1, season.games.count
    assert_equal away.id, season.games.first.winner_id
    assert_equal home.id, season.games.first.loser_id
    assert_equal [0, 1, 99], season.member_seasons.find_by!(member: home).attributes.values_at('wins', 'losses', 'points')

    unmapped_game = matchup(week: 1, home_score: 50, away_score: 40)
    unmapped_game['away']['teamId'] = 99
    assert_raises(ActiveRecord::RecordNotFound) { sync(league, [unmapped_game]) }
    assert_equal 1, season.games.count
    assert_equal [99, 100], [season.games.first.home_score, season.games.first.away_score]
  end

  test 'completed ties count points without inventing wins or losses' do
    league, home, away = create_league_and_members
    sync(league, [matchup(week: 1, home_score: 20, away_score: 20, winner: 'TIE')])
    season = league.seasons.find_by!(year: 2026)

    assert_nil season.games.first.winner_id
    assert_nil season.games.first.loser_id
    season.member_seasons.each do |member_season|
      assert_equal [0, 0, 20, 0.5], member_season.attributes.values_at('wins', 'losses', 'points', 'win_percentage')
    end
  end

  test 'matching ESPN owner and team IDs in another league or season cannot capture imported games' do
    other_league, other_home, other_away = create_league_and_members
    sync(other_league, [matchup(week: 1, home_score: 10, away_score: 9)])
    league, home, away = create_league_and_members
    previous = league.seasons.create!(year: 2025)
    previous.member_seasons.create!(member: home, espn_team_id: 1)
    previous.member_seasons.create!(member: away, espn_team_id: 2)

    sync(league, [matchup(week: 1, home_score: 40, away_score: 30)])

    game = league.seasons.find_by!(year: 2026).games.first
    assert_equal [home.id, away.id], [game.home_id, game.away_id]
    assert_equal [other_home.id, other_away.id], other_league.seasons.find_by!(year: 2026).games.first.attributes.values_at('home_id', 'away_id')
    assert_equal 10, other_league.seasons.find_by!(year: 2026).games.first.home_score
    assert_empty previous.games
  end

  test 'repeated final season imports preserve champion bracket cleanup before rebuilding records' do
    league, home, away = create_league_and_members
    players = players_response
    [3, 4].each do |id|
      member = league.members.create!(first_name: "Semi#{id}", last_name: 'Member', email: "semi#{id}@example.com", espn_id: "{semi#{id}}")
      players['teams'] << { 'id' => id, 'primaryOwner' => member.espn_id, 'rankCalculatedFinal' => id }
    end
    schedule = [[15, 1, 3], [15, 2, 4], [16, 1, 2], [16, 3, 4]].map do |week, home_id, away_id|
      game = matchup(week: week, home_score: 100, away_score: 90)
      game['home']['teamId'] = home_id
      game['away']['teamId'] = away_id
      game
    end

    2.times do
      sync(league, schedule, players: players)
      season = league.seasons.find_by!(year: 2026)
      assert_equal 3, season.games.count
      assert_equal 1, season.games.where(week_number: 16).count
      assert_equal [2, 0, 200], season.member_seasons.find_by!(member: home).attributes.values_at('playoff_wins', 'playoff_losses', 'playoff_points')
      semifinalist = season.member_seasons.find_by!(espn_team_id: '3')
      assert_equal [0, 1, 90], [semifinalist.playoff_wins, semifinalist.playoff_losses, semifinalist.playoff_points]
    end
  end

  test 'ongoing playoffs keep completed championship bracket games and exclude consolation games' do
    league, home, away = create_league_and_members
    semifinal = matchup(week: 15, home_score: 100, away_score: 90).merge('playoffTierType' => 'WINNERS_BRACKET')
    consolation = matchup(week: 15, home_score: 30, away_score: 20).merge('playoffTierType' => 'LOSERS_CONSOLATION')
    final = matchup(week: 16, home_score: 0, away_score: 0, winner: 'UNDECIDED')

    sync(league, [semifinal, consolation, final])

    season = league.seasons.find_by!(year: 2026)
    assert_equal 1, season.games.count
    assert_equal 100, season.games.first.home_score
    assert_equal 1, season.member_seasons.find_by!(member: home).playoff_wins
    assert_equal 1, season.member_seasons.find_by!(member: away).playoff_losses
  end

  private

  def sync(league, schedule, players: players_response)
    http_client = FakeHttpClient.new([players, { 'schedule' => schedule }])
    EspnSyncService.new(league: league, season_year: 2026, http_client: http_client).call
  end

  def create_league_and_members
    league = League.create!(
      name: 'League', start_year: 2026, source: 'espn', espn_league_id: '12345',
      espn_s2: 'session-token', swid: '{member-id}'
    )
    home = league.members.create!(first_name: 'Home', last_name: 'Member', email: 'home@example.com', espn_id: '{home}')
    away = league.members.create!(first_name: 'Away', last_name: 'Member', email: 'away@example.com', espn_id: '{away}')
    [league, home, away]
  end

  def players_response
    {
      'teams' => [
        { 'id' => 1, 'primaryOwner' => '{home}', 'rankCalculatedFinal' => 1 },
        { 'id' => 2, 'primaryOwner' => '{away}', 'rankCalculatedFinal' => 2 }
      ]
    }
  end

  def matchup(week:, home_score:, away_score:, winner: 'HOME')
    {
      'matchupPeriodId' => week,
      'winner' => winner,
      'home' => { 'teamId' => 1, 'totalPoints' => home_score },
      'away' => { 'teamId' => 2, 'totalPoints' => away_score }
    }
  end
end
