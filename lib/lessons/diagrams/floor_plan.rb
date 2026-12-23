# frozen_string_literal: true

module Lessons
  module Diagrams
    # floor_plan (D-420, round 14c): a plan of a home, a classroom or a shop on a grid of at most 4 x 4 cells. `rooms` are rectangles of whole cells
    # (`x`, `y`, `w`, `h`), `doors` are gaps in a wall (`between: [room, room]` or `[room, outside]` with a `side`, `at` the cell of the wall), `items` are
    # objects placed in a room at a cell (`cell`, default the room's first) and against a wall of it (`edge`, default the middle). A state lights rooms and
    # objects (`highlight`). Select sets `rooms` and `items`: the figure of a select check keeps the names of `given` only and the candidates are the
    # other ones, so "the room next to the kitchen" can be asked with the kitchen named and every candidate drawn alike (L3); its alt, caption, states,
    # roles and ids are neutral (served: r1.., i1.. in reading order, label "·"). The labels are text of the lesson (`label_it`): in a bilingual course
    # the target text under `label_en|es` folds into the slot like every other figure's. The browser twin is lesson/diagrams/maps/floor_plan.js; both run
    # test/fixtures/diagrams/types/floor_plan.json (the first finding, the printed strings, the select targets).
    module FloorPlan
      extend Contract

      SIDES = %w[n e s w].freeze
      STEP = { "n" => [ 0, -1 ], "e" => [ 1, 0 ], "s" => [ 0, 1 ], "w" => [ -1, 0 ] }.freeze
      OPPOSITE = { "n" => "s", "s" => "n", "e" => "w", "w" => "e" }.freeze
      OUTSIDE = "outside"
      # the label of every room and object a select figure does not name: never drawn, it only keeps the served figure valid
      NEUTRAL_LABEL = "·"
      NEUTRAL_ALT = "Una pianta con stanze e oggetti, senza i nomi: tocca la parte che la domanda chiede."
      NEUTRAL_DROPS = %w[caption_it highlight states].freeze

      class << self
        # ---- the grid ---------------------------------------------------------------------------------------------------------------------------

        def cells_of(room) = (room["y"]...(room["y"] + room["h"])).flat_map { |y| (room["x"]...(room["x"] + room["w"])).map { |x| [ x, y ] } }

        def room_at(rooms, x, y) = rooms.find { |r| x >= r["x"] && x < r["x"] + r["w"] && y >= r["y"] && y < r["y"] + r["h"] }

        # The edges [cx, cy, side] of room +a+ (cells in reading order) that face room +b+, or, without +b+, that face no room (the plan's border or an empty cell),
        # on +side+ when given: the cells of a wall a door can be in, in the order `at` counts them.
        def wall(rooms, a, b = nil, side = nil)
          cells_of(a).flat_map do |x, y|
            SIDES.filter_map do |s|
              next if side && s != side

              dx, dy = STEP.fetch(s)
              other = room_at(rooms, x + dx, y + dy)
              [ x, y, s ] if b ? other.equal?(b) : other.nil?
            end
          end
        end

        # one physical edge, whoever names it: horizontal ("h", column, boundary row) or vertical ("v", boundary column, row)
        def edge_key(x, y, side)
          case side
          when "n" then [ "h", x, y ]
          when "s" then [ "h", x, y + 1 ]
          when "w" then [ "v", x, y ]
          else [ "v", x + 1, y ]
          end
        end

        # where an object stands, for the reading order: its slot in quarter cells, rows first
        def slot(item, room)
          x, y = item["cell"] || [ room["x"], room["y"] ]
          [ 4 * y + { "n" => 1, "s" => 3 }.fetch(item["edge"], 2), 4 * x + { "w" => 1, "e" => 3 }.fetch(item["edge"], 2) ]
        end

        # ---- checks (the browser's semantic() gives the same first finding, in the same order) ----------------------------------------------------------------

        def static(data, c)
          roles(data, c, "")
          rooms = data["rooms"]
          known = {}
          rooms.each_with_index do |room, i|
            at = "/rooms/#{i}"
            return c.diagram("#{at}/id", "the id #{room['id']} is used twice", rule: "id#{at}") if known.key?(room["id"])
            return c.diagram("#{at}/id", "outside is not the name of a room", rule: "outside#{at}") if room["id"] == OUTSIDE

            known[room["id"]] = true
            before = c.findings.size
            c.label("#{at}/label_it", room["label_it"])
            return if c.findings.size > before

            same = rooms.index { |x| x["label_it"].strip.downcase == room["label_it"].strip.downcase }
            return c.diagram("#{at}/label_it", "two rooms are called #{room['label_it']}", rule: "same#{at}") if same != i
            return c.diagram(at, "the room #{room['id']} leaves the plan", rule: "bounds#{at}") if room["x"] + room["w"] > data["cols"] || room["y"] + room["h"] > data["rows"]

            other = rooms.first(i).find { |r| (cells_of(r) & cells_of(room)).any? }
            return c.diagram(at, "the rooms #{other['id']} and #{room['id']} share a cell", rule: "overlap#{at}") if other
          end
          edges = []
          Array(data["doors"]).each_with_index { |door, i| return if door_problem(door, i, rooms, c, edges) }
          items = Array(data["items"])
          slots = Hash.new { |h, k| h[k] = [] }
          items.each_with_index do |item, i|
            at = "/items/#{i}"
            return c.diagram("#{at}/id", "the id #{item['id']} is used twice", rule: "id#{at}") if known.key?(item["id"])

            known[item["id"]] = true
            before = c.findings.size
            c.label("#{at}/label_it", item["label_it"])
            return if c.findings.size > before

            if item["icon"] && !Lessons::Icons.allowed?(c.subject, item["icon"])
              return c.add("E-LESSON-ICON", "#{at}/icon", "#{item['icon']} is not an icon of #{c.subject} (config/banco/icons.yml)", rule: "icon#{at}")
            end
            room = rooms.find { |r| r["id"] == item["in"] }
            return c.diagram("#{at}/in", "#{item['in']} is not a room", rule: "in#{at}") unless room

            cell = item["cell"] || [ room["x"], room["y"] ]
            return c.diagram("#{at}/cell", "the cell #{cell.join(', ')} is not in the room #{room['id']}", rule: "cell#{at}") unless cells_of(room).include?(cell)

            taken = slots[cell]
            edge = item["edge"] || "c"
            return c.diagram(at, "two objects are in the same place of a cell", rule: "slot#{at}") if taken.include?(edge)

            both = taken + [ edge ]
            return c.diagram(at, "a cell holds one object, or two against opposite walls", rule: "slot#{at}") unless both.size == 1 || (both.size == 2 && OPPOSITE[both[0]] == both[1])

            taken << edge
          end
          Array(data["given"]).each_with_index do |id, k|
            return c.diagram("/given/#{k}", "#{id} is not a room or an object", rule: "given/#{k}") unless known.key?(id)
          end
          nil
        end

        # a colour role must be one of the palette's: found first, in the order of the data, as the browser's run() does before its own checks
        def roles(node, c, path)
          case node
          when Hash then node.each { |k, v| k == "role" && v.is_a?(String) ? c.role("#{path}/#{k}", v) : roles(v, c, "#{path}/#{k}") }
          when Array then node.each_with_index { |v, i| roles(v, c, "#{path}/#{i}") }
          end
        end

        # The first finding of door +i+ (it has added it), or nil.
        def door_problem(door, i, rooms, c, edges)
          at = "/doors/#{i}"
          from, to = door["between"]
          a = rooms.find { |r| r["id"] == from }
          return c.diagram("#{at}/between/0", "#{from} is not a room", rule: "door#{at}") unless a

          b = rooms.find { |r| r["id"] == to }
          return c.diagram("#{at}/between/1", "#{to} is not a room (or outside)", rule: "door#{at}") unless b || to == OUTSIDE
          return c.diagram("#{at}/between", "a door joins two different rooms", rule: "door#{at}") if from == to

          if b
            return c.diagram("#{at}/side", "the side is only for a door to the outside", rule: "door#{at}") if door["side"]

            list = wall(rooms, a, b)
            return c.diagram("#{at}/between", "the rooms #{from} and #{to} share no wall", rule: "door#{at}") if list.empty?
          else
            return c.diagram("#{at}/side", "a door to the outside names its side", rule: "door#{at}") unless door["side"]

            list = wall(rooms, a, nil, door["side"])
            return c.diagram("#{at}/side", "the room #{from} has no outside wall on that side", rule: "door#{at}") if list.empty?
          end
          index = door["at"] || 0
          return c.diagram("#{at}/at", "the wall has #{list.size} cells: at is 0 to #{list.size - 1}", rule: "door#{at}") if index >= list.size

          mine = edge_key(*list[index])
          return c.diagram(at, "two doors are in the same place", rule: "door#{at}") if edges.include?(mine)

          edges << mine
          nil
        end

        def state(eff, c, path)
          known = eff["rooms"].map { |r| r["id"] } + Array(eff["items"]).map { |x| x["id"] }
          Array(eff["highlight"]).each_with_index do |id, k|
            return c.diagram("#{path}/highlight/#{k}", "#{id} is not a room or an object", rule: "hl#{path}/#{k}") unless known.include?(id)
          end
          nil
        end

        # ---- the select check's figure and the teacher's words -----------------------------------------------------------------------------------------------

        # The ids of rooms (set `rooms`) or objects (set `items`) in reading order, the ones `given` left out: the candidates of a select check.
        def targets(data, set)
          given = Array(data["given"])
          case set.to_s
          when "rooms" then data["rooms"].sort_by { |r| [ r["y"], r["x"] ] }.map { |r| r["id"] } - given
          when "items"
            rooms = data["rooms"]
            Array(data["items"]).sort_by { |x| slot(x, rooms.find { |r| r["id"] == x["in"] }) }.map { |x| x["id"] } - given
          else []
          end
        end

        def target_names(data, set)
          labels = (data["rooms"] + Array(data["items"])).to_h { |x| [ x["id"], x["label_it"] ] }
          targets(data, set).to_h { |id| [ id, labels[id] ] }
        end

        # Every candidate of the select figure is drawn alike: what the served figure could still mark (a lit piece) is dropped (L3).
        def select_signatures(data, set)
          figure = served(data, mode: :select)
          targets(data, set).to_h { |id| [ id, Array(figure["highlight"]).include?(id) ] }
        end

        # The figure as the student's page gets it. A select check's figure has no states, no lit piece, no colour role, no caption, a neutral alt text, and
        # no name but the `given` ones: the body is in the page (a script tag), so a name only left undrawn would still be read in the source. Rooms and objects
        # are numbered in reading order (r1.., i1..); the grading maps tN back through the stored check (SelectTargets.id_map), never through these ids.
        def served(data, mode: :student)
          out = StudentBody.diagram_generic(data)
          return out unless mode == :select

          given = Array(data["given"])
          rooms = data["rooms"].sort_by { |r| [ r["y"], r["x"] ] }
          items = Array(data["items"]).sort_by { |x| slot(x, data["rooms"].find { |r| r["id"] == x["in"] }) }
          names = rooms.each_with_index.to_h { |r, k| [ r["id"], "r#{k + 1}" ] }.merge(items.each_with_index.to_h { |x, k| [ x["id"], "i#{k + 1}" ] })
          label = ->(x) { given.include?(x["id"]) ? x["label_it"] : NEUTRAL_LABEL }
          out = out.except(*NEUTRAL_DROPS)
          out["alt_it"] = NEUTRAL_ALT
          out["rooms"] = rooms.map { |r| r.slice("x", "y", "w", "h").merge("id" => names[r["id"]], "label_it" => label.call(r)) }
          out["items"] = items.map { |x| x.slice("icon", "cell", "edge").merge("id" => names[x["id"]], "label_it" => label.call(x), "in" => names[x["in"]]) } if items.any?
          out["doors"] = data["doors"].map { |d| d.merge("between" => d["between"].map { |id| names.fetch(id, id) }) } if data["doors"]
          out["given"] = given.map { |id| names[id] } if given.any?
          out
        end

        # Every string the state prints (L4): the names of the rooms and of the objects, and the state's line.
        def printed(data, state = 0)
          out = (data["rooms"] + Array(data["items"])).map { |x| x["label_it"] }
          op = data["states"] && data["states"][state] && data["states"][state]["op_it"]
          out << op if op
          out.compact.uniq
        end

        def reachable(_data) = []
      end
    end
  end
end
