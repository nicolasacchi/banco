require "application_system_test_case"

# Ferrum's implicit browser context (the one of a startup window) is found from page targets alone (ImplicitContextFromPagesOnly in
# application_system_test_case.rb): Google Chrome starts service workers of its own in the default profile, and one of them found before
# the first page made Cuprite drive a target with no session. No browser is started: the client answers what Chrome answers.
class FerrumImplicitContextTest < ActiveSupport::TestCase
  CREATED = [ "created-context" ].freeze
  SERVICE_WORKER = { "targetId" => "sw", "type" => "service_worker", "browserContextId" => "default-context" }.freeze
  BROWSER_UI = { "targetId" => "ui", "type" => "browser_ui", "browserContextId" => "default-context" }.freeze
  STARTUP_PAGE = { "targetId" => "page", "type" => "page", "browserContextId" => "default-context" }.freeze
  OURS = { "targetId" => "ours", "type" => "page", "browserContextId" => "created-context" }.freeze

  class FakeClient
    def initialize(targets) = @targets = targets

    def command(method, **)
      case method
      when "Target.getBrowserContexts" then { "browserContextIds" => CREATED }
      when "Target.getTargets" then { "targetInfos" => @targets }
      else {}
      end
    end

    def options = Struct.new(:save_path).new(nil)
  end

  def implicit_context(*targets)
    contexts = Ferrum::Contexts.allocate
    contexts.instance_variable_set(:@client, FakeClient.new(targets))
    contexts.instance_variable_set(:@contexts, {})
    contexts.define_singleton_method(:prepare_downloads) { |_context| nil }
    contexts.send(:find_implicit_context)
  end

  test "service workers and browser UI of the default profile are not a startup window" do
    assert_nil implicit_context
    assert_nil implicit_context(SERVICE_WORKER, BROWSER_UI)
    assert_nil implicit_context(SERVICE_WORKER, OURS)
  end

  test "a page of a context Ferrum did not create is a startup window, whatever else Chrome has there" do
    context = implicit_context(SERVICE_WORKER, STARTUP_PAGE, OURS)
    assert_predicate context, :implicit?
    assert_equal "default-context", context.id
  end
end
