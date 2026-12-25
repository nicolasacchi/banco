require "test_helper"
require "tmpdir"
require_relative "../support/comment_page_kinds"
require Rails.root.join("db/migrate/20261225150100_add_exam_comment_pages")

# D-436: `exam` is a page kind of a comment. The migration rebuilds comments, as AddGameCommentPages did (its test explains the scratch database): the
# rows, the ids, the child's foreign key and the append-only triggers survive.
class AddExamCommentPagesMigrationTest < ActiveSupport::TestCase
  include CommentPageKinds

  M = AddExamCommentPages

  setup do
    @verbose = ActiveRecord::Migration.verbose
    ActiveRecord::Migration.verbose = false
    @dir = Dir.mktmpdir("exam-comment-migration")
    @conn = ActiveRecord::ConnectionAdapters::SQLite3Adapter.new(adapter: "sqlite3", database: File.join(@dir, "scratch.sqlite3"))
    @conn.raw_connection.execute_batch(structure_before(M))
    @conn.execute("PRAGMA foreign_keys = ON")
    @conn.execute("INSERT INTO students (id, key, kind, created_at) VALUES (1, 'student', 'student', '2026-12-25')")
    @conn.execute("INSERT INTO comments (id, student_id, client_comment_id, reason, text_it, page_path, page_kind, created_at) VALUES " \
                  "(5, 1, 'c-00000005', 'error', 'Un errore', '/games', 'games', '2026-12-25'), (8, 1, 'c-00000008', 'like', NULL, '/today', 'today', '2026-12-25')")
    @conn.execute("INSERT INTO comment_events (id, comment_id, kind, origin, actor, text_it, created_at) VALUES (3, 5, 'reply', 'web', 'owner', 'Ecco.', '2026-12-25')")
  end

  teardown do
    ActiveRecord::Migration.verbose = @verbose
    @conn.disconnect!
    FileUtils.remove_entry(@dir)
  end

  def migrate(direction) = @conn.transaction { M.new.exec_migration(@conn, direction) }

  def insert_comment(kind)
    @conn.execute("INSERT INTO comments (student_id, client_comment_id, reason, text_it, page_path, page_kind, created_at) VALUES (1, 'c-#{SecureRandom.hex(6)}', 'other', 'ok', '/x', '#{kind}', '2026-12-25')")
  end

  test "the rebuild takes the kind, still refuses another, keeps rows, ids and the child, and stays append-only" do
    assert_raises(ActiveRecord::StatementInvalid) { insert_comment("exam") }
    migrate(:up)
    assert_equal [ [ 5, "games" ], [ 8, "today" ] ], @conn.select_rows("SELECT id, page_kind FROM comments ORDER BY id")
    assert_equal [ [ 3, 5, "Ecco." ] ], @conn.select_rows("SELECT id, comment_id, text_it FROM comment_events")
    assert_empty @conn.select_rows("PRAGMA foreign_key_check")
    insert_comment("exam")
    assert_equal 9, @conn.select_value("SELECT max(id) FROM comments"), "ids continue after the highest"
    assert_raises(ActiveRecord::StatementInvalid) { insert_comment("elsewhere") }
    assert_raises(ActiveRecord::StatementInvalid) { @conn.execute("UPDATE comments SET reason = 'like' WHERE id = 5") }
    assert_raises(ActiveRecord::StatementInvalid) { @conn.execute("DELETE FROM comments WHERE id = 8") }
  end

  test "down restores the old CHECK, and is refused once a comment is on a paper" do
    migrate(:up)
    migrate(:down)
    assert_raises(ActiveRecord::StatementInvalid) { insert_comment("exam") }
    insert_comment("game")
    migrate(:up)
    insert_comment("exam")
    assert_raises(ActiveRecord::IrreversibleMigration) { migrate(:down) }
  end
end
