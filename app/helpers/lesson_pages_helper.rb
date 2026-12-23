# The page of a lesson/2 (R2): the texts, the addresses and the switches that lesson2_controller.js needs.
module LessonPagesHelper
  def lesson2?(body) = body.is_a?(Hash) && body["schema"] == "banco.lesson/2"

  # The families of wave 2 each have their texts in config/locales/lesson_FAMILY.it.yml; the page gets them as t.FAMILY (t.docs, t.words...).
  LESSON_FAMILIES = %w[graph time maps chart science computing words docs pages math].freeze

  # The texts of the page, one nested object (config/locales/lesson.it.yml, then lesson_FAMILY.it.yml under the family's name).
  def lesson2_texts
    nested = LESSON_FAMILIES.to_h { |family| [ family, I18n.t("lesson_#{family}", default: {}).deep_stringify_keys ] }
    # the chart family (T6) reads its texts flat, by their chart_* names (t.chart_less); the others by their family (t.docs.x)
    # `translation` (toggle, unit) is the button text of a bilingual lesson's «Traduzione» (D-402); items/translation.js reads the same keys
    nested.merge(nested.fetch("chart")).merge(I18n.t("lesson2").deep_stringify_keys).merge("translation" => I18n.t("translation").deep_stringify_keys)
  end

  # The stylesheet of each wave 2 family whose blocks or figures a lesson uses (app/assets/stylesheets/lesson/FAMILY.css), found in the body: the
  # page head reads the body, so a lesson of release 1 loads none of them. The switches of `input: bits` need the computing family.
  def lesson_family_stylesheets(body)
    families = Set.new
    walk = lambda do |node|
      case node
      when Hash
        if (type = node["type"]).is_a?(String)
          [ :block, :diagram ].each { |kind| (f = Lessons::Types.entry(kind, type)&.fetch("family", nil)) && f != "core" && families << f }
        end
        families << "computing" if node["component"] == "normalized_text" && node["input"] == "bits"
        node.each_value(&walk)
      when Array then node.each(&walk)
      end
    end
    walk.call(body)
    safe_join(families.sort.map { |f| stylesheet_link_tag("lesson/#{f}") }, "\n")
  end

  # The item templates' texts that the checks reuse (number, fraction, choice, text), and the accents label.
  def lesson2_item_texts = I18n.t("items").merge(accents_label: I18n.t("accents.label")).deep_stringify_keys

  # The addresses of the student's page: the check endpoint, the events batch, the solutions, the questions, the contest of a check, the topic pages
  # that a lesson link opens, the preferences and the settings. All from spath, so the preview keeps to /teacher/preview.
  def lesson2_urls(topic_key)
    urls = { check: spath("/topics/#{topic_key}/lesson/checks"), events: spath("/topics/#{topic_key}/lesson/events"),
             solution: spath("/topics/#{topic_key}/lesson/exercises"), questions: "/questions", practice: spath("/topics/#{topic_key}"),
             topics: spath("/topics"), preferences: "#{base_path}/preferences", settings: spath("/settings") }
    urls[:contest] = "/topics/#{topic_key}/lesson/contest"
    # where opening a translation is told to the teacher (D-402, TranslationsController): the student's page only, the preview writes nothing
    urls[:translations] = "/translations"
    # no "Non ho capito" and no «Per me va bene così» from the teacher's preview: the teacher reads those, never writes them (D-309, D-396)
    preview? ? urls.except(:questions, :contest, :translations) : urls
  end

  # The topics the lesson's links name that this student's course does not open (not approved, not released, not in the programme): their
  # links are drawn as «(non ancora disponibile)», not as an address that answers 404 (lesson/text.js, `unavailableTopics`).
  def lesson2_unavailable_topics(student_body)
    targets = student_body.to_json.scan(/\]\(argomento:([a-z0-9._-]+)\)/).flatten.uniq
    targets.reject { |key| course_view.find_topic(key) }
  end
end
