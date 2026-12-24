# «Giochi» (D-429): the free pages of the lessons the student can see (Course::Games), as a shelf (`index`) and one at a time in the whole window
# (`show`), where the page starts at once. Read-only: what he does in a game goes to the events of the lesson that pins it (LessonEventsController,
# `from: "games"`), never to a skill state; the teacher's preview sends nothing.
class GamesController < ApplicationController
  include StudentCourse
  include FramesPagesOrigin

  skip_before_action :allow_pages_frames, only: :index

  def index
    @games = games.entries
  end

  def show
    @game = games.find(params[:key]) or return page_not_found
    @practice = games.practice(@game)
  end

  private

  def games = helpers.course_games
end
