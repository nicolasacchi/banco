# What one request (or job, or test) has already read from the ledger, so that a page asking the same question many times
# reads once. A subclass names the tables its readers depend on:
#
#   class Course::Reads < LedgerReads
#     self.watermarks = %w[decisions topic_revisions]
#   end
#   Course::Reads.fetch(:lessons, subject.id) { ... }   # the block runs once while the ledger stands still
#
# The memo is thrown away the moment a row the readers depend on is added (the ledger is append-only, so the largest id of
# each table says whether anything new is there: SQLite keeps it in one page, sqlite_sequence, for every table), and when the transaction it was read in is rolled back (a dry run): SQLite
# gives the ids of the rows that went away to the next ones, so the largest id alone would not tell the two apart. One query
# reads the largest ids; inside a request the query cache answers it until a write. `CurrentAttributes` empties the memo at the
# end of every request, job and test. What it holds is shared by every caller: nobody changes it.
class LedgerReads < ActiveSupport::CurrentAttributes
  attribute :store

  # The tables (or `[table, condition]`) whose new rows drop the memo.
  class_attribute :watermarks, instance_accessor: false, default: []

  class << self
    def fetch(*key)
      version = ApplicationRecord.connection.select_rows(version_sql).first
      current = store
      current = start(version) unless current && current[:version] == version
      current[:values].fetch(key) { current[:values][key] = yield }
    end

    private

    # Rails hands the callback of a savepoint to the transaction around it when the savepoint is kept; with no transaction open
    # there is nothing to roll back and nothing is registered.
    def start(version)
      ApplicationRecord.current_transaction.after_rollback { self.store = nil }
      self.store = { version: version, values: {} }
    end

    def version_sql
      @version_sql ||= "SELECT #{watermarks.map { |table, condition| condition ? "(SELECT MAX(id) FROM #{table} WHERE #{condition})" : "(SELECT seq FROM main.sqlite_sequence WHERE name = '#{table}')" }.join(', ')}".freeze
    end
  end
end
