# The harness listener (port 3200, internal): the page and the files Chrome loads to
# run an agent's generator or verify (A-02). It is a plain ActionController::API:
# no session, no cookie, no CSRF token, nothing of the app's own is reachable from
# the page. The run token in the address is the only capability.
class HarnessController < ActionController::API
  before_action :harden_headers

  # GET /h/:token/:file
  def show
    payload = Validation::Harness.verify(params[:token])
    return head :not_found unless payload

    name = params[:file]
    text =
      if Validation::Harness::PAGES.include?(name) then Validation::Harness.file(name)
      elsif Validation::Harness::MODULES.include?(name) then Validation::Harness.source(payload, name)
      end
    return head :not_found unless text

    response.set_header("Content-Security-Policy", Validation::Harness::CSP) if name == "harness.html"
    send_data text, type: Validation::Harness.content_type(name), disposition: "inline"
  end

  # GET /h/:token/lesson-render.html: the render host of a lesson/2 revision (token kind lrev). Our template and our
  # scripts only; the body is the student's projection of the stored one, drawn by the same modules and CSS.
  def lesson
    kind, id = Validation::Harness.verify(params[:token])
    return head :not_found unless kind == "lrev"

    revision = LessonRevision.find_by(id: id)
    return head :not_found unless revision&.lesson2?

    texts = Object.new.extend(LessonPagesHelper)
    html = ApplicationController.render(template: "harness/lesson_render", layout: false,
                                        assigns: { body: Lessons::StudentBody.for(revision, seed: "preview"), theme: params[:theme].to_s == "dark" ? "dark" : "cream",
                                                   config: { labels: texts.lesson2_texts, items: texts.lesson2_item_texts, minPx: Validation::Rules.get(:lesson2, :render, :min_text_px) } })
    send_host html, Validation::Harness::LESSON_CSP
  end

  # GET /h/:token/item-render.html?n=N&theme=cream|dark: the render host of one instance of an item revision (token kind irev, D-336). The page is
  # the student's own (the same CSS, importmap and templates) with the practice or sitting frame around the item, unanswered; the item is what
  # Diagnosis::ItemPresenter tells the browser (Items::ShotPresentation), shuffled with a fixed seed: no key, no hint, no solution.
  def item
    kind, id = Validation::Harness.verify(params[:token])
    return head :not_found unless kind == "irev"

    revision = ItemRevision.find_by(id: id)
    number = Integer(params[:n].to_s, 10, exception: false)
    instance = revision && Items::ShotPresentation.instance(revision, number)
    return head :not_found unless instance

    shown = Items::ShotPresentation.call(revision, instance, number)
    html = ApplicationController.render(template: "harness/item_render", layout: false,
                                        assigns: { theme: params[:theme].to_s == "dark" ? "dark" : "cream", frame: shown[:frame], hints: shown[:hints], prompt: shown[:prompt],
                                                   item: shown[:item], config: item_config(instance, number) })
    send_host html, Validation::Harness::ITEM_CSP
  end

  # GET /h/:token/exam-render.html?solved=1: the render host of an exam revision (token kind erev, D-437): the student's sheet, without its solutions or with them.
  def exam
    kind, id = Validation::Harness.verify(params[:token])
    revision = ExamRevision.find_by(id: id) if kind == "erev"
    return head :not_found unless revision

    topics = (Course::State.latest(revision.exam.subject)&.body || { "topics" => [] })["topics"].to_h { |topic| [ topic["key"], topic["title_it"] ] }
    html = ApplicationController.render(template: "harness/exam_render", layout: false,
                                        assigns: { theme: params[:theme].to_s == "dark" ? "dark" : "cream", topics: topics, paper: Exams::StudentBody.paper(revision),
                                                   solutions: (Exams::StudentBody.solutions(revision) if params[:solved].to_s == "1") })
    send_host html, Validation::Harness::EXAM_CSP
  end

  # What the item host is told besides the item: the number and the texts; with `?answered=1` also the Italian of the passage, which the student reads only
  # after the answer (the shot of the answered state, D-408).
  def item_config(instance, number)
    config = { number: number, texts: Object.new.extend(ApplicationHelper).student_texts }
    config[:passage_it] = Practice::Payload.passage(instance)[:passage_it] if params[:answered].to_s == "1"
    config
  end

  # GET /assets/items/:sha256.svg: an item's figure, as the student's <img> asks for it (Items::Figures, D-321). Content-addressed and the same bytes
  # and headers as the web listener's (ItemAssetsController), on the internal listener and without a token: the render host's <img src> cannot carry one.
  def item_asset
    sha = params[:sha256].to_s
    return head(:not_found) unless ItemAssetsController::SHA256.match?(sha)

    path = ItemAssetsController.directory.glob("*.svg").find { |file| file.basename.to_s == "#{sha}.svg" } # the request's text never builds a path
    return head(:not_found) unless path&.file?

    response.set_header("Content-Security-Policy", ItemAssetsController::HEADERS_CSP)
    send_file path, type: "image/svg+xml", disposition: "inline"
  end

  # GET /page-posters/:sha: the poster of a free page, as the student's <img> asks for it (PagePostersController, D-435): the same stored bytes under the
  # same rule, on the internal listener and without a token, like an item's figure: the render host's <img src> cannot carry one.
  def page_poster
    bytes = PageShots.served(params[:sha])
    return head(:not_found) unless bytes.is_a?(String)

    send_data bytes, type: "image/webp", disposition: "inline"
  end

  # GET /h/:token/page-host.html, page-host.mjs and free-page.mjs: the host page of a free page validation (token kind prev). Our page, our script and the app's own guard;
  # the frame source is fixed here from the stored revision (the validation mount of the pages app, with the kit asked for).
  def page_host
    kind, id = Validation::Harness.verify(params[:token])
    return head :not_found unless kind == "prev"

    revision = PageRevision.find_by(id: id)
    return head :not_found unless revision

    if (script = Validation::Harness.page_script(params[:file]))
      return send_data script, type: "text/javascript; charset=utf-8", disposition: "inline"
    end

    kit = params[:kit].to_s
    return head :not_found unless Pages::Kit.released?(kit)

    src = Pages.shell_url(revision.bundle_sha256, kit, base: Pages.validation_origin)
    src += "?nowebgl=1" if params[:nowebgl].to_s == "1"
    h = ERB::Util.method(:html_escape)
    html = %(<!doctype html><html lang="it"><head><meta charset="utf-8"><title>page host</title><style>html,body{margin:0;background:#fff}</style></head>) +
           %(<body><div id="stage" data-src="#{h.call(src)}" data-min-height="#{revision.manifest['min_height'].to_i}"></div><script type="module" src="page-host.mjs"></script></body></html>)
    response.set_header("Content-Security-Policy", format(Validation::Harness::PAGE_HOST_CSP, origin: Pages.validation_origin))
    send_data html, type: "text/html; charset=utf-8", disposition: "inline"
  end

  # GET /lib/:file: the two libraries a generator may import.
  def lib
    name = params[:file]
    return head :not_found unless Validation::Harness::LIBS.include?(name)

    send_data Validation::Harness.file(name), type: Validation::Harness.content_type(name), disposition: "inline"
  end

  private

  # A page of our own with its inline scripts allowed by hash.
  def send_host(html, policy)
    hashes = html.scan(%r{<script(?![^>]*\bsrc=)(?![^>]*application/json)[^>]*>(.*?)</script>}m).map { |(code)| "'sha256-#{Base64.strict_encode64(Digest::SHA256.digest(code))}'" }
    response.set_header("Content-Security-Policy", format(policy, hashes: hashes.join(" ")))
    send_data html, type: "text/html; charset=utf-8", disposition: "inline"
  end

  def harden_headers
    response.set_header("Cache-Control", "no-store")
    response.set_header("X-Content-Type-Options", "nosniff")
    response.set_header("Referrer-Policy", "no-referrer")
  end
end
