module Teacher
  # A picture of the solved sheet of an exam revision, by content address (D-437): for the teacher, the guest and a view link, as the lesson shots.
  class ExamShotsController < Teacher::BaseController
    def show
      return head(:not_found) unless ExamRender.where(exam_revision_id: params[:exam_revision_id]).any? { |r| r.shots.any? { |s| s["sha256"] == params[:sha256] } }

      bytes = LessonShots.read(params[:sha256]) or return head(:gone)
      response.headers["Cache-Control"] = "private, max-age=31536000, immutable"
      send_data bytes, type: "image/webp", disposition: "inline"
    end
  end
end
