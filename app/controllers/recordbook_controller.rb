class RecordbookController < ApplicationController
  before_action :require_user
  before_action :set_current_league
  before_action :set_recordbook_data

  def game_index
    @games = @record_games
    @game_highscore = @games.order(:total_score).last(5).reverse
    @game_lowscore = @games.order(:total_score).first(5)
    @single_game_high = order_highscores(@games).last(5).reverse
    @single_game_low = order_highscores(@games).first(5)
  end

  def game_espn
    @games = @record_games.where(era: "espn")
    @game_highscore = @games.order(:total_score).last(5).reverse
    @game_lowscore = @games.order(:total_score).first(5)
    @single_game_high = order_highscores(@games).last(5).reverse
    @single_game_low = order_highscores(@games).first(5)
  end

  def game_fleaflicker
    @games = @record_games.where(era: "fleaflicker")
    @game_highscore = @games.order(:total_score).last(5).reverse
    @game_lowscore = @games.order(:total_score).first(5)
    @single_game_high = order_highscores(@games).last(5).reverse
    @single_game_low = order_highscores(@games).first(5)
  end

  def season_index
    @seasons = @record_seasons
    @most_points = @seasons.order(:points).last(5).reverse
    @least_points = @seasons.order(:points).first(5)
    @most_ppg = @seasons.order(:points_per_game).last(5).reverse
    @most_regular_season_points = @seasons.order(:regular_season_points).last(5).reverse
    @most_playoff_points = @seasons.order(:playoff_points).last(5).reverse
    @most_wins = @seasons.order(:wins).last(5).reverse
    @most_losses = @seasons.order(:losses).last(5).reverse
    @close_games = @seasons.order(:close_games).last(5).reverse
    @close_wins = @seasons.order(:close_wins).last(5).reverse
    @close_losses = @seasons.order(:close_losses).last(5).reverse
    @win_percentage = @seasons.order(:win_percentage).last(5).reverse
  end

  def season_espn
    @seasons = @record_seasons.where("member_seasons.year > ?", 2015)
    @most_points = @seasons.order(:points).last(5).reverse
    @least_points = @seasons.order(:points).first(5)
    @most_ppg = @seasons.order(:points_per_game).last(5).reverse
    @most_regular_season_points = @seasons.order(:regular_season_points).last(5).reverse
    @most_playoff_points = @seasons.order(:playoff_points).last(5).reverse
    @most_wins = @seasons.order(:wins).last(5).reverse
    @most_losses = @seasons.order(:losses).last(5).reverse
    @close_games = @seasons.order(:close_games).last(5).reverse
    @close_wins = @seasons.order(:close_wins).last(5).reverse
    @close_losses = @seasons.order(:close_losses).last(5).reverse
    @win_percentage = @seasons.order(:win_percentage).last(5).reverse
  end

  def season_fleaflicker
    @seasons = @record_seasons.where("member_seasons.year < ?", 2016)
    @most_points = @seasons.order(:points).last(5).reverse
    @least_points = @seasons.order(:points).first(5)
    @most_ppg = @seasons.order(:points_per_game).last(5).reverse
    @most_regular_season_points = @seasons.order(:regular_season_points).last(5).reverse
    @most_playoff_points = @seasons.order(:playoff_points).last(5).reverse
    @most_wins = @seasons.order(:wins).last(5).reverse
    @most_losses = @seasons.order(:losses).last(5).reverse
    @close_games = @seasons.order(:close_games).last(5).reverse
    @close_wins = @seasons.order(:close_wins).last(5).reverse
    @close_losses = @seasons.order(:close_losses).last(5).reverse
    @win_percentage = @seasons.order(:win_percentage).last(5).reverse
  end

  def all_time_index
    @wins = order_all_time(:wins).sort_by {|member, wins| wins}.last(5).reverse
    @losses = order_all_time(:losses).sort_by {|member, losses| losses}.last(5).reverse
    @playoff_wins = order_all_time(:playoff_wins).sort_by {|member, wins| wins}.last(5).reverse
    @playoff_losses = order_all_time(:playoff_losses).sort_by {|member, losses| losses}.last(5).reverse
    @points = order_all_time(:points).sort_by {|member, points| points}.last(5).reverse
  end

  def all_time_espn
    @wins = order_all_time(:wins, 2015, ">").sort_by {|member, wins| wins}.last(5).reverse
    @losses = order_all_time(:losses, 2015, ">").sort_by {|member, losses| losses}.last(5).reverse
    @playoff_wins = order_all_time(:playoff_wins, 2015, ">").sort_by {|member, wins| wins}.last(5).reverse
    @playoff_losses = order_all_time(:playoff_losses, 2015, ">").sort_by {|member, losses| losses}.last(5).reverse
    @points = order_all_time(:points, 2015, ">").sort_by {|member, points| points}.last(5).reverse
  end

  def all_time_fleaflicker
    @wins = order_all_time(:wins, 2016, "<").sort_by {|member, wins| wins}.last(5).reverse
    @losses = order_all_time(:losses, 2016, "<").sort_by {|member, losses| losses}.last(5).reverse
    @playoff_wins = order_all_time(:playoff_wins, 2016, "<").sort_by {|member, wins| wins}.last(5).reverse
    @playoff_losses = order_all_time(:playoff_losses, 2016, "<").sort_by {|member, losses| losses}.last(5).reverse
    @points = order_all_time(:points, 2016, "<").sort_by {|member, points| points}.last(5).reverse
  end

  private

  def set_recordbook_data
    league = League.find(@league_id)
    @record_games = Game.joins(:week).where(weeks: { season_id: league.seasons.select(:id) })
    @record_seasons = league.member_seasons.with_games
  end

  def order_highscores(games)
    scores_arr = []
    games.each do |game|
      scores_arr << [game.home_score, game.home_id, game.year, game.week.number]
      scores_arr << [game.away_score, game.away_id, game.year, game.week.number]
    end
    scores_arr.sort_by!{|game_arr| game_arr[0]}
  end

  def order_all_time(value_string, where_param = nil, sign = nil)
    hash = {}
    League.find(@league_id).members.each do |member|
      if where_param
        seasons = @record_seasons.where(member_id: member.id).where("member_seasons.year #{sign} ?", where_param)
      else
        seasons = @record_seasons.where(member_id: member.id)
      end
      next unless seasons.exists?

      arr = []
      seasons.each do |season|
        arr << season.send(value_string)
      end
      hash[member.id] = arr.sum
    end
    hash
  end
end
