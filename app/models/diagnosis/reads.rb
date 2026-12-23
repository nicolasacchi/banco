module Diagnosis
  # What one request (or job, or test) has already read from the diagnosis ledger (LedgerReads): the plan and the events of a
  # run, what a run derives to on its own. A page that lists eleven subjects used to load the plan of every run once for every
  # subject.
  #
  #   Diagnosis::Reads.fetch(:plan, run.id, true) { ... }   # the block runs once while the ledger stands still
  class Reads < LedgerReads
    # Every table whose rows PlanLoader or EventLoader read for a run: the runs and their events, the attempts and
    # their gradings, the teacher's decisions, the retry exhaustions, the validation verdicts that say which
    # items are served and the skill graphs that foreign skills come from. (Revisions, instances and the served
    # detail rows are immutable once a run points at them.)
    self.watermarks = [ "diagnosis_runs", "diagnosis_events", "attempts", "attempt_gradings", "decisions",
                        [ "app_events", "kind = 'grade_retries_exhausted'" ], "item_validations", "skill_graph_revisions" ]
  end
end
