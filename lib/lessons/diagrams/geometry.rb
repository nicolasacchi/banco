# frozen_string_literal: true

module Lessons
  module Diagrams
    # geometry (D-414; round 12b): plane geometry in a local frame. Points are named (`points: [[A, 0, 0], ...]`, and `polar` for a point at a distance
    # and an angle from another one); shapes refer to the points (`polygon: ABC`, `segment: AB`, `line: AB`, `circle: O` with `through: A` or `radius`,
    # `arc: AB` and `sector: AB` with `centre: O`, `chord: AB`, `height: CH` with `base: AB`); marks refer to sides and angles (`side: AB` with a label and
    # ticks, `angle: ABC` with a label, arcs or `right: true`, `parallel: [AB, CD]`). The drawing cannot lie: sides with the same ticks are equal, a right
    # angle measures 90 degrees, parallels are parallel, a height stands on its base at a right angle, an arc has its two ends on the circle.
    # The checks here are the first findings the browser's lesson/diagrams/math/geometry.js gives, in the same order (both run
    # test/fixtures/diagrams/types/geometry.json). The strings a state prints (L4) are the labels and the names of the points it draws.
    module Geometry
      extend Contract

      NAME = /[A-Z](?:[0-9]|'{1,2})?/
      KINDS = %w[polygon segment line circle arc sector chord height].freeze
      MARK_KINDS = %w[side angle parallel].freeze
      # the fields each kind of shape or mark may carry besides its own key, `id` and `label_it` (a field that is not listed is a mistake of the author)
      SHAPE_FIELDS = {
        "polygon" => %w[fill dashed role], "segment" => %w[dashed role], "line" => %w[dashed role], "circle" => %w[through radius fill dashed role],
        "arc" => %w[centre major dashed role], "sector" => %w[centre major fill dashed role], "chord" => %w[dashed role], "height" => %w[base role]
      }.freeze
      MARK_FIELDS = { "side" => %w[ticks role], "angle" => %w[arcs right role], "parallel" => %w[arrows role] }.freeze
      TOL = 1e-6 # a length, relative to the figure

      class << self
        def caps = Validation::Rules.get(:lesson2, :types, :geometry)

        def names(text) = text.to_s.scan(NAME)

        # the point names a string spells, as written ("A'B'" is A' and B')
        def num(value) = Lessons::Num.parse(value.to_s)&.to_f

        # ---- the whole figure -----------------------------------------------------------------------------------------------------------------------

        def static(data, c)
          seen = {}
          emit = lambda do |path, message|
            next if seen[[ path, message ]]

            seen[[ path, message ]] = true
            c.diagram(path, message, rule: "geometry#{path}-#{message.hash}")
          end
          # a colour role must be one of the palette's: found first, in the order of the data, as the browser's run() does before its own checks
          roles = lambda do |node, path|
            case node
            when Hash then node.each { |k, v| k == "role" && v.is_a?(String) ? c.role("#{path}/#{k}", v) : roles.call(v, "#{path}/#{k}") }
            when Array then node.each_with_index { |v, i| roles.call(v, "#{path}/#{i}") }
            end
          end
          roles.call(data, "")
          states = Diagrams.effective_states(data)
          states = [ data ] if states.empty?
          states.each_index { |i| check_state(data, i, states[i], c, emit) }
        end

        # the path of a field of state i: a figure with states reports by its effective states, as cartesian does (a state without the key inherits it)
        def where(data, i, key) = Array(data["states"]).empty? ? "/#{key}" : "/states/#{i}/#{key}"

        def check_state(data, i, eff, c, emit)
          at = ->(key) { where(data, i, key) }
          # ---- points
          list = []
          problems = []
          pts = {}
          known = []
          eff["points"].each_with_index do |(name, x, y), k|
            if known.include?(name) then problems << [ "#{at.call('points')}/#{k}/0", "the point #{name} is named twice" ]
            else
              known << name
              pts[name] = [ num(x), num(y) ]
              list << [ name, "#{at.call('points')}/#{k}" ]
            end
          end
          Array(eff["polar"]).each_with_index do |(name, about, r, deg), k|
            base = "#{at.call('polar')}/#{k}"
            if known.include?(name) then problems << [ "#{base}/0", "the point #{name} is named twice" ]
            elsif !known.include?(about) then problems << [ "#{base}/1", "#{about} is not a point named before #{name}" ]
            elsif (num(r) || 0) <= 0 then problems << [ "#{base}/2", "the distance of #{name} from #{about} is more than 0" ]
            else
              known << name
              a = num(deg) * Math::PI / 180
              c0 = pts.fetch(about)
              pts[name] = [ c0[0] + num(r) * Math.cos(a), c0[1] + num(r) * Math.sin(a) ]
              list << [ name, base ]
            end
          end
          problems << [ at.call("points"), "a figure has at most #{caps['points']} points" ] if problems.empty? && list.size > caps["points"]
          ext = extent(pts.values)
          if problems.empty?
            list.each_with_index do |(b, _), k|
              list.first(k).each do |(a, _)|
                problems << [ list[k][1], "#{a} and #{b} are at the same place" ] if problems.empty? && dist(pts[a], pts[b]) <= TOL * ext
              end
            end
          end
          problems.each { |p, m| emit.call(p, m) }
          return unless problems.empty?

          Array(eff["silent"]).each_with_index { |name, k| problems << [ "#{at.call('silent')}/#{k}", "the point #{name} is not named in points" ] unless pts.key?(name) }
          problems.each { |p, m| emit.call(p, m) }
          return unless problems.empty?

          # ---- shapes
          shapes = Array(eff["shapes"])
          problems << [ at.call("shapes"), "a figure draws at least one shape" ] if shapes.empty?
          problems.each { |p, m| emit.call(p, m) }
          return unless problems.empty?

          good = []
          ids = []
          circles = []
          shapes.each_with_index do |s, k|
            base = "#{at.call('shapes')}/#{k}"
            before = problems.size
            check_shape(s, base, pts, ext, problems)
            ids_problem = nil
            if s["id"]
              ids_problem = [ "#{base}/id", "the id #{s['id']} is used twice" ] if ids.include?(s["id"])
              ids << s["id"]
            end
            problems << ids_problem if ids_problem && problems.size == before
            check_label(s, base, problems) if problems.size == before
            good << s if problems.size == before
            circles << circle_of(s, pts) if problems.size == before && %w[circle arc sector].include?(kind_of(s))
          end
          shapes.each_with_index do |s, k|
            next unless kind_of(s) == "chord"

            a, b = names(s["chord"])
            next unless pts.key?(a) && pts.key?(b) && a != b

            ok = circles.compact.any? { |(o, r)| (dist(o, pts[a]) - r).abs <= TOL * ext && (dist(o, pts[b]) - r).abs <= TOL * ext }
            problems << [ "#{at.call('shapes')}/#{k}/chord", "#{s['chord']} is not a chord of a circle in the figure" ] unless ok
          end
          problems.each { |p, m| emit.call(p, m) }
          return unless problems.empty?

          Array(eff["highlight"]).each_with_index { |id, k| problems << [ "#{at.call('highlight')}/#{k}", "no shape has the id #{id}" ] unless ids.include?(id) }
          problems.each { |p, m| emit.call(p, m) }
          return unless problems.empty?

          # ---- marks
          drawn = drawn_of(good, pts)
          marks = Array(eff["marks"])
          marks.each_with_index do |m, k|
            before = problems.size
            check_mark(m, "#{at.call('marks')}/#{k}", pts, ext, drawn, problems)
            check_label(m, "#{at.call('marks')}/#{k}", problems) if problems.size == before
          end
          if problems.empty?
            numbered = marks.each_with_index.map { |m, k| [ k, m ] }
            groups(numbered, "side", "ticks", at.call("marks"), problems) { |m| side_length(m["side"], pts) }
            groups(numbered.reject { |_, m| m["right"] }, "angle", "arcs", at.call("marks"), problems) { |m| angle_of(m["angle"], pts) }
          end
          problems.each { |p, m| emit.call(p, m) }
        end

        def kind_of(s) = KINDS.find { |k| s.key?(k) }

        # ---- one shape ------------------------------------------------------------------------------------------------------------------------------

        def check_shape(s, base, pts, ext, problems)
          own = KINDS.select { |k| s.key?(k) }
          return problems << [ base, "a shape is one thing: it has #{own.join(' and ')}" ] if own.size != 1

          kind = own.first
          stray = (s.keys - [ kind, "id", "label_it" ] - SHAPE_FIELDS.fetch(kind)).first
          return problems << [ "#{base}/#{stray}", "#{stray} does not belong to a #{kind}" ] if stray

          list = names(s[kind])
          missing = list.find { |n| !pts.key?(n) }
          return problems << [ "#{base}/#{kind}", "the point #{missing} is not named in points" ] if missing

          case kind
          when "polygon"
            again = list.find { |n| list.count(n) > 1 }
            return problems << [ "#{base}/polygon", "#{again} appears twice in #{s['polygon']}" ] if again

            ring = list.map { |n| pts[n] }
            return problems << [ "#{base}/polygon", "#{s['polygon']} is flat: its points are on one line" ] if area(ring).abs <= 1e-9 * ext * ext
            problems << [ "#{base}/polygon", "the sides of #{s['polygon']} cross each other" ] if crossing?(ring, ext)
          when "segment", "line", "chord"
            problems << [ "#{base}/#{kind}", "a #{kind} needs two different points" ] if list[0] == list[1]
          when "circle"
            return problems << [ base, "a circle has a through point or a radius, not both and not neither" ] if s.key?("through") == s.key?("radius")

            return problems << [ "#{base}/circle", "the centre #{s['circle']} is not named in points" ] unless pts.key?(s["circle"])

            if s.key?("through")
              return problems << [ "#{base}/through", "the point #{s['through']} is not named in points" ] unless pts.key?(s["through"])

              problems << [ "#{base}/through", "the circle cannot pass through its own centre" ] if s["through"] == s["circle"]
            elsif (num(s["radius"]) || 0) <= 0
              problems << [ "#{base}/radius", "the radius is more than 0" ]
            end
          when "arc", "sector"
            return problems << [ "#{base}/#{kind}", "a #{kind} needs two different points" ] if list[0] == list[1]
            return problems << [ base, "a #{kind} needs its centre: centre: O" ] unless s.key?("centre")
            return problems << [ "#{base}/centre", "the point #{s['centre']} is not named in points" ] unless pts.key?(s["centre"])

            o = pts[s["centre"]]
            ra = dist(o, pts[list[0]])
            rb = dist(o, pts[list[1]])
            return problems << [ "#{base}/#{kind}", "#{s[kind]} has its ends at different distances from #{s['centre']} (#{fmt(ra)} and #{fmt(rb)})" ] if (ra - rb).abs > TOL * ext
            problems << [ "#{base}/centre", "#{list[0]} and #{list[1]} cannot be the centre #{s['centre']}" ] if ra <= TOL * ext
          when "height"
            return problems << [ base, "a height needs its base: base: AB" ] unless s.key?("base")

            foot = names(s["base"])
            lost = foot.find { |n| !pts.key?(n) }
            return problems << [ "#{base}/base", "the point #{lost} is not named in points" ] if lost
            return problems << [ "#{base}/base", "a base needs two different points" ] if foot[0] == foot[1]

            apex, h = list
            return problems << [ "#{base}/height", "a height joins two different points" ] if apex == h

            a, b = foot.map { |n| pts[n] }
            return problems << [ "#{base}/height", "#{h} is not on the line #{s['base']}" ] if line_dist(pts[h], a, b) > TOL * ext
            problems << [ "#{base}/height", "#{s['height']} is not at a right angle to #{s['base']}" ] unless right?(sub(pts[apex], pts[h]), sub(b, a))
          end
        end

        def check_label(item, base, problems)
          return unless item["label_it"]

          n = Diagrams.label_words(item["label_it"])
          max = caps["label_words"]
          problems << [ "#{base}/label_it", "a label has #{n} words (at most #{max})" ] if n > max
        end

        # ---- one mark -------------------------------------------------------------------------------------------------------------------------------

        def check_mark(m, base, pts, ext, drawn, problems)
          own = MARK_KINDS.select { |k| m.key?(k) }
          return problems << [ base, "a mark is one thing: it has #{own.join(' and ')}" ] if own.size != 1

          kind = own.first
          stray = (m.keys - [ kind, "label_it" ] - MARK_FIELDS.fetch(kind)).first
          stray = "label_it" if kind == "parallel" && m.key?("label_it")
          return problems << [ "#{base}/#{stray}", "#{stray} does not belong to #{kind == 'angle' ? 'an angle' : "a #{kind}"} mark" ] if stray

          sides = kind == "parallel" ? m["parallel"] : [ m[kind] ]
          sides.each_with_index do |text, k|
            at = kind == "parallel" ? "#{base}/parallel/#{k}" : "#{base}/#{kind}"
            list = names(text)
            lost = list.find { |n| !pts.key?(n) }
            return problems << [ at, "the point #{lost} is not named in points" ] if lost
            return problems << [ at, "#{kind == 'angle' ? 'an angle' : 'a side'} needs different points" ] if list.uniq.size != list.size

            if kind == "angle"
              a, v, z = list
              return problems << [ at, "#{v} is not a vertex of #{text}: the sides #{v}#{a} and #{v}#{z} are not both drawn" ] unless drawn.call(v, a) && drawn.call(v, z)

              u = sub(pts[a], pts[v])
              w = sub(pts[z], pts[v])
              return problems << [ at, "the angle #{text} is flat: its sides are on one line" ] if cross(u, w).abs <= 1e-9 * norm(u) * norm(w)
              return problems << [ "#{base}/right", "the angle #{text} is not a right angle (it measures #{fmt(angle_of(text, pts))} degrees)" ] if m["right"] && !right?(u, w)
              return problems << [ "#{base}/right", "a right angle has no arcs" ] if m["right"] && m.key?("arcs")
            else
              return problems << [ at, "#{text} is not drawn: no shape has it as a side" ] unless drawn.call(list[0], list[1])
            end
          end
          return unless kind == "parallel"

          p, q = m["parallel"].map { |t| names(t).map { |n| pts[n] } }
          u = sub(p[1], p[0])
          w = sub(q[1], q[0])
          return problems << [ "#{base}/parallel", "#{m['parallel'][0]} and #{m['parallel'][1]} are not parallel" ] if cross(u, w).abs > 1e-9 * norm(u) * norm(w)

          problems << [ "#{base}/parallel", "#{m['parallel'][0]} and #{m['parallel'][1]} are on the same line" ] if line_dist(q[0], p[0], p[1]) <= TOL * ext
        end

        # Marks of one kind with the same explicit count (ticks, arcs) stand for equal things: they must be equal.
        def groups(marks, kind, field, base, problems)
          first = {}
          marks.each do |index, m|
            next unless m.key?(kind) && m.key?(field)

            value = yield(m)
            earlier = first[m[field]]
            if earlier.nil? then first[m[field]] = [ m[kind], value ]
            elsif (value - earlier[1]).abs > TOL * [ value.abs, earlier[1].abs, 1 ].max
              problems << [ "#{base}/#{index}/#{field}", "#{earlier[0]} and #{m[kind]} carry the same #{field} but are not equal (#{fmt(earlier[1])} and #{fmt(value)})" ]
              return nil
            end
          end
        end

        # ---- what is drawn ----------------------------------------------------------------------------------------------------------------------------

        # A callable (x, y) -> bool: is the side xy covered by a drawn stroke (both ends on one segment of a polygon, a segment, a chord, a height or a radius
        # of a sector, or on one drawn line)?
        def drawn_of(shapes, pts)
          strokes = []
          shapes.each do |s|
            kind = kind_of(s)
            list = names(s[kind])
            case kind
            when "polygon" then list.each_index { |k| strokes << [ :segment, pts[list[k]], pts[list[(k + 1) % list.size]] ] }
            when "segment", "chord", "height" then strokes << [ :segment, pts[list[0]], pts[list[1]] ]
            when "line" then strokes << [ :line, pts[list[0]], pts[list[1]] ]
            when "sector" then list.each { |n| strokes << [ :segment, pts[s["centre"]], pts[n] ] }
            end
          end
          ext = extent(pts.values)
          lambda do |x, y|
            strokes.any? do |kind, a, b|
              on = ->(p) { kind == :line ? line_dist(p, a, b) <= TOL * ext : segment_dist(p, a, b) <= TOL * ext }
              on.call(pts[x]) && on.call(pts[y])
            end
          end
        end

        # [centre, radius] of a circle, an arc or a sector
        def circle_of(s, pts)
          case kind_of(s)
          when "circle"
            o = pts[s["circle"]]
            [ o, s.key?("through") ? dist(o, pts[s["through"]]) : num(s["radius"]) ]
          else
            o = pts[s["centre"]]
            [ o, dist(o, pts[names(s[kind_of(s)])[0]]) ]
          end
        end

        def side_length(text, pts)
          a, b = names(text)
          dist(pts[a], pts[b])
        end

        # the measure of the angle ABC at B, in degrees (0 to 180)
        def angle_of(text, pts)
          a, v, z = names(text)
          u = sub(pts[a], pts[v])
          w = sub(pts[z], pts[v])
          Math.atan2(cross(u, w).abs, dot(u, w)) * 180 / Math::PI
        end

        # ---- plane arithmetic (the browser's geometry.js does the same operations) ---------------------------------------------------------------------

        def sub(p, q) = [ p[0] - q[0], p[1] - q[1] ]
        def dot(u, v) = u[0] * v[0] + u[1] * v[1]
        def cross(u, v) = u[0] * v[1] - u[1] * v[0]
        def norm(u) = Math.sqrt(dot(u, u))
        def dist(p, q) = norm(sub(p, q))
        def right?(u, v) = dot(u, v).abs <= 1e-9 * norm(u) * norm(v)

        def extent(points)
          xs = points.map(&:first)
          ys = points.map(&:last)
          [ xs.max - xs.min, ys.max - ys.min, 1e-9 ].max
        end

        def line_dist(p, a, b) = cross(sub(b, a), sub(p, a)).abs / norm(sub(b, a))

        def segment_dist(p, a, b)
          d = sub(b, a)
          t = [ [ dot(sub(p, a), d) / dot(d, d), 0 ].max, 1 ].min
          dist(p, [ a[0] + t * d[0], a[1] + t * d[1] ])
        end

        def area(ring) = ring.each_index.sum { |k| cross(ring[k], ring[(k + 1) % ring.size]) } / 2.0

        # Do two sides of the ring that do not touch cross? Sides that share a vertex only meet at it (a flat vertex is allowed).
        def crossing?(ring, ext)
          n = ring.size
          n.times do |i|
            ((i + 2)...n).each do |j|
              next if i.zero? && j == n - 1

              return true if segments_meet?(ring[i], ring[(i + 1) % n], ring[j], ring[(j + 1) % n], ext)
            end
          end
          false
        end

        def segments_meet?(a, b, c, d, ext)
          return true if [ [ c, a, b ], [ d, a, b ] ].any? { |p, s, e| segment_dist(p, s, e) <= TOL * ext } || [ [ a, c, d ], [ b, c, d ] ].any? { |p, s, e| segment_dist(p, s, e) <= TOL * ext }

          d1 = cross(sub(b, a), sub(c, a))
          d2 = cross(sub(b, a), sub(d, a))
          d3 = cross(sub(d, c), sub(a, c))
          d4 = cross(sub(d, c), sub(b, c))
          d1 * d2 < 0 && d3 * d4 < 0
        end

        def fmt(value) = value.round(3).to_s.sub(/\.0\z/, "")

        # ---- what the state prints (L4) ----------------------------------------------------------------------------------------------------------------

        # The names of the points the state draws, the labels of its shapes and marks, and its step line.
        def printed(data, state = 0)
          states = Diagrams.effective_states(data)
          eff = states.empty? ? data : states[[ state, states.size - 1 ].min]
          out = drawn_names(eff)
          (Array(eff["shapes"]) + Array(eff["marks"])).each { |item| out << item["label_it"] if item["label_it"] }
          op = Array(data["states"])[state].is_a?(Hash) ? data["states"][state]["op_it"] : nil
          out << op if op
          out.compact.uniq
        end

        # The points a state draws: every one a shape or a mark names, but the silent ones.
        def drawn_names(eff)
          used = []
          Array(eff["shapes"]).each do |s|
            KINDS.each { |k| used.concat(names(s[k])) if s.key?(k) }
            %w[centre through base].each { |k| used.concat(names(s[k])) if s.key?(k) }
          end
          Array(eff["marks"]).each do |m|
            used.concat(names(m["side"])) if m.key?("side")
            used.concat(names(m["angle"])) if m.key?("angle")
            Array(m["parallel"]).each { |t| used.concat(names(t)) }
          end
          (used - Array(eff["silent"])).uniq
        end
      end
    end
  end
end
