require 'test_helper'
require 'minitest/mock'
require 'clockwork'

class EspnScheduleTest < ActiveSupport::TestCase
  test 'the production clock syncs Tuesdays at four Eastern across daylight saving transitions' do
    league = League.create!(source: 'espn', espn_league_id: '12345')
    original_manager = Clockwork.manager
    Clockwork.manager = Clockwork::Manager.new
    load Rails.root.join('config/clock.rb')
    revision = 0
    http_get = lambda do |url, headers:|
      case url
      when /view=mSettings/
        revision += 1
        { 'settings' => { 'name' => "Revision #{revision}" } }
      when /view=mTeam/
        { 'teams' => [] }
      when /view=mMatchup/
        { 'schedule' => [] }
      else
        raise "Unexpected request: #{url}"
      end
    end

    HTTParty.stub(:get, http_get) do
      [
        [Time.utc(2027, 3, 8, 9), 0],   # Monday
        [Time.utc(2027, 3, 9, 8), 0],   # Tuesday, 3 AM EST
        [Time.utc(2027, 3, 9, 9), 1],   # Tuesday, 4 AM EST
        [Time.utc(2027, 3, 9, 9, 0, 1), 1],
        [Time.utc(2027, 3, 16, 8), 2],  # Tuesday, 4 AM EDT, only 167 hours later
        [Time.utc(2027, 3, 16, 9), 2],
        [Time.utc(2027, 11, 2, 8), 3],  # Tuesday, 4 AM EDT
        [Time.utc(2027, 11, 9, 8), 3],  # Tuesday, 3 AM EST
        [Time.utc(2027, 11, 9, 9), 4]   # Tuesday, 4 AM EST
      ].each do |time, expected_revision|
        travel_to(time) { Clockwork.manager.tick(time) }
        if expected_revision.zero?
          assert_empty league.seasons
        else
          assert_equal "Revision #{expected_revision}", league.seasons.find_by!(year: 2027).league_name
        end
      end
    end
  ensure
    Clockwork.manager = original_manager
  end
end
