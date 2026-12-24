module Comments
  # «Non ho capito» as a comment the teacher answers (D-433). The question row (student_questions) keeps where he pressed the button; the comment, reason
  # `not_understood`, is the conversation: it waits, is due, is answered and closed like any other, and the answer reaches him in «I miei commenti». Its
  # `client_comment_id` names the question, so there is one for each. Written with the question, in its transaction, by QuestionsController alone; the
  # questions of before got theirs from the migration AddCommentsOfQuestions, which says the same in SQL.
  module FromQuestion
    module_function

    def call(question)
      Comment.create!(client_comment_id: "question-#{question.id}", student: question.student, trial: question.student.trial?, reason: "not_understood",
                      text_it: question.text_it, subject: question.topic_revision.lesson.subject, topic_revision: question.topic_revision, created_at: question.created_at, **place(question))
    end

    # The exercise it was asked on (the practice page), the lesson and its card, else the topic.
    def place(question)
      topic = "/topics/#{question.topic_revision.lesson.key}"
      if (serve = question.practice_serve)
        { page_kind: "practice", page_path: "#{topic}/practice/#{serve.skill_key}", practice_serve: serve, item_instance: serve.item_instance, item_revision_id: serve.item_instance.item_revision_id }
      elsif question.lesson_revision && question.section && question.section != "practice"
        { page_kind: "lesson", page_path: "#{topic}/lesson", lesson_revision: question.lesson_revision, card: question.card, anchor: anchor(question) }
      else
        { page_kind: "topic", page_path: topic }
      end
    end

    # As the page numbers its parts (data-comment-anchor): the card, then the exercise of «Prova tu».
    def anchor(question)
      [ ("card:#{question.card}" if question.card), ("try_exercise:#{question.exercise}" if question.exercise) ].compact.join("/").presence
    end
  end
end
