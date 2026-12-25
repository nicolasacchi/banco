# frozen_string_literal: true

require "base64"

module Validation
  # An exam paper in the server's Chrome (D-437), on the harness listener's render host (Harness.exam_page_url, token kind erev, exam/render_host.js), which draws
  # the student's own sheet with the student's own modules. Three loads: the sheet as he works on it and the sheet with its solutions, for the segments that
  # «Ascolta» can ask for in either (nil when one of the two states did not draw, so a paper is never half spoken); the solved sheet, every closed part opened, is pictured at each
  # viewport of exam.render, in pieces that end where a question or a box ends (a WebP file holds 16383 px, and a longer picture is no use to a reader).
  #
  # The caller holds the ChromeRunner session. Nothing here judges and nothing writes the database. A load that takes too long is a finding; a host that does not
  # answer is raised.
  class ExamRenderRunner
    Result = Struct.new(:errors, :shots, :segments, :elapsed, :chrome_version, keyword_init: true) do
      def passed? = errors.empty?
    end

    def initialize(session, token:, store: LessonShots, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
      @session = session
      @token = token
      @store = store
      @clock = clock
      @viewports = rule(:viewports)
    end

    def call
      started = @clock.call
      @errors = []
      @shots = []
      heard = Hash.new { |h, solved| h[solved] = [] }
      @session.context do |ctx|
        page = ctx.create_page
        begin
          loads = [ [ @viewports.first, false ], *@viewports.map { |viewport| [ viewport, true ] } ]
          loads.each do |viewport, solved|
            if @clock.call - started > rule(:budget_seconds)
              add("timeout: the drawing passed #{rule(:budget_seconds)} s before this one", name(viewport))
              break
            end
            answer = load(page, viewport, solved)
            heard[solved].concat(answer["segments"]) if answer
            picture(page, viewport, answer) if answer && solved
          end
        ensure
          (page.close rescue nil)
        end
      end
      segments = heard.values_at(false, true).flatten.uniq if heard.size == 2
      Result.new(errors: @errors, shots: @shots, segments: segments, elapsed: (@clock.call - started).round(1), chrome_version: @session.version)
    end

    private

    def rule(key) = Rules.get(:exam, :render, key)
    def name(viewport) = "#{viewport[0]}x#{viewport[1]}-#{viewport[2]}"

    # What the host answers of one load, or nil when it did not draw.
    def load(page, viewport, solved)
      width, height, theme = viewport
      where = "#{name(viewport)}#{' without solutions' unless solved}"
      page.command("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: 1, mobile: false)
      LessonRenderRunner::LOAD_ATTEMPTS.times do |attempt|
        page.go_to(Harness.exam_page_url(@token, solved: solved, theme: theme))
        break if ItemRenderRunner.wait_defined(page, LessonRenderRunner::DEFINED_WAIT, @clock, global: "bancoExamRender")

        raise ChromeRunner::Unavailable, "the exam render host did not define bancoExamRender: #{ItemRenderRunner.describe(page)}" if attempt == LessonRenderRunner::LOAD_ATTEMPTS - 1
      end
      answer = page.evaluate("await window.bancoExamRender.ready", timeout: rule(:load_seconds))
      add("the paper did not draw: #{answer['error']}", where) unless answer["ok"]
      Array(answer["findings"]).each { |f| add(f["message"], "#{where}: #{f['where']}", code: f["code"]) }
      answer if answer["ok"]
    rescue Ferrum::TimeoutError
      add("timeout: the paper took more than #{rule(:load_seconds)} s to draw", where)
      nil
    end

    def picture(page, viewport, answer)
      pieces = self.class.pieces(answer["height"].to_i, answer["cuts"].to_a, rule(:piece_height))
      add("the sheet is #{answer['height']} px tall: only the first #{rule(:max_pieces)} pieces are pictured", name(viewport)) if pieces.size > rule(:max_pieces)
      pieces.first(rule(:max_pieces)).each_with_index do |(top, height), i|
        clip = { x: 0, y: top, width: viewport[0], height: height, scale: 1 }
        bytes = Base64.decode64(page.command("Page.captureScreenshot", format: "webp", quality: 80, captureBeyondViewport: true, clip: clip)["data"])
        @shots << { "viewport" => name(viewport), "piece" => i + 1, "width" => viewport[0], "height" => height, "sha256" => @store.put(bytes), "bytes" => bytes.bytesize }
      end
    end

    # [[top, height]] of the pieces of a page +height+ px tall: each ends at the last cut (the top of a question or of a box) that fits in +max+, else at +max+; what is
    # left at the end, when it is less than a tenth of a piece, stays with the last one.
    def self.pieces(height, cuts, max)
      out = []
      top = 0
      while top < height
        rest = height - top
        bottom = rest <= max * 1.1 ? height : (cuts.map(&:to_i).select { |cut| cut > top && cut <= top + max }.max || top + max)
        out << [ top, bottom - top ]
        top = bottom
      end
      out
    end

    def add(message, where, code: "E-EXAM-RENDER")
      finding = { "code" => code, "message" => message.to_s.first(300), "where" => where }
      @errors << finding unless @errors.include?(finding)
    end
  end
end
