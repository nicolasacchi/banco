module Comments
  # Which student page a comment was written on, from its path alone (no query, no host): the kind of page and the
  # ids its address carries. Nothing else about a place is believed until Intake has checked it.
  module Pages
    TOPIC = /(?:ripasso|ponte|lezione|extra)\.[a-z_]+\.[a-z0-9]+(?:-[a-z0-9]+)*/
    SKILL = /[a-z_]+\.[a-z0-9]+(?:-[a-z0-9]+)*/
    PAGE = /[a-z_]+\.[a-z0-9]+(?:-[a-z0-9]+)*/
    Page = Data.define(:kind, :topic, :skill, :run_id, :subject_key, :page, :exam)

    PATTERNS = [
      [ %r{\A/today\z}, "today" ], [ %r{\A/subjects\z}, "subjects" ], [ %r{\A/settings\z}, "settings" ],
      [ %r{\A/search\z}, "search" ], [ %r{\A/privacy\z}, "privacy" ], [ %r{\A/account\z}, "account" ], [ %r{\A/comments(?:/[1-9]\d{0,17})?\z}, "comments" ], [ %r{\A/diagnosis\z}, "diagnosis" ],
      [ %r{\A/civics\z}, "civics" ],
      # «I miei schemi» (D-372): the list and the schema of a topic.
      [ %r{\A/schemas\z}, "schemas" ],
      # «Giochi» (D-429): the shelf and a game.
      [ %r{\A/games\z}, "games" ],
      [ %r{\A/games/(?<page>#{PAGE})\z}, "game" ],
      # «Prove d'esame» (D-436): a paper, and the list of them (D-440), which is the same kind with no paper.
      [ %r{\A/exams\z}, "exam" ],
      [ %r{\A/exams/(?<exam>#{Exam::SEGMENT})\z}, "exam" ],
      # «Novità» (D-375).
      [ %r{\A/novita\z}, "changelog" ],
      # The student's own 404 (D-361): the box on that page names the address it could not open after the prefix, so the teacher
      # reads what was asked for; the address is only ever shown as text.
      [ %r{\A/not-found(?:/\S{0,150})?\z}, "not_found" ],
      [ %r{\A/diagnosis/warmup\z}, "warmup" ],
      [ %r{\A/subjects/(?<subject_key>[a-z_]+)\z}, "subject" ],
      [ %r{\A/topics/(?<topic>#{TOPIC})\z}, "topic" ],
      [ %r{\A/topics/(?<topic>#{TOPIC})/lesson\z}, "lesson" ],
      [ %r{\A/topics/(?<topic>#{TOPIC})/schema\z}, "schema" ],
      [ %r{\A/topics/(?<topic>#{TOPIC})/practice/(?<skill>#{SKILL})\z}, "practice" ],
      [ %r{\A/diagnosis/runs/(?<run_id>[1-9]\d{0,17})\z}, "sitting" ],
      [ %r{\A/diagnosis/runs/(?<run_id>[1-9]\d{0,17})/results\z}, "results" ]
    ].freeze

    # nil when the path is no page of the student.
    def self.parse(path)
      path = path.to_s
      return nil if path.length > 200

      PATTERNS.each do |pattern, kind|
        m = pattern.match(path) or next
        names = m.names
        pick = ->(name) { names.include?(name) ? m[name] : nil }
        return Page.new(kind: kind, topic: pick.("topic"), skill: pick.("skill"), run_id: pick.("run_id")&.to_i, subject_key: pick.("subject_key"), page: pick.("page"), exam: pick.("exam"))
      end
      nil
    end
  end
end
