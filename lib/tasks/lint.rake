namespace :banco do
  namespace :lint do
    # Read-only scans of the approved content for a lint added after it was written (D-416). Nothing is written.
    #
    #   bin/rails banco:lint:copyable [SUBJECT=geography]
    #   bin/rails banco:lint:shuffled_positions [SUBJECT=geography]
    def print_lint_hits(hits, what)
      hits.group_by { |h| h[:topic] }.each do |topic, rows|
        puts topic
        rows.each { |h| puts "  #{h[:kind]} #{h[:ref]}: #{[ h[:place], h[:message] ].compact.join(': ')}" }
      end
      warn "#{hits.size} #{what} in #{hits.map { |h| h[:topic] }.uniq.size} approved topic(s)"
    end

    desc "Print the checks of the approved lessons whose key is printed in their own card (W-CHECK-ANSWER-IN-CARD); print only: [SUBJECT=key]"
    task copyable: :environment do
      print_lint_hits(Lint::Scan.copyable(subject: ENV["SUBJECT"].presence), "check(s) answerable by copying from the card")
    end

    desc "Print the texts of the approved lessons and items that name a shuffled row or option by its place (E-POSITION-IN-SHUFFLED); print only: [SUBJECT=key]"
    task shuffled_positions: :environment do
      print_lint_hits(Lint::Scan.shuffled_positions(subject: ENV["SUBJECT"].presence), "position word(s) in shuffled lists")
    end
  end
end
