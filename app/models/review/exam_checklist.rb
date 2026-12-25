module Review
  # The nine points of the review of an exam paper (D-436); the numbers are the ids of banco.exam_review/1 and briefs/exam-review.md has the same list in
  # prose.
  module ExamChecklist
    POINTS = [
      "every answer, solution and model answer is right: your own answers, made before you saw them, agree",
      "every fact, date, name and number is right, checked against a source",
      "the sheet is enough by itself: each question has one reading and can be answered with what is on it",
      "a real commission could hand it out: length for the minutes, difficulty, topics of the programme",
      "the points are fair: the rubric rewards what the question asks, and a right method with a slip earns part of them",
      "the solution teaches: every step that matters with its reason, in short plain sentences; a model answer is at his level",
      "the language is right: Italian and its accents, the decimal comma, the target language and its translation",
      "nothing gives an answer away (a figure, a table, another question), nothing repeats another paper or an exercise of the lessons, no private name",
      "the explanation is right, agrees with the key, the solution and the model, has one idea a sentence and one action a step, and skips no passage"
    ].freeze

    module_function

    def all = POINTS.each_with_index.map { |text, i| { id: i + 1, text: text } }
  end
end
