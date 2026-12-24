require "application_system_test_case"
require_relative "../support/student_ui_rows"
require_relative "../support/student_session"

# D-432: an answer of the entry test that went out by itself (a retry, a new load of the page) and was refused as incomplete comes back with its question: what he chose is
# there, the row left empty is marked and the message says why. Before, the question came back empty and silent.
class RefusedOnRetryTest < ApplicationSystemTestCase
  include StudentUiRows
  include StudentSession

  MISSING_ROW = "Manca una risposta: scegli una risposta per ogni riga".freeze

  setup do
    build_ui_subject(components: %w[matching])
    release_diagnosis!
    sign_in_as :student
    visit "/diagnosis"
    click_button "Comincia"
    click_button "Comincia"
    assert_selector "[data-controller=sitting][data-ready=true]", wait: 20
    @chosen = all(".match-row").first(3).map do |row|
      select = row.find("select")
      select.all("option").find { |option| option.value.present? && !option.disabled? }.select_option
      [ row.find("label").text, select.value ]
    end
  end

  teardown do
    page.driver.current_page.network.offline = false
    SessionExpiry.reset!
    sign_out_env
  end

  def assert_given_back
    assert_selector "[data-sitting-target=status]", text: MISSING_ROW, wait: 20
    assert_selector "[data-sitting-target=heading]", text: /Domanda 1\z/
    assert_equal @chosen, all(".match-row").first(3).map { |row| [ row.find("label").text, row.find("select").value ] }
    assert_selector ".match-row.missing", count: 1
    assert_button "Invia"
    assert_equal 0, Attempt.count
  end

  test "refused on the retry" do
    page.driver.current_page.network.offline = true
    click_button "Invia"
    assert_text "Non riesco a salvare ora."
    page.driver.current_page.network.offline = false
    page.execute_script("window.dispatchEvent(new Event('online'))")
    assert_given_back
  end

  test "refused after a new load of the page" do
    SessionExpiry.mode = :unauthorized
    click_button "Invia"
    assert_text "La tua risposta è salvata su questo computer."
    SessionExpiry.mode = nil
    visit current_path
    click_button "Riprendi"
    assert_given_back
  end
end
