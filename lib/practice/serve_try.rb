# frozen_string_literal: true

module Practice
  # The state-machine view of a try: its number and outcome. contested: the student sent it to the teacher
  # («Per me va bene così») and it waits; the loader then gives it the outcome :contested too. sent: he sent it, also when the teacher has settled it
  # since (it has the outcome of her verdict again, and cannot be sent twice, D-433).
  ServeTry = Data.define(:try_number, :outcome, :contested, :sent) do
    def initialize(try_number:, outcome:, contested: false, sent: contested) = super
  end
end
