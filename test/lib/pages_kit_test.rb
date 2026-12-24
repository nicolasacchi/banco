require "test_helper"

# The kit (D-290, SPEC B6): released directories never change, the lock says so, the generator is the harness's.
class PagesKitTest < ActiveSupport::TestCase
  test "the lock lists every file of every released kit directory and nothing changed" do
    assert_empty Pages::Kit.lock_problems
  end

  test "the seeded generator of the kit is the one of the item generators, byte for byte" do
    Pages::Kit.versions.each { |v| assert_equal File.binread(Rails.root.join("lib/harness/rng.mjs")), Pages::Kit.read(v, "rng.mjs"), v }
  end

  test "a version has the modules whose file it holds, the stage only for a page with three" do
    assert_equal %w[banco], Pages::Kit.module_names("1.0", [ "three@0.186.1" ])
    assert_equal %w[banco banco/game], Pages::Kit.module_names("1.1", [])
    assert_equal %w[banco banco/game banco/stage], Pages::Kit.module_names("1.1", [ "three@0.186.1" ])
    assert_equal({ "banco" => "/kit/banco-page@1.0/bridge.mjs" }, Pages::Kit.importmap("1.0", [ "three@0.186.1" ]))
  end

  test "everything the kit's modules import is in the import map of a page with the stage, and is served" do
    map = Pages::Kit.importmap(Pages::Kit::DEFAULT, [ "three@0.186.1" ]).merge(Pages::Libs.importmap([ "three@0.186.1" ]))
    Pages::Kit.files(Pages::Kit::DEFAULT).grep(/\.mjs\z/).each do |file|
      Pages::Kit.read(Pages::Kit::DEFAULT, file).force_encoding("UTF-8").scan(/^(?:import|export)\b[^"]*?from "([^"]+)"/).flatten.each do |spec|
        if spec.start_with?("./") then assert Pages::Kit.read(Pages::Kit::DEFAULT, spec.delete_prefix("./")), "#{file}: #{spec}"
        else assert map.key?(spec), "#{file}: #{spec}"
        end
      end
    end
    map.each_value do |url|
      kit = url.match(%r{\A/kit/banco-page@([\d.]+)/(.+)\z})
      lib = url.match(%r{\A/vendor/(\w+)@([\d.]+)/(.+)\z})
      assert kit ? Pages::Kit.read(kit[1], kit[2]) : Pages::Libs.read(lib[1], lib[2], lib[3]), url
    end
  end

  test "the small complete game of the brief is the one the runner validates" do
    brief = File.read(Rails.root.join("briefs/page.md")).split("### A small complete game", 2).last
    assert_equal File.read(Rails.root.join("test/fixtures/pages/math.pages-game/main.mjs")), brief[/```js\n(.*?)```/m, 1]
  end

  test "a kit file is found by lookup in the listing, never by joining a path" do
    assert Pages::Kit.read("1.0", "bridge.mjs")
    assert_nil Pages::Kit.read("1.0", "../1.0/bridge.mjs")
    assert_nil Pages::Kit.read("1.0", "fonts/../bridge.mjs")
    assert_nil Pages::Kit.read("9.9", "bridge.mjs")
    assert_nil Pages::Kit.read("1.0", "nope.mjs")
    assert_includes Pages::Kit.files("1.0"), "fonts/atkinson-hyperlegible-latin-400-normal.woff2"
  end

  test "the vendored libraries match their sums and the pages libs file" do
    out = `bin/vendor-pages --check 2>&1`
    assert $?.success?, out
  end

  test "a library is parsed only when the server vendors it" do
    assert_equal({ name: "three", version: "0.186.1", addon: nil }, Pages::Libs.parse("three@0.186.1"))
    assert_equal({ name: "three", version: "0.186.1", addon: "controls/OrbitControls.js" }, Pages::Libs.parse("three-addons@0.186.1:controls/OrbitControls.js"))
    assert_nil Pages::Libs.parse("three@0.1.0")
    assert_nil Pages::Libs.parse("axe-core@4.14.0") # a harness library, never a page's
    assert_nil Pages::Libs.parse("three-addons@0.186.1:loaders/GLTFLoader.js")
    assert_equal "/vendor/three@0.186.1/three.module.js", Pages::Libs.importmap([ "three@0.186.1" ])["three"]
    assert_equal "/vendor/three@0.186.1/addons/controls/OrbitControls.js", Pages::Libs.importmap([ "three-addons@0.186.1:controls/OrbitControls.js" ])["three/addons/controls/OrbitControls.js"]
  end

  test "the size of a library is compressed once in the process" do
    first = Pages::Libs.transfer_bytes([ "three@0.186.1" ])
    Zlib.stub(:gzip, ->(*) { flunk "compressed again" }) { assert_equal first, Pages::Libs.transfer_bytes([ "three@0.186.1" ]) }
  end

  test "the transfer size counts the module and its core, gzipped" do
    kb = Pages::Libs.transfer_bytes([ "three@0.186.1" ]) / 1024
    assert_operator kb, :>, 100
    assert_operator kb, :<, 600
    assert_equal 0, Pages::Libs.transfer_bytes([])
  end
end
