# frozen_string_literal: true

# Rebuild only the compiled .dat catalogues whose CSV text was rewritten by
# tools/rename_critter_cells.py. PSDK stores one Marshal array of strings per
# language and converts the CSV "\nl" escape into a real newline.
root = File.expand_path('..', __dir__)
list = File.join(root, 'tools', '.renamed_text_files')
return unless File.file?(list)

require 'csv'

changed = File.read(list, encoding: 'UTF-8').split("\n").reject(&:empty?)
changed.each do |name|
  csv_path = File.join(root, 'Data', 'Text', 'Dialogs', name)
  rows = CSV.read(csv_path, encoding: 'UTF-8')
  next if rows.empty?

  header = rows.shift
  next unless header.all? { |entry| entry.to_s.match?(/\A[a-z]{2,4}\z/) }

  header.each_with_index do |language, index|
    dat_path = csv_path.sub(/\.csv\z/, ".#{language}.dat")
    next unless File.file?(dat_path)

    values = rows.map { |row| row.fetch(index, '').to_s.gsub('\\nl', "\n") }
    File.binwrite(dat_path, Marshal.dump(values))
  end
end
puts "Rebuilt compiled text catalogues for #{changed.length} CSV files."
