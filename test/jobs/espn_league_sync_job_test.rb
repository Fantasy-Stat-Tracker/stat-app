require 'test_helper'
require 'minitest/mock'

class EspnLeagueSyncJobTest < ActiveJob::TestCase
  test 'a failed league does not block healthy leagues and failures remain visible' do
    failed = League.create!(source: 'espn', espn_league_id: 'bad')
    healthy = League.create!(source: 'espn', espn_league_id: 'good')
    other = League.create!(source: 'other', espn_league_id: 'other')
    http_get = lambda do |url, headers:|
      raise 'Expired credentials' if url.include?('/leagues/bad?')
      response_for(url)
    end

    HTTParty.stub(:get, http_get) do
      error = assert_raises(RuntimeError) { EspnLeagueSyncJob.perform_now(season_year: 2026) }
      assert_includes error.message, failed.id.to_s
    end

    assert_equal 'Synced league', healthy.seasons.find_by!(year: 2026).league_name
    assert_empty other.seasons
  end

  test 'scheduled runs use the previous season in January and calendar year afterward' do
    league = League.create!(source: 'espn', espn_league_id: '12345')
    HTTParty.stub(:get, ->(url, headers:) { response_for(url) }) do
      travel_to Time.utc(2027, 1, 5, 9) do
        EspnLeagueSyncJob.perform_now
        assert_equal [2026], league.seasons.pluck(:year)
      end
      travel_to Time.utc(2027, 2, 2, 9) do
        EspnLeagueSyncJob.perform_now
        assert_equal [2026, 2027], league.seasons.order(:year).pluck(:year)
        EspnLeagueSyncJob.perform_now(season_year: 2025)
        assert league.seasons.exists?(year: 2025)
      end
    end
  end

  private

  def response_for(url)
    case url
    when /view=mSettings/
      { 'settings' => { 'name' => 'Synced league' } }
    when /view=mTeam/
      { 'teams' => [] }
    when /view=mMatchup/
      { 'schedule' => [] }
    else
      raise "Unexpected request: #{url}"
    end
  end
end
