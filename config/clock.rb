require_relative 'environment'
require 'clockwork'

Clockwork.every(1.day, 'espn.sync', at: 'Tuesday 04:00', tz: 'America/Indiana/Indianapolis') do
  EspnLeagueSyncJob.perform_now
end
