require 'test_helper'

class RecordbookControllerTest < ActionDispatch::IntegrationTest
  test 'record books include only played member seasons and games from the selected league' do
    user = User.create!(email: 'record-reader@example.com', password: 'password123')
    league = League.create!(name: 'Local league')
    local = league.members.create!(first_name: 'Local', last_name: 'Player', email: user.email, user: user)
    opponent = league.members.create!(first_name: 'Opponent', last_name: 'Player', email: 'opponent@example.com')
    idle = league.members.create!(first_name: 'Idle', last_name: 'Player', email: 'idle@example.com')
    foreign_league = League.create!(name: 'Foreign league')
    foreign = foreign_league.members.create!(first_name: 'Foreign', last_name: 'Player', email: 'foreign@example.com')
    foreign_opponent = foreign_league.members.create!(first_name: 'ForeignOther', last_name: 'Player', email: 'foreign-other@example.com')

    [[2015, 'fleaflicker'], [2026, 'espn']].each do |year, era|
      [[league, local, opponent], [foreign_league, foreign, foreign_opponent]].each do |owner, home, away|
        season = owner.seasons.create!(year: year)
        week = season.weeks.create!(number: 1)
        week.games.create!(home_id: home.id, away_id: away.id, home_score: 100, away_score: 90, game_type: 'Regular', era: era)
        season.member_seasons.create!(member: home)
        season.member_seasons.create!(member: away)
        season.member_seasons.create!(member: idle) if owner == league
      end
    end

    post login_path, params: { session: { email: user.email, password: 'password123' } }
    %w[game season all_time].product(['', '/espn', '/fleaflicker']).each do |kind, suffix|
      get "/league/#{league.id}/recordbook/#{kind}#{suffix}"

      assert_response :success
      assert_select 'td', text: /Local/, minimum: 1
      assert_select 'td', text: /Foreign|Idle/, count: 0
    end
  end
end
