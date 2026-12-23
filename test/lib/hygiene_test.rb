require "test_helper"
require "open3"
require "tmpdir"

# bin/hygiene guards a public repository, so the script must not itself carry
# the private terms it looks for, not even split into string fragments.
class HygieneTest < ActiveSupport::TestCase
  SCRIPT = Rails.root.join("bin/hygiene")
  HOOK = Rails.root.join(".githooks/pre-push")
  TERMS = { "HYGIENE_TERMS" => "zorblax\nother" }.freeze
  # Put together here, because the script reads this file too.
  ADDRESS = [ "ann", "mail.it" ].join("@").freeze
  HOME_PATH = File.join("/", "home", "ann", "notes").freeze
  PLACE = "e-mail address or home path"
  GIT = {
    "GIT_CONFIG_GLOBAL" => File::NULL, "GIT_CONFIG_SYSTEM" => File::NULL, "HYGIENE_TERMS" => nil,
    "GIT_AUTHOR_NAME" => "A", "GIT_AUTHOR_EMAIL" => "a@example.com", "GIT_COMMITTER_NAME" => "A", "GIT_COMMITTER_EMAIL" => "a@example.com"
  }.freeze

  setup do
    @tmp = Dir.mktmpdir
    @dir = File.join(@tmp, "repo")
    FileUtils.mkdir_p([ File.join(@dir, "bin"), File.join(@dir, ".githooks") ])
    FileUtils.cp(SCRIPT, File.join(@dir, "bin/hygiene"))
    FileUtils.cp(HOOK, File.join(@dir, ".githooks/pre-push"))
    git "init", "-q", "-b", "main"
    write ".gitignore", "/prep/\n"
    commit "First"
  end

  teardown { FileUtils.remove_entry(@tmp) }

  test "the script holds no term list built from joined string fragments" do
    refute_match(/"\w+""\w+"/, SCRIPT.read)
    refute_match(/'\w+''\w+'/, SCRIPT.read)
  end

  test "terms come from HYGIENE_TERMS and are found in tracked files, which are named without the text" do
    write "notes.txt", "one\na line about Zorblax here\n"
    git "add", "-A"
    assert_found(/notes\.txt:2/)
    assert_clean env: { "HYGIENE_TERMS" => "nothere" }
  end

  test "a term in the name of a tracked file is found" do
    write "zorblax.txt", "nothing\n"
    git "add", "-A"
    assert_found(/name of a tracked file/)
  end

  test "a term in a commit message is found" do
    write "a.txt", "a\n"
    commit "Notes on the Zorblax review"
    assert_found(/message of commit #{head}/)
    assert_found(/message of commit #{head}/, "--history")
  end

  test "a term that a later commit took out is still found in the commit that added it, and only there" do
    write "a.txt", "#{"filler line\n" * 20_000}zorblax\n#{"filler line\n" * 20_000}"
    commit "Add"
    added = head
    write "a.txt", "clean\n"
    commit "Reword"
    err = assert_found(/commit #{added}, a\.txt/, "--history")
    assert_equal 1, err.lines.size, err
  end

  test "the commit that takes a term out can be pushed" do
    write "a.txt", "zorblax\n"
    commit "Add"
    publish
    write "a.txt", "clean\n"
    commit "Reword"
    assert_clean
    assert_found(/a\.txt/, "--history")
  end

  test "a term added while a merge was resolved is found" do
    git "switch", "-q", "-c", "side"
    write "a.txt", "side\n"
    commit "Side"
    git "switch", "-q", "main"
    write "a.txt", "main\n"
    commit "Main"
    git "merge", "-q", "side", ok: false
    write "a.txt", "zorblax\n"
    commit "Merge side"
    merge = head
    write "a.txt", "clean\n"
    commit "Reword"
    assert_found(/commit #{merge}, a\.txt/, "--history")
  end

  test "in commits a term is a whole word, and the names of the authors are not looked at" do
    write "a.txt", "zorblaxian\n"
    commit "Merge pull request #1 from megazorblax/topic\n\nCo-authored-by: Zorblax <z@example.com>"
    write "a.txt", "clean\n"
    commit "Reword"
    assert_clean "--history"
  end

  test "a worktree reads the list of the main checkout" do
    write "prep/hygiene-terms", "zorblax" # no newline at the end
    worktree = File.join(@tmp, "worktree")
    git "worktree", "add", "-q", "-b", "topic", worktree
    File.write(File.join(worktree, "a.txt"), "zorblax\n")
    git "add", "-A", dir: worktree
    assert_found(/a\.txt:1/, env: {}, dir: worktree)
  end

  test "a shallow clone cannot pass for a checked history" do
    write "a.txt", "a\n"
    commit "Second"
    shallow = File.join(@tmp, "shallow")
    git "clone", "-q", "--depth", "1", "file://#{@dir}", shallow
    _o, err, st = run_in(shallow, "bin/hygiene", "--history", env: TERMS)
    refute st.success?
    assert_match(/shallow/, err)
  end

  test "an e-mail address and a home path are found without a term list, in files and in what a commit adds, and the text is not shown" do
    write "a.txt", "one\nwrite to #{ADDRESS}, please\n"
    write "b.txt", "cd #{HOME_PATH}\n"
    write "c.txt", "#{File.join("/", "Users", "ann")}\n"
    commit "Add"
    added = head
    err = assert_found(/in a\.txt:2$/, env: {}, what: PLACE)
    assert_match(/in b\.txt:1$/, err)
    assert_match(/in c\.txt:1$/, err)
    refute_match(/ann/, err)
    %w[a.txt b.txt c.txt].each { |name| write name, "clean\n" }
    commit "Reword"
    err = assert_found(/commit #{added}, a\.txt/, "--history", env: {}, what: PLACE)
    assert_equal 3, err.lines.grep(/#{PLACE}/).size, err
  end

  test "an e-mail address in a commit message is found, one in an author's trailer is not" do
    write "a.txt", "a\n"
    commit "Add\n\nCo-authored-by: Ann <#{ADDRESS}>"
    assert_clean
    write "a.txt", "b\n"
    commit "Asked by #{ADDRESS}"
    err = assert_found(/message of commit #{head}/, what: PLACE)
    assert_equal 1, err.lines.size, err
  end

  test "invented and no-reply addresses pass, a longer domain that starts like one does not" do
    write "a.txt", <<~TEXT
      a@example.com, b@mail.example.org. c@example.net c@x.test d@y.invalid; <e@z.example>
      1+ann@users.noreply.github.com and bot@noreply.example.dev
      a package@1.2.3/file.js, a range 1..@list.size, an @import.rule
      GET /users/ann, /teacher/home/ann, ~/notes, /home/<name>/
      @list.size at the start of a line
    TEXT
    commit "Examples"
    assert_clean
    write "a.txt", "a@example.com or #{[ "a", "example.com.mail.it" ].join("@")}\n"
    git "add", "-A"
    assert_found(/a\.txt:1$/, what: PLACE)
  end

  test "a vendored library may name its author, in the paths that are left out only" do
    write "public/vendor/compute-engine@1.0.0/x.js", "// #{ADDRESS}\n"
    commit "Vendor"
    assert_clean
    write "public/vendor/ours@1/x.js", "// #{ADDRESS}\n"
    git "add", "-A"
    assert_found(/ours@1/, what: PLACE)
  end

  test "the pre-push hook stops a push that would publish a term, in a commit or in the name of a branch" do
    publish
    git "config", "core.hooksPath", ".githooks"
    write "a.txt", "a\n"
    commit "Clean"
    git "push", "-q", "origin", "main", env: TERMS
    git "push", "-q", "origin", "main:fix-zorblax", env: TERMS, ok: false
    commit "About zorblax", "--allow-empty"
    git "push", "-q", "origin", "main", env: TERMS, ok: false
    git "push", "-q", "origin", "main~1:refs/heads/topic", env: TERMS
    git "push", "-q", "origin", ":topic", env: TERMS
    assert_equal %w[main], git("ls-remote", "--heads", "origin").lines.map { |l| l.split("refs/heads/").last.chomp }
  end

  private

  def run_in(dir, *cmd, env: {}) = Open3.capture3(GIT.merge(env), *cmd, chdir: dir)

  def git(*args, dir: @dir, env: {}, ok: true)
    out, err, st = run_in(dir, "git", *args, env: env)
    assert_equal ok, st.success?, "git #{args.join(" ")}: #{out}#{err}"
    out
  end

  def write(name, text)
    path = File.join(@dir, name)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, text)
  end

  def commit(message, *flags)
    git "add", "-A"
    git "commit", "-q", *flags, "-m", message
  end

  def head = git("rev-parse", "--short=12", "HEAD").chomp

  def publish
    git "init", "-q", "--bare", File.join(@tmp, "origin.git")
    git "remote", "add", "origin", File.join(@tmp, "origin.git")
    git "push", "-q", "origin", "main"
  end

  def assert_found(place, *args, env: TERMS, dir: @dir, what: "forbidden term")
    _o, err, st = run_in(dir, "bin/hygiene", *args, env: env)
    refute st.success?, err
    assert_match(/#{what} in/, err)
    assert_match(place, err)
    refute_match(/a line about/, err)
    err
  end

  def assert_clean(*args, env: TERMS)
    _o, err, st = run_in(@dir, "bin/hygiene", *args, env: env)
    assert st.success?, err
  end
end
