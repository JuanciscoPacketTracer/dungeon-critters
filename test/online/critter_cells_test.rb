# frozen_string_literal: true

require_relative '../test_helper'
require 'json'

class CritterCellsTest < Minitest::Test
  ROOT = File.expand_path('../..', __dir__)

  def png_size(path)
    data = File.binread(path)
    return nil unless data.start_with?("\x89PNG\r\n\x1A\n".b)

    data[16, 8].unpack('NN')
  end

  def test_catalog_and_generated_assets
    catalog = JSON.parse(File.read(File.join(ROOT, 'Data/configs/critter_cells.json'), encoding: 'UTF-8'))
    assert_equal 23, catalog.fetch('materials').size
    assert_equal 9, catalog.fetch('cells').size
    assert_equal 4, catalog.fetch('extra_recipes').size

    catalog.fetch('materials').each do |material|
      path = File.join(ROOT, 'graphics/icons', "#{material.fetch('icon')}.png")
      assert File.file?(path), "missing #{path}"
      assert_equal [32, 32], png_size(path)
    end
    catalog.fetch('cells').each do |cell|
      icon = File.join(ROOT, 'graphics/icons', "#{cell.fetch('icon')}.png")
      sheet = File.join(ROOT, 'graphics/ball', "#{cell.fetch('sprite')}.png")
      assert File.file?(icon), "missing #{icon}"
      assert File.file?(sheet), "missing #{sheet}"
      assert_equal [32, 32], png_size(icon)
      assert_equal [64, 2048], png_size(sheet)
    end
    assert_equal [23, 22], png_size(File.join(ROOT, 'graphics/icons/menu_critters.png'))
  end

  def test_localized_cell_catalog_matches_generated_assets
    catalog = JSON.parse(File.read(File.join(ROOT, 'Data/configs/critter_cells.json'), encoding: 'UTF-8'))
    csv = File.join(ROOT, 'Data/Text/Dialogs/190002.csv')
    rows = CSV.read(csv, encoding: 'UTF-8')
    assert_equal %w[en es], rows.shift
    expected = (catalog['materials'].size + catalog['cells'].size) * 2 + 1
    assert_equal expected, rows.size
    rows.each do |english, spanish|
      refute_empty english.to_s.strip
      refute_empty spanish.to_s.strip
    end
    %w[en es].each do |language|
      path = File.join(ROOT, 'Data/Text/Dialogs', "190002.#{language}.dat")
      assert File.file?(path), "missing #{path}"
      assert_equal expected, Marshal.load(File.binread(path)).size
    end
  end

  def test_plural_catalog_has_room_for_critter_cells
    catalog = JSON.parse(File.read(File.join(ROOT, 'Data/configs/critter_cells.json'), encoding: 'UTF-8'))
    rows = CSV.read(File.join(ROOT, 'Data/Text/Dialogs/9001.csv'), encoding: 'UTF-8')
    rows.shift
    first_id = 1_151
    catalog.fetch('materials').each_with_index do |material, index|
      row = rows.fetch(first_id + index)
      assert_equal material.fetch('name'), row.fetch(0)
      refute_empty row.fetch(4)
    end
    catalog.fetch('cells').each_with_index do |cell, index|
      row = rows.fetch(first_id + catalog['materials'].size + index)
      assert_equal cell.fetch('name'), row.fetch(0)
      refute_empty row.fetch(4)
    end
  end

  def test_summary_text_catalog_includes_page_buttons
    rows = CSV.read(File.join(ROOT, 'Data/Text/Dialogs/9000.csv'), encoding: 'UTF-8')
    rows.shift
    assert_operator rows.size, :>=, 172
    assert_equal ': ribbons', rows[170].first
    assert_equal ': select', rows[171].first
    raw = File.binread(File.join(ROOT, 'Data/Text/Dialogs/9000.es.dat'))
    assert_operator Marshal.load(raw).size, :>=, 172
  end

  def test_runtime_text_loader_reads_the_new_catalogs
    old_language = ENV['TEST_GAME_LANGUAGE']
    ENV['TEST_GAME_LANGUAGE'] = 'en'
    assert_equal 'Stick', ext_text(190_002, 0)
    assert_equal 'Rough Cell', ext_text(190_002, 46)
    assert_equal 'Critter Cells', ext_text(190_002, 64)
    assert_equal ': ribbons', ext_text(9000, 170)
    assert_equal ': select', ext_text(9000, 171)
  ensure
    ENV['TEST_GAME_LANGUAGE'] = old_language
  end
end
