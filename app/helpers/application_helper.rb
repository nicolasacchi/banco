module ApplicationHelper
  # The importmap of the student's pages: no Turbo, no application.js (X-02).
  def student_importmap
    # config.x answers an empty options object for a name nobody set, so test the type.
    map = Rails.application.config.x.student_importmap
    return map if map.is_a?(Importmap::Map)

    Rails.application.config.x.student_importmap = Importmap::Map.new.draw(Rails.root.join("config/importmap.student.rb"))
  end

  # Theme and size for <html>: the student's own choice on the student's pages, the
  # defaults everywhere else (the teacher's pages and the preview).
  def ui_preferences
    student = respond_to?(:acting_student) ? acting_student : nil
    Diagnosis::Preferences.for(student)
  end

  # The Italian translation of the language courses for data-translation on <html> (D-402): the student's own choice, "ask" or "always";
  # "always" on the teacher's pages and in the preview, where the teacher reads Italian.
  def ui_translation
    return "always" if respond_to?(:preview?) && preview?

    student = respond_to?(:acting_student) ? acting_student : nil
    Diagnosis::Preferences.translation(student)
  end

  # The theme in force for data-theme: the choice, except for "auto" (the device's own), which the page's first script
  # settles from prefers-color-scheme (D-350); cream until then and wherever scripts do not run.
  def ui_theme(prefs) = prefs[:theme] == "auto" ? "cream" : prefs[:theme]

  # A student's page address, in the preview under /teacher/preview (D-309): spath("/topics/x") is "/topics/x" for S and
  # "/teacher/preview/topics/x" for the teacher walking the site. Only for the student's own pages; never an outside address.
  def spath(path) = "#{student_root}#{path}"

  # The texts that the student's JavaScript needs, one flat object (Italian texts
  # live in config/locales/it.yml, never in the scripts).
  def student_texts
    warmup = I18n.t("warmup")
    I18n.t("items").merge(I18n.t("sitting").except(:intro)).merge(
      offline: I18n.t("practice.blocked"), warmup_offline: warmup[:offline],
      accents_label: I18n.t("accents.label"),
      translation_toggle: I18n.t("translation.toggle"), translation_unit: I18n.t("translation.unit"),
      retry: warmup[:retry], warmup_step: warmup[:step], warmup_paused: warmup[:paused], warmup_right: warmup[:right],
      warmup_skip: warmup[:skip], warmup_fallback_note: warmup[:fallback_note]
    )
  end

  # The texts of the practice page's script (config/locales/course.it.yml), one flat object.
  def practice_labels
    t = I18n.t("practice")
    t.slice(:loading, :saving, :empty, :blocked, :error, :hint, :hint_n, :solution, :solution_title, :final, :skill_now, :try_this,
            :try_this_reason, :after_solution, :next, :back, :closed, :replaced, :not_counted, :reseen, :submit, :nearly, :earlier, :clean_of,
            :skip, :exercises, :exercises_count, :exercises_count_one, :exercises_topic_known, :exercises_topic_done, :status_optional, :exercise_n,
            :status_todo, :status_done, :status_finished,
            :status_finished_solution, :status_contested, :status_unfinished, :done_group, :status_opened, :now, :redo, :draft_restored, :contest_note, :contest_button, :reminder_label)
     .merge(signed_out: I18n.t("sitting.blocked"), sign_in_again: I18n.t("sitting.sign_in_again"))
  end

  # What a state tag means (D-348), said once per page and kind: the first tag of a page carries the line, the others do not. kind: "to_recover" or
  # "to_review" (Practice::Today.recover_kind); nil or a kind already said gives nil.
  def recover_note_once(kind)
    return nil unless %w[to_recover to_review].include?(kind)

    @recover_notes_said ||= Set.new
    tag.span(t("topic.recover_note.#{kind}"), class: "topic-why recover-note", data: { recover_note: kind }) if @recover_notes_said.add?(kind)
  end

  # The texts of the "Non ho capito" control's script.
  def question_labels = I18n.t("question").slice(:button, :label, :sent, :error, :send, :close)

  def lesson_labels = I18n.t("lesson").slice(:error, :loading_solution, :solution_title, :show_solution)

  # The student's menu (D-240). :sitting (one item) while a diagnosis sitting is on the page, :game (the way back to «Giochi» and the title,
  # D-429) while a game is, :full everywhere else. The preview of a sitting keeps its own buttons (the banner and "Chiudi l'anteprima"), so it has no bar.
  def student_menu_mode
    sitting = controller_name == "sittings" && action_name == "show"
    return :none if preview? && sitting
    return :game if controller_name == "games" && @game

    sitting ? :sitting : :full
  end

  # [[key, label, href], ...] of the full menu: Materie only when the course is visible to this student, Prove d'esame when he has one (D-440), Giochi when his lessons hold a game (D-429), Test
  # d'ingresso when the diagnosis is open (a trial student: always) or the warm-up still waits (then the item reads Riscaldamento), Esci when the
  # operator has set a logout address.
  def student_menu_items
    items = [ [ :today, t("student.menu.today"), spath("/today") ] ]
    items << [ :subjects, t("student.menu.subjects"), spath("/subjects") ] if student_course_visible?
    items << [ :exams, t("student.menu.exams"), spath("/exams") ] if course_exams.any?
    items << [ :schemas, t("student.menu.schemas"), spath("/schemas") ] if student_course_visible?
    items << [ :games, t("student.menu.games"), spath("/games") ] if course_games.any?
    items << [ :search, t("student.menu.search"), spath("/search") ] if student_course_visible?
    items << [ :diagnosis, t(diagnosis_open? ? "student.menu.diagnosis" : "student.menu.warmup"), preview? ? "#{student_root}/test" : "/diagnosis" ] if student_diagnosis_listed?
    items << [ :comments, t("student.menu.comments"), "/comments" ] unless preview?
    items << [ :changelog, t("student.menu.changelog"), spath("/novita") ] unless changelog_off?
    items << [ :settings, t("student.menu.settings"), spath("/settings") ]
    items << [ :account, t("student.menu.account"), "/account" ] unless preview?
    items << [ :privacy, t("student.menu.privacy"), "/privacy" ] unless preview?
    items << [ :logout, t("student.logout"), logout_url ] if logout_url && !preview?
    items
  end

  # The menu entry of the page being shown, to mark with aria-current.
  def student_menu_current
    path = request.path.delete_prefix(student_root)
    case path
    when "/today", "" then :today
    when %r{\A/schemas\z}, %r{\A/topics/[^/]+/schema\z} then :schemas
    when %r{\A/games(/|\z)} then :games
    when %r{\A/exams(/|\z)} then :exams
    when %r{\A/(subjects|topics|civics)(/|\z)} then :subjects
    when "/search" then :search
    when %r{\A/diagnosis(/|\z)}, %r{\A/(test|warmup|runs)(/|\z)} then :diagnosis
    when "/settings" then :settings
    when "/account" then :account
    when "/privacy" then :privacy
    when "/novita" then :changelog
    when %r{\A/comments(/\d+)?\z} then :comments
    end
  end

  def student_course_visible? = student_course.subjects.any?

  # The student's course as the menu asks about it: the page's own view, else one for the whole request.
  def student_course = respond_to?(:course_view) ? course_view : (@_student_course ||= Course::StudentView.new(acting_student))

  def student_diagnosis_listed? = diagnosis_open? || !Diagnosis::Warmup.complete?(acting_student)
end
