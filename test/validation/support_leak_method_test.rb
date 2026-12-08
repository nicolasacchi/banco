require "test_helper"
require_relative "../support/validation_fixtures"

# D-418: E-SUPPORT-LEAK on a method line. A numeric key is no leak in a line that gives the shape or the range of the answer («di 4 cifre», «da 1 a 6»); a number stated as a
# value, and a word key anywhere in a line, still are.
class SupportLeakMethodTest < ActiveSupport::TestCase
  F = ValidationFixtures
  CODE = "E-SUPPORT-LEAK".freeze

  def leaks(component, format, answer, errors: [], stem: "Quante proposizioni ci sono?")
    unit = Validation::Units::Unit.new(path: "", skill: F::SKILL, component: component, body: { "kind" => "practice_item" }, generator: false, instances: [])
    inst = { "display" => { "stem_it" => stem, "answer_format_it" => format }, "answer" => answer, "errors" => errors, "solution" => { "steps" => [ { "text_it" => "Ragiona." } ], "final" => "Fatto." } }
    Validation::InstanceChecks.new(unit, context: F.context, subject: "italian").call(inst, label: "/instances/0").select { |f| f.code == CODE }.map(&:field)
  end

  test "a number in the shape or the range of the answer is not the key" do
    errors = [ { "code" => "off_by_one", "value" => 3 } ]
    [ "Scrivi un numero di 4 cifre.", "Scrivi il numero con 2 decimali.", "Scrivi un numero intero da 1 a 6.", "Scrivi un numero tra 3 e 5.", "Scrivi una sola parola di 4 lettere." ].each do |line|
      assert_empty leaks("number", line, 4, errors: errors), line
    end
    assert_empty leaks("fraction", "Scrivi la frazione, con 2 cifre al denominatore.", { "n" => 2, "d" => 3 })
  end

  test "a number stated as a value is still a leak" do
    [ "Scrivi il numero, per esempio 4.", "Il risultato è 4.", "Scrivi 4 oppure un altro numero." ].each do |line|
      assert_equal [ "/instances/0/display/answer_format_it" ], leaks("number", line, 4), line
    end
    assert_equal [ "/instances/0/display/answer_format_it" ], leaks("number", "Scrivi un numero di 4 cifre, per esempio 3.", 4, errors: [ { "code" => "x", "value" => 3 } ])
  end

  test "a word key in a method line is a leak: the line would tell it" do
    assert_equal [ "/instances/0/display/answer_format_it" ], leaks("normalized_text", "Scrivi il tipo di narratore.", "narratore", stem: "Chi racconta la storia?")
    assert_empty leaks("normalized_text", "Scrivi una parola sola.", "narratore", stem: "Chi racconta la storia?")
  end
end
