# «Giochi» (D-429): the student's games for the pages that lead to them (the menu, Oggi). One read model for the request.
module GamesHelper
  def course_games = @_course_games ||= Course::Games.new(student_course)

  # The key of a page has a dot (geography.il-globo); it is the whole last segment.
  def game_href(key) = spath("/games/#{key}")
end
