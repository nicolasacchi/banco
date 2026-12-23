module Course
  # Read-side facts about a subject's course map (A2.2, A4): its latest revision, whether a newer graph exists
  # than the one it was validated against (W-COURSE-GRAPH-STALE, computed at read time, never stored), and the
  # map the teacher released to the official student.
  module State
    module_function

    # The latest map of each subject is read once for all of them (Course::Reads); the same for the graphs.
    def latest(subject) = subject && Reads.fetch(:latest_courses) { CourseRevision.newest.includes(:skill_graph_revision).index_by(&:subject_id) }[subject.id]

    def latest_graph(subject) = subject && Reads.fetch(:latest_graphs) { SkillGraphRevision.newest.index_by(&:subject_id) }[subject.id]

    # The latest revision of the entry test of a subject, or nil.
    def latest_blueprint(subject) = Reads.fetch(:latest_blueprints) { BlueprintRevision.newest.includes(:skill_graph_revision).index_by(&:subject_id) }[subject.id]

    # The skills of the graph a course map was validated against, parsed once.
    def graph_skills(course)
      Reads.fetch(:graph_skills, course.skill_graph_revision_id) { JSON.parse(course.skill_graph_revision.body_json, freeze: true)["skills"] }
    end

    def graph_stale?(revision)
      newest = latest_graph(revision.subject)
      !newest.nil? && newest.seq > revision.skill_graph_revision.seq
    end

    # The stored warnings plus W-COURSE-GRAPH-STALE when it applies, as hashes.
    def warnings(revision)
      list = revision.warnings
      return list unless graph_stale?(revision)

      newest = latest_graph(revision.subject)
      list + [ Validation::Findings.new.add("W-COURSE-GRAPH-STALE", "/skill_graph_revision_id",
                                           "graph revision #{newest.id} is newer than #{revision.skill_graph_revision_id}, which this map was validated against: re-submit the map to validate it against revision #{newest.id}",
                                           rule: "stale").first.to_h.deep_stringify_keys ]
    end

    # The course revision the latest release_course decision of the subject opened, or nil when closed or never released.
    def released_revision_id(subject)
      payload = Reads.decisions("release_course").reverse_each.find { |d| d.subject_id == subject.id }&.payload or return nil
      payload["open"] ? payload["course_revision_id"] : nil
    end
  end
end
