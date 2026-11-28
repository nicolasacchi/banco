require "test_helper"
require_relative "../support/public_api_tokens"

# Round 11a (D-411): an unknown brief name, the writing kind of the item list, `noted` findings.
class Round11aApiTest < ActionDispatch::IntegrationTest
  include PublicApiTokens

  setup { @token = ApiToken.issue!(role: "agent_claude", label: "round 11a") }

  def api(path)
    on(:api, path, headers: { "Authorization" => "Bearer #{@token}" })
    response
  end

  test "a brief name with an underscore is E-BRIEF-UNKNOWN with the names, not a routing 404" do
    api("/api/v1/briefs/lesson-law_economics")
    assert_response :not_found
    assert_equal "E-BRIEF-UNKNOWN", response.parsed_body["code"]
    assert_includes response.parsed_body["names"], "lesson-law-economics"
    assert_predicate response.headers["X-Banco-Contract"], :present?
  end

  test "items list takes kind=writing and refuses another kind" do
    api("/api/v1/items?kind=writing")
    assert_response :success
    assert_equal [], response.parsed_body["rows"]
    api("/api/v1/items?kind=nonsense")
    assert_response :not_found
  end

  test "the noted stance is for the minor findings and the responses keep the finding open" do
    assert_includes FindingResponse::STANCES, "noted"
    assert_includes LessonFindingResponse::STANCES, "noted"
    assert_equal "Review::NotedFindings", Review::NotedFindings.name
    controller = Api::V1::FindingsController.new
    assert controller.send(:still_open?, nil)
    assert controller.send(:still_open?, { stance: "noted" })
    assert_not controller.send(:still_open?, { stance: "item_right" })
  end
end
