# D-411: a new stance of the author's answer to a finding, `noted` («Annotato per la prossima revisione»): the finding stays open, the author will take it with
# the next revision of the item or the lesson. finding_responses and lesson_finding_responses have a CHECK on the stance, and SQLite cannot change a constraint
# in place, so the table is rebuilt as in AddStudentWithdrawnCommentEvent: Rails copies the rows with their ids (the children keep their foreign keys, checked
# below) and the append-only triggers are installed again. `noted` has no revision, like the answers `item_right` and `lesson_right`: the other CHECK
# (stance = 'fixed') = (revision IS NOT NULL) is unchanged.
class AddNotedFindingResponse < ActiveRecord::Migration[8.1]
  TABLES = {
    finding_responses: [ "finding_responses_stance", "stance IN ('item_right','fixed')", "stance IN ('item_right','fixed','noted')" ],
    lesson_finding_responses: [ "lesson_finding_responses_stance", "stance IN ('lesson_right','fixed')", "stance IN ('lesson_right','fixed','noted')" ]
  }.freeze

  def up
    TABLES.each { |table, (name, old, new)| swap(table, name, old, new) }
  end

  def down
    TABLES.each_key do |table|
      raise ActiveRecord::IrreversibleMigration, "noted answers may exist and the ledger is append-only" if select_value("SELECT 1 FROM #{table} WHERE stance = 'noted'")
    end
    TABLES.each { |table, (name, old, new)| swap(table, name, new, old) }
  end

  private

  def swap(table, name, from, to)
    remove_check_constraint table, from, name: name
    add_check_constraint table, to, name: name
    Banco::AppendOnly.install(connection, table)
    broken = select_rows("PRAGMA foreign_key_check")
    raise "foreign keys broken after the rebuild: #{broken.first(3).inspect}" if broken.any?
  end
end
