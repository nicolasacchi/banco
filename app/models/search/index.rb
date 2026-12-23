module Search
  # The writer of the search database. A group of documents (lessons, items, answers, ...) is replaced as a whole inside
  # one transaction, but only the rows that changed are written: the rows of an unchanged unit keep their ids, and two
  # builds from the same primary database leave the same rows.
  module Index
    COLUMNS = %w[doc_key grp kind audience subject key revision_table revision_id status title body anchor lang topic_key skill student_key occurred_at digest].freeze
    INSERT_DOCUMENT = "INSERT INTO search_documents (id, #{COLUMNS.join(', ')}) VALUES (#{([ '?' ] * (COLUMNS.size + 1)).join(', ')})".freeze
    TRIGRAM_MAX = 30_000
    # What a row carries besides its columns, worked out from the document alone: the stems of the FTS table, the folded text of the
    # trigram table and the key under which two documents share a vector.
    Derived = Struct.new(:stems, :trigram, :text_key)

    module_function

    def connection = Record.connection

    # Runs a statement with ? placeholders (the values are quoted by Rails, never interpolated).
    def write(sql, *binds) = connection.execute(Record.sanitize_sql_array([ sql, *binds ]))

    def rows(sql, *binds) = connection.select_rows(Record.sanitize_sql_array([ sql, *binds ]))

    # The derived text of every document is made before the write transaction opens (the stems and the folding are the expensive part,
    # and the search database has one writer: a transaction that thinks holds every other writer for as long). Only the documents whose
    # digest differs from the stored one are made; a document that became stale meanwhile is made inside, which is slower but the same.
    #
    # docs: [Search::Doc]. Returns {added:, changed:, removed:, kept:, reused:}; reused counts the written rows that kept or were given
    # a vector because the text sent to the model is the same as before (D-315), so only a new text waits for the embedder.
    # +read_at+: when the builder began reading the primary database (Search::Indexer), kept as `read_GROUP` for SearchIndexJob.
    def replace_group(group, docs, read_at: nil)
      Schema.ensure!
      docs = docs.uniq(&:doc_key)
      counts = { added: 0, changed: 0, removed: 0, kept: 0, reused: 0 }
      stored = rows("SELECT doc_key, digest FROM search_documents WHERE grp = ?", group).to_h
      derived = docs.reject { |doc| stored[doc.doc_key] == doc.digest }.to_h { |doc| [ doc.doc_key, derive(doc) ] }
      connection.transaction do
        existing = rows("SELECT doc_key, id, digest FROM search_documents WHERE grp = ?", group).to_h { |k, id, d| [ k, [ id, d ] ] }
        writes = docs.reject { |doc| existing[doc.doc_key]&.last == doc.digest }
        # Read before anything is written: the donor of each text, and (in memory) the vectors other rows take from a donor, since a
        # donor whose own text changes loses its vector in this loop.
        donors = Vectors.donors(group, writes.map(&:key))
        donor_of = writes.to_h { |doc| [ doc.doc_key, donors[(derived[doc.doc_key] ||= derive(doc)).text_key] ] }
        given = Vectors.snapshot(writes.filter_map { |doc| donor_of[doc.doc_key] unless donor_of[doc.doc_key] == existing[doc.doc_key]&.first })
        docs.each do |doc|
          id, digest = existing.delete(doc.doc_key)
          donor = donor_of[doc.doc_key]
          if id.nil?
            id = insert(group, doc, derived: derived[doc.doc_key] ||= derive(doc))
            counts[:added] += 1
          elsif digest != doc.digest
            remove_row(id, keep_vector: donor == id)
            insert(group, doc, derived: derived[doc.doc_key] ||= derive(doc), id: id)
            counts[:changed] += 1
          else
            counts[:kept] += 1
            next
          end
          counts[:reused] += 1 if donor == id ? Vectors.redate(id, doc.digest) : Vectors.give(id, doc.digest, given[donor])
        end
        existing.each_value do |id, _|
          remove_row(id)
          counts[:removed] += 1
        end
        set_meta("built_#{group}", Time.current.utc.iso8601)
        set_meta("read_#{group}", read_at.utc.iso8601(6)) if read_at
      end
      counts
    end

    def derive(doc)
      text = "#{doc.title}\n#{doc.body}"
      Derived.new(Text.stem_column(text, doc.stem_langs), Text.fold(text).squish.first(TRIGRAM_MAX), Vectors.text_key(doc.title, doc.body))
    end

    # Writes only: +derived+ comes from derive. Returns the row's id.
    def insert(group, doc, derived:, id: nil)
      values = [ doc.doc_key, group, doc.kind, doc.audience, doc.subject, doc.key, doc.revision_table, doc.revision_id, doc.status, doc.title,
                 doc.body, doc.anchor, doc.lang, doc.topic_key, doc.skill, doc.student_key, doc.occurred_at, doc.digest ]
      write(INSERT_DOCUMENT, id, *values)
      id ||= connection.select_value("SELECT last_insert_rowid()").to_i
      write("INSERT INTO search_fts (rowid, title, body, stems) VALUES (?, ?, ?, ?)", id, doc.title, doc.body, derived.stems)
      write("INSERT INTO search_trigram (rowid, text) VALUES (?, ?)", id, derived.trigram)
      id
    end

    # +keep_vector+: the row is written again at once with the same text (Vectors.redate then sets the new digest on its vector).
    def remove_row(id, keep_vector: false)
      write("DELETE FROM search_fts WHERE rowid = ?", id)
      write("DELETE FROM search_trigram WHERE rowid = ?", id)
      write("DELETE FROM search_vectors WHERE doc_id = ?", id) unless keep_vector
      write("DELETE FROM search_documents WHERE id = ?", id)
    end

    # Drops every row (the next build fills the index again).
    def clear!
      Schema.ensure!
      connection.transaction do
        connection.execute("DELETE FROM search_fts")
        connection.execute("DELETE FROM search_trigram")
        connection.execute("DELETE FROM search_vectors")
        connection.execute("DELETE FROM search_documents")
        connection.execute("DELETE FROM search_meta")
      end
    end

    def set_meta(key, value)
      write("INSERT INTO search_meta (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", key, value)
    end

    def meta(key) = rows("SELECT value FROM search_meta WHERE key = ?", key).dig(0, 0)

    def count = Document.count

    # True once some group has been built: before the first build the doors say the index is empty.
    def built? = Document.exists?
  end
end
