# The tests of the migrations that add a page kind of a comment (D-361, D-372, D-375, D-429, D-436) start from db/structure.sql as it was before their own
# migration. The later ones widened the same CHECK, so the CHECK is replaced as it stands today, whatever it holds: a new migration changes no older test.
module CommentPageKinds
  CHECK = /(?<=comments_page_kind CHECK \()page_kind IN \([^)]*\)/

  # db/structure.sql with the CHECK that +migration+ found (KIND_OLD); the kinds it added are still in today's.
  def structure_before(migration)
    structure = File.read(Rails.root.join("db/structure.sql"))
    kinds = ->(check) { check.scan(/'([a-z_]+)'/).flatten }
    assert_empty kinds.(migration::KIND_NEW) - kinds.(structure[CHECK]), "db/structure.sql has the kinds of #{migration}"
    structure.sub(CHECK, migration::KIND_OLD)
  end
end
