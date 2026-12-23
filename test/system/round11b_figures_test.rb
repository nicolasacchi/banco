require "application_system_test_case"
require_relative "../support/lesson2_page_world"
require_relative "../support/student_session"

# Round 11b (D-412), in Chrome at 390 px on the student's lesson page: short timeline periods, the 0 to 10 number line, a glossary term of three words, the italy
# map with its sides and cities, a cartesian plane with named axes, a titled callout and a \ce{} that ends in a subscript. No card makes the page wider than the window.
class Round11bFiguresSystemTest < ApplicationSystemTestCase
  include Lesson2PageWorld
  include StudentSession

  TRIAL_HEADERS = { "Remote-User" => "trial-x", "Remote-Groups" => "banco-student" }.freeze
  SHOT_DIR = ENV.fetch("BANCO_SHOT_DIR", File.join(Dir.tmpdir, "banco-shots"))

  LESSON = <<~MD.freeze
    ---
    schema: banco.lesson/2
    key: lezione.geography.round11b-fixture
    kind: lezione
    subject: geography
    title_it: "Figure del giro 11b"
    goals_it:
      - "**Vedere** le figure"
    skills: [geography.map-reading]
    refs:
      - {source: gallery-2026, line: 1, fragment: "carte", role: taught_in}
    scope: studied
    minutes: 30
    calculator: false
    book_it: "Cerca «carte» sul libro."
    why_it: "Le carte dicono dove sono le cose."
    glossary:
      - {term_it: "scuola secondaria obbligatoria", def_it: "La scuola che si frequenta dopo le medie, fino ai sedici anni."}
    ---

    ## Periodi {idea short="Periodi" icon=equal id=periods}

    ::: diagram timeline
    alt_it: "Una linea del tempo dal 1550 al 1900 con quattro periodi di governo, uno dopo l'altro, alcuni molto brevi."
    scale: years
    from: '1550'
    to: '1900'
    every: 50
    periods:
      - {from: '1559', to: '1706', label_it: "Dominio spagnolo", role: place}
      - {from: '1706', to: '1796', label_it: "Dominio austriaco", role: temperate}
      - {from: '1796', to: '1814', label_it: "Età napoleonica", role: place}
      - {from: '1814', to: '1859', label_it: "Restaurazione e Risorgimento", role: place}
    :::

    ## Retta {idea short="Retta" icon=equal id=line}

    ::: diagram number_line
    alt_it: "Una retta dei numeri da zero a dieci con il numero cinque segnato su di essa."
    min: '0'
    max: '10'
    step: '1'
    labels: all
    marks:
      - {at: '5', kind: dot, label_it: "metà"}
    :::

    La [[g:scuola secondaria obbligatoria]] dura molti anni e le [[g:scuola secondaria obbligatoria|scuole]] sono di tutti.

    ::: callout tip "Stanze: in cucina"
    Dillo con parole semplici.
    :::

    ## L'Italia {idea short="Italia" icon=map id=italy}

    ::: diagram map
    alt_it: "L'Italia divisa in due parti, il Nord e il Centro e il Sud, con le regioni colorate e alcune città segnate."
    base: italy
    highlight:
      - {id: piemonte, role: place}
      - {id: lombardia, role: place}
      - {id: veneto, role: place}
      - {id: toscana, role: place}
      - {id: lazio, role: temperate}
      - {id: campania, role: temperate}
      - {id: puglia, role: temperate}
      - {id: sicilia, role: temperate}
      - {id: sardegna, role: temperate}
    sides:
      - {role: place, label_it: "Nord"}
      - {role: temperate, label_it: "Centro e Sud"}
    places:
      - {id: milan, role: place}
      - {id: naples, role: temperate}
    :::

    ## Il piano {idea short="Piano" icon=equal id=plane}

    ::: diagram cartesian
    alt_it: "Un piano cartesiano della domanda e dell'offerta con due rette che si incontrano nel punto quattro sei."
    x: ['0', '10']
    y: ['0', '10']
    x_label_it: "Quantità"
    y_label_it: "Prezzo"
    lines:
      - {id: d, eq: "y = 10 - x", label_it: "Domanda"}
    states:
      - {op_it: "Prima la domanda."}
      - {op_it: "Poi l'offerta.", lines: [{id: d, eq: "y = 10 - x", label_it: "Domanda"}, {id: o, eq: "y = x + 2", label_it: "Offerta"}]}
    :::
  MD

  setup do
    @saved_users = ENV["BANCO_STUDENT_USERS"]
    ENV["BANCO_STUDENT_USERS"] = "trial-x=prova-1"
    FileUtils.mkdir_p(SHOT_DIR)
  end

  teardown do
    sign_out_env
    @saved_users ? ENV["BANCO_STUDENT_USERS"] = @saved_users : ENV.delete("BANCO_STUDENT_USERS")
  end

  def lesson_body
    findings = Validation::Findings.new
    body = Lessons::Parser2.call(LESSON, findings).body
    raise "fixture has findings: #{findings.errors.map(&:to_h)}" if findings.errors.any?

    body.merge("key" => TOPIC)
  end

  def open_lesson
    build_student_world(approve: false, release: false)
    sign_in_as :student
    page.driver.current_page.headers.set(TRIAL_HEADERS)
    page.current_window.resize_to(390, 844)
    visit "about:blank"
    visit "/topics/#{TOPIC}/lesson?n=#{SecureRandom.hex(3)}"
    wait_for_lesson_ready(wait: 20)
    assert_selector ".l2-cover, .l2-card", wait: 10
  end

  def go(n) = page.execute_script("window.lessonApi.goTo(#{n}, { focus: true })")
  def shot(name) = page.driver.save_screenshot(File.join(SHOT_DIR, "round11b-#{name}.png"), full: true)
  def js(code) = page.evaluate_script(code)

  def no_overflow!(where)
    over = js("document.documentElement.scrollWidth - document.documentElement.clientWidth")
    assert_operator over, :<=, 1, "#{where}: the page is #{over} px wider than the window"
  end

  def labels_inside!(selector)
    outside = js("[...document.querySelectorAll(#{selector.to_json})].filter((l) => { const r = l.getBoundingClientRect(); return r.width > 0 && (r.right > innerWidth + 1 || r.left < -1) }).map((l) => l.textContent)")
    assert_empty outside
  end

  test "390 px: four short periods keep their labels inside the figure" do
    open_lesson
    go(1)
    assert_selector "#scheda-1 .dg-label", minimum: 4
    labels_inside!("#scheda-1 .dg-label")
    no_overflow!("periods")
    shot("periods-390")
  end

  test "390 px: the 0 to 10 line writes every number, a three-word glossary term wraps, the callout title has its own line" do
    open_lesson
    go(2)
    assert_equal (0..10).map(&:to_s), js("[...document.querySelectorAll('#scheda-2 .dg-tick-label')].map((l) => l.textContent.trim())")
    assert_selector "#scheda-2 .gloss-wrap .gloss-tail .gloss-btn", count: 1
    assert_selector "#scheda-2 .gloss-btn", count: 2
    assert_equal [ "scuola secondaria obbligatoria", "scuole" ], js("[...document.querySelectorAll('#scheda-2 .gloss')].map((g) => [...g.querySelectorAll('.gloss-word')].map((w) => w.textContent).join('').trim())")
    assert_equal "Consiglio", find("#scheda-2 .callout-head").text
    assert_equal "Stanze: in cucina", find("#scheda-2 .callout-title").text
    no_overflow!("number line and glossary")
    all("#scheda-2 .gloss-btn", minimum: 1).first.click
    assert_selector "#scheda-2 .gloss-pop", visible: :visible
    no_overflow!("gloss bubble open")
    shot("number-line-gloss-390")
  end

  test "390 px: the italy map names its sides first in the legend and marks the cities in their role" do
    open_lesson
    go(3)
    assert_selector "#scheda-3 .dg-legend li", minimum: 3
    assert_equal [ "Nord", "Centro e Sud" ], js("[...document.querySelectorAll('#scheda-3 .dg-legend li')].slice(0, 2).map((l) => l.textContent.trim())")
    assert_selector "#scheda-3 .dg-roled", minimum: 2
    no_overflow!("italy map")
    shot("italy-390")
  end

  test "390 px: the cartesian plane draws the names of its axes, and a step says its op_it" do
    open_lesson
    go(4)
    assert_selector "#scheda-4 .dg-axis-name", count: 2
    assert_equal %w[Prezzo Quantità], js("[...document.querySelectorAll('#scheda-4 .dg-axis-name')].map((l) => l.textContent.trim()).sort()")
    labels_inside!("#scheda-4 .dg-label")
    assert_selector "#scheda-4 .dg-op", text: "Prima la domanda."
    no_overflow!("cartesian")
    shot("cartesian-390")
  end
end
