require "application_system_test_case"
require_relative "../support/decision_world"
require_relative "../support/grading_review_world"
require_relative "../support/student_session"

# D-433 in Chrome: from the Cruscotto to «Contestazioni», where the teacher reads the question drawn as he saw it, his answer and the right one, and decides with one click.
class ContestDecisionSystemTest < ApplicationSystemTestCase
  include DecisionWorld # the decisions are on
  include GradingReviewWorld
  include StudentSession

  setup do
    build_grading_review_world
    sign_in_as :teacher
  end

  teardown { sign_out_env }

  test "the teacher follows the line of the home, reads the contest and decides; it leaves the open ones and the count" do
    visit "/teacher"
    find("#dashboard-newtab").uncheck # the links open in this tab
    find("li[data-todo=contests] a", text: "2 risposte contestate da decidere.").click
    assert_selector "#open-contests-title", text: "Da decidere"
    within("#contest-practice-#{@contested_try.id}") do
      assert_selector ".q-render .prompt", text: "Negativa: My parents ___ meat."
      assert_selector ".q-render input[disabled]"
      assert_selector "[data-student-text]", text: "play"
      assert_selector "[data-contest-key]", text: "don't eat"
      assert_field "Motivo, in una riga", with: "Deciso dal docente in «Contestazioni»."
      click_button "Ha ragione il correttore"
    end
    assert_selector ".flash", text: "Risposta risolta."
    assert_no_selector "#contest-practice-#{@contested_try.id}"
    find("#settled-contests summary").click
    assert_selector "#settled-practice-#{@contested_try.id}", text: "Sbagliata"
    assert_equal "wrong", JSON.parse(Decision.where(kind: "resolve_attempt").order(:id).last.payload_json)["verdict"]
    within("#contest-lesson_check-#{@lesson_contest.id}") do
      assert_selector "[data-contest-task]", text: "Costruisci la frase."
      assert_link "Vai a «Rimanda la lezione»", href: "/teacher/subjects/math/topics/#{TOPIC}#lesson-send-back"
    end
    visit "/teacher"
    assert_selector "li[data-todo=contests]", text: "Una risposta contestata da decidere."
  end
end
