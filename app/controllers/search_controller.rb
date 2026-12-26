# The student's search (D-299): lessons by card, glossary terms, topics and the exercises of the courses open to this student.
#
# Lexical only and with no model in the way (firm rule 1): this controller and everything it calls never touch an embedding
# client. The words typed are not stored anywhere: no app event, no table, no cache; `q` is filtered from the request log.
# «Vai a», on top, are the exam papers and the games (Search::Places). What is found is decided by Search::Scope::Student (the same catalog as the course pages), at the moment of the question.
class SearchController < ApplicationController
  include StudentCourse

  MAX_QUERY = 120
  LIMIT = 30

  before_action :no_store

  def show
    @query = params[:q].to_s.squish.first(MAX_QUERY)
    @scope = Search::Scope::Student.for(acting_student, view: preview_view)
    @result = find if @query.present?
    @groups = grouped(@result.hits) if @result
    @places = places if @query.present?
    response.headers["Referrer-Policy"] = "no-referrer"
  end

  private

  # nil when the search had no answer in its time (D-441): the page says to try again, and «Vai a» still answers.
  def find
    Search::Engine.new(scope: @scope).call(@query, limit: LIMIT)
  rescue Search::Engine::Busy
    @busy = true
    nil
  end

  # «Vai a» (D-440): the exam papers and the games, matched against his catalogs. A misspelled word is forgiven only when nothing was found as it was typed, or
  # when another word says that he wants a paper or a game («prova desame»), whatever the index has found.
  def places
    finder = Search::Places.new(exams: helpers.course_exams, games: helpers.course_games)
    found = finder.call(@query)
    found = finder.call(@query, typos: true) if found.empty? && (@result.nil? || @result.hits.empty? || @result.only_corrected? || finder.named?(@query))
    found
  end

  ORDER = %w[topic lesson_card glossary_term practice_item].freeze

  # [[kind, [hit]]] in the order a student reads them, only the kinds that have hits.
  def grouped(hits)
    hits.group_by(&:kind).sort_by { |kind, _| ORDER.index(kind) || ORDER.size }
  end
end
