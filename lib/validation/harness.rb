# frozen_string_literal: true

require "base64"
require "digest"
require "openssl"

module Validation
  # The harness: what the harness listener (port 3200) serves to Chrome so that an
  # agent's generator.mjs and verify.mjs run only in the browser (firm rule 3).
  #
  #   /h/<run-token>/harness.html      the page (no cookie, no secret, CSP without connections)
  #   /h/<run-token>/runner.mjs        the runner
  #   /h/<run-token>/generator.mjs     the revision's files, by token
  #   /h/<run-token>/verify.mjs
  #   /lib/rng.mjs, /lib/fmt.mjs       the two libraries a generator may import
  #
  # The run token is an HMAC bound to what it serves (a stored revision, or a
  # dry-run's staged files) and to an expiry of 10 minutes. It is a capability in
  # the address of one run; it is never an API token and the page holds nothing else.
  module Harness
    DIR = File.expand_path("../harness", __dir__)
    PAGES = %w[harness.html runner.mjs].freeze
    MODULES = %w[generator.mjs verify.mjs].freeze
    LIBS = %w[rng.mjs fmt.mjs].freeze
    TTL = 600

    # The render host of a lesson/2 revision (D-249, R4): the student's CSS, the student importmap and the body, no
    # connection of any kind. Scripts: our own files (self) and the inline importmap and entry, by hash (set per page).
    LESSON_CSP = "default-src 'none'; script-src 'self' %<hashes>s; style-src 'self' 'unsafe-inline'; img-src 'self' data:; font-src 'self'; " \
                 "connect-src 'none'; frame-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'"
    LESSON_HOST = File.expand_path("../../app/views/harness/lesson_render.html.erb", __dir__)
    LESSON_SCRIPT = File.expand_path("../../app/javascript/lesson/render_host.js", __dir__)
    LESSON_RAW_MARKUP = File.expand_path("../../app/javascript/lesson/raw_markup.js", __dir__)

    # The render host of an item revision (D-336, token kind irev): the same CSP as the lesson's (the student's own CSS, importmap and templates,
    # no connection of any kind), the template and the script of its own.
    ITEM_CSP = LESSON_CSP
    ITEM_HOST = File.expand_path("../../app/views/harness/item_render.html.erb", __dir__)
    ITEM_SCRIPT = File.expand_path("../../app/javascript/items/render_host.js", __dir__)

    # The render host of an exam revision (D-437, token kind erev): the same policy, the student's own sheet.
    EXAM_CSP = LESSON_CSP
    EXAM_SOURCES = %w[app/views/harness/exam_render.html.erb app/views/exams/_*.erb app/helpers/exams_helper.rb app/javascript/exam/*.js app/javascript/items/host_checks.js
                      app/javascript/lesson/speech.js app/javascript/lesson/speech_math.js app/javascript/lesson/formula_fit.js app/assets/stylesheets/exams.css config/locales/exams_sheet.it.yml]
                   .map { |glob| File.expand_path("../../#{glob}", __dir__) }.freeze

    # No connection of any kind, no image, no frame, only the page's own scripts.
    CSP = "default-src 'none'; script-src 'self'; connect-src 'none'; img-src 'none'; base-uri 'none'; form-action 'none'"

    module_function

    def file(name) = File.read(File.join(DIR, name))

    # A script of the host page by the name in its address (a lookup in PAGE_SCRIPTS, never a path from the request), or nil.
    def page_script(name) = PAGE_SCRIPTS[name]&.then { |path| File.read(path) }

    # sha256 of the libraries and the runner: stored with every validation (A-07).
    def version
      @version ||= Digest::SHA256.hexdigest((LIBS + PAGES).sort.map { |n| "#{n}\n#{file(n)}" }.join("\n"))
    end

    def content_type(name) = name.end_with?(".html") ? "text/html; charset=utf-8" : "text/javascript; charset=utf-8"

    # Where Chrome reaches the harness listener: BANCO_HARNESS_URL when set; with a
    # sidecar Chrome (BANCO_CHROME_HOST) the internal alias banco-harness, because
    # 127.0.0.1 there is the Chrome container itself (D-153); the local port otherwise.
    def base_url
      port = Banco::Listeners.ports.fetch(:harness)
      ENV["BANCO_HARNESS_URL"].presence ||
        (ENV["BANCO_CHROME_HOST"].present? ? "http://banco-harness:#{port}" : "http://127.0.0.1:#{port}")
    end

    # sha256 of what makes a lesson render differ: the host template and script, and the numbers of the check (A-07).
    def lesson_version
      Digest::SHA256.hexdigest([ File.read(LESSON_HOST), File.read(LESSON_SCRIPT), File.read(LESSON_RAW_MARKUP), JSON.generate(Rules.get(:lesson2, :render)) ].join("\n"))
    end

    def lesson_page_url(token, theme: "cream")
      "#{base_url}/h/#{token}/lesson-render.html?theme=#{theme}"
    end

    # What the student's item page is made of besides the host: its templates (with what they take from the lessons), the task of a writing item and the stylesheets of the app.
    ITEM_SOURCES = [ File.expand_path("../../app/javascript/items/*.js", __dir__), File.expand_path("../../app/assets/stylesheets/*.css", __dir__),
                     File.expand_path("../../app/javascript/lesson/formula_fit.js", __dir__), File.expand_path("../../app/views/topics/_writing_prompt.html.erb", __dir__) ].freeze

    # sha256 of what makes an item render differ: the host template and script, the student's item templates and CSS, the markup finder the host shares with the
    # lesson's, and the numbers of the shots. A verdict made under another version needs a new render (Items::ShotRequest).
    def item_version
      sources = ITEM_SOURCES.flat_map { |glob| Dir[glob].sort }.map { |f| "#{File.basename(f)}\n#{File.read(f)}" }
      Digest::SHA256.hexdigest([ File.read(ITEM_HOST), File.read(ITEM_SCRIPT), File.read(LESSON_RAW_MARKUP), JSON.generate(Rules.get(:item_render)), *sources ].join("\n"))
    end

    # Instance n of the item revision behind the token, in the cream theme (the student's default) unless asked; `translation: true` draws it with the
    # Italian translation open (`?tr=1`, D-402: the host sets data-translation="on" on the item box); `answered: true` (`?answered=1`, D-408) adds the
    # passage's Italian as the page does after the answer.
    def item_page_url(token, number, theme: "cream", translation: false, answered: false)
      "#{base_url}/h/#{token}/item-render.html?n=#{Integer(number)}&theme=#{theme}#{'&tr=1' if translation}#{'&answered=1' if answered}"
    end

    # sha256 of what makes the drawing of a paper differ, first of all what it says aloud. A paper drawn under another version is drawn again when the
    # speech backfill meets it.
    def exam_version
      sources = EXAM_SOURCES.flat_map { |glob| Dir[glob].sort }.map { |f| "#{File.basename(f)}\n#{File.read(f)}" }
      Digest::SHA256.hexdigest([ JSON.generate(Rules.get(:exam, :render)), *sources ].join("\n"))
    end

    def exam_page_url(token, solved:, theme: "cream") = "#{base_url}/h/#{token}/exam-render.html?theme=#{theme}#{'&solved=1' if solved}"

    # The host page of a free page validation (D-290, SPEC B7): token kind prev (a page revision).
    PAGE_HOST_CSP = "default-src 'none'; script-src 'self'; style-src 'unsafe-inline'; frame-src %<origin>s; connect-src 'none'; img-src 'none'; base-uri 'none'; form-action 'none'"
    PAGE_SCRIPTS = { "page-host.mjs" => File.join(DIR, "page_host.mjs"), "free-page.mjs" => File.expand_path("../../app/javascript/lesson/free_page.js", __dir__) }.freeze
    PAGE_FILES = [ *PAGE_SCRIPTS.values, File.join(DIR, "page_audit.mjs") ].freeze

    # sha256 of what makes a page validation differ: the host with the guard, the audit and the numbers of the check (A-07).
    def page_version
      Digest::SHA256.hexdigest((PAGE_FILES.map { |path| File.read(path) } + [ JSON.generate(Rules.get(:page, :validate)) ]).join("\n"))
    end

    def page_host_url(token, seed:, kit:, reduced: false, theme: "cream", nowebgl: false, fill: false, width: nil)
      query = { seed: seed, kit: kit, reduced: reduced ? 1 : 0, theme: theme, nowebgl: nowebgl ? 1 : 0, fill: fill ? 1 : 0 }
      query[:width] = width if width
      "#{base_url}/h/#{token}/page-host.html?#{query.to_query}"
    end

    def page_url(token, generator: true, verify: false)
      query = []
      query << "generator=0" unless generator
      query << "verify=1" if verify
      "#{base_url}/h/#{token}/harness.html#{"?#{query.join('&')}" if query.any?}"
    end

    # ---- tokens ------------------------------------------------------------

    def key = Rails.application.key_generator.generate_key("banco/harness", 32)

    def issue(kind, id, ttl: TTL, now: Time.now.to_i)
      message = "#{kind}:#{id}:#{now + ttl}"
      "#{Base64.urlsafe_encode64(message, padding: false)}.#{sign(message)}"
    end

    # [kind, id] of a valid, unexpired token; nil otherwise.
    def verify(token, now: Time.now.to_i)
      encoded, signature = token.to_s.split(".", 2)
      return nil if encoded.blank? || signature.blank?

      message = Base64.urlsafe_decode64(encoded)
      return nil unless ActiveSupport::SecurityUtils.secure_compare(sign(message), signature)

      kind, id, expires = message.split(":", 3)
      return nil unless %w[rev stage lrev prev irev erev].include?(kind) && expires.to_i >= now

      [ kind, id ]
    rescue ArgumentError
      nil
    end

    def sign(message) = OpenSSL::HMAC.hexdigest("SHA256", key, message)[0, 32]

    # ---- sources -------------------------------------------------------------

    # The text of generator.mjs or verify.mjs behind a token, or nil.
    def source(payload, name)
      kind, id = payload
      return nil unless %w[rev stage].include?(kind) # a render token (lrev, irev) names a lesson or an item revision's pictures, not its files

      files = kind == "stage" ? Staging.fetch(id) : stored_files(id)
      files && files[name]
    end

    def stored_files(id)
      revision = ItemRevision.find_by(id: id)
      revision && JSON.parse(revision.files_json || "{}")
    end

    # The files of a dry run (nothing is written): in this process, for a few minutes.
    module Staging
      @items = Concurrent::Map.new

      class << self
        def put(files, ttl: TTL)
          sweep
          id = SecureRandom.hex(12)
          @items[id] = [ files.freeze, Time.now.to_i + ttl ]
          id
        end

        def fetch(id)
          files, expires = @items[id]
          files if files && expires >= Time.now.to_i
        end

        def drop(id) = @items.delete(id)

        private

        def sweep
          now = Time.now.to_i
          @items.each_pair { |id, (_, expires)| @items.delete(id) if expires < now }
        end
      end
    end
  end
end
