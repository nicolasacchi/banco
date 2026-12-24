# D-429: which lesson revisions hold a `page` block, without opening their texts. The menu asks on every page of the student (Pages::Embeds), the bodies are
# large and spread over the whole file, and SQLite keeps Ruby's lock while it reads: after a restart the first page would hold up every other one.
# The condition is the text Pages::Embeds queries with (WITH_PAGES): a partial index is used only where the two are the same.
class IndexLessonRevisionsWithPages < ActiveRecord::Migration[8.1]
  def change
    add_index :lesson_revisions, :id, name: "index_lesson_revisions_with_pages", where: %q(instr(body_json, '"type":"page"') > 0)
  end
end
