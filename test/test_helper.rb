# frozen_string_literal: true

require 'minitest/autorun'
require 'csv'
require_relative '../scripts/00000 Plugins/00000 OnlineText/00000 OnlineText'

def ext_text(file_id, text_id)
  rows = CSV.read(File.expand_path("../Data/Text/Dialogs/#{file_id}.csv", __dir__))
  language = ENV.fetch('TEST_GAME_LANGUAGE', 'es')
  rows.fetch(text_id + 1).fetch(rows.first.index(language))
end
