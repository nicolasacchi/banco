# What one request (or job, or test) has already read from the ledger, so that a page asking the same question many times
# reads once. A subclass names the tables its readers depend on:
#
#   class Course::Reads < LedgerReads
#     self.watermarks = %w[decisions topic_revisions]
#   end
#   Course::Reads.fetch(:lessons, subject.id) { ... }   # the block runs once while the ledger stands still
#
# The memo is only ever right: it is thrown away the moment a row the readers depend on is added (the ledger is append-only,
# so the largest id of each table says whether anything new is there). One query reads the largest ids; inside a request the
# query cache answers it until a write. `CurrentAttributes` empties it at the end of every request, job and test. What it
# holds is shared by every caller: nobody changes it.
class LedgerReads < ActiveSupport::CurrentAttributes
  attribute :store

  # The tables (or `[table, condition]`) whose new rows drop the memo.
  class_attribute :watermarks, instance_accessor: false, default: []

  class << self
    def fetch(*key)
      version = ApplicationRecord.connection.select_rows(version_sql).first
      current = store
      current = self.store = { version: version, values: {} } unless current && current[:version] == version
      current[:values].fetch(key) { current[:values][key] = yield }
    end

    private

    def version_sql
      @version_sql ||= "SELECT #{watermarks.map { |table, condition| "(SELECT MAX(id) FROM #{table}#{" WHERE #{condition}" if condition})" }.join(', ')}".freeze
    end
  end
end
