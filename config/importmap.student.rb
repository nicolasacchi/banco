# The importmap of the student's pages (X-02): Stimulus, our controllers and item
# templates, and the two libraries that the app serves itself from public/vendor at
# pinned versions (each directory has a SHA256SUMS that CI checks). No Turbo, no
# application.js, nothing from a CDN.
pin "diagnosis"
pin "@hotwired/stimulus", to: "stimulus.min.js"
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
pin_all_from "app/javascript/student_controllers", under: "student_controllers"
pin_all_from "app/javascript/items", under: "items"
# The render host of the item shots (D-336) is loaded by the harness page only: no student or teacher page preloads it.
pin "items/render_host", preload: false
pin "mathlive", to: "/vendor/mathlive@0.111.0/mathlive.min.mjs", preload: false
pin "katex", to: "/vendor/katex@0.19.0/katex.mjs", preload: false
# \ce{} and \pu{} (D-282): KaTeX's own contrib/mhchem, a macro package that imports ../katex.mjs (the same module as "katex"). Chemistry and biology lessons only.
pin "katex/mhchem", to: "/vendor/katex@0.19.0/contrib/mhchem.mjs", preload: false
# Lessons of version 2 (R2): the renderer, its blocks and diagrams. Loaded by lesson2_controller.js on demand
# (a dynamic import), so no other page of the student pays for them.
pin_all_from "app/javascript/lesson", under: "lesson", preload: false
# The one module of the lessons that every exercise needs, for its tables (items/table_fit.js): it imports nothing.
pin "lesson/formula_fit"
# The sheet of an exam paper (D-436): drawing, voice, one question at a time. Loaded by exam_sheet_controller.js and by the render host of a paper.
pin_all_from "app/javascript/exam", under: "exam", preload: false
