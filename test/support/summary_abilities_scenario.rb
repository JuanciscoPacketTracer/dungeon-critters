# frozen_string_literal: true

module BaseCleanUpdate
  class FrameBalanced
    def initialize; end
    def play_decision_se; end
    def index_changed(name, left, right, last)
      delta = Input.repeat?(left) ? -1 : (Input.repeat?(right) ? 1 : 0)
      return false if delta.zero?
      instance_variable_set(name, (instance_variable_get(name) + delta) % (last + 1))
      true
    end
  end
end

module Input
  class << self
    attr_accessor :key
    def repeat?(key); self.key == key; end
    def trigger?(key); self.key == key; end
  end
end

module PFM
  class PokemonBattler; end
end

module Configs
  def self.settings
    @settings ||= Struct.new(:show_contest_summary_page, :show_ribbons_summary_page).new(true, true)
  end
end

module UI
  class Text
    attr_accessor :text, :visible
    def initialize(text); @text = text; @visible = true; end
    def load_color(_color); end
    def multiline_text=(text); @text = text; end
    def real_width; @text.to_s.length; end
  end

  class SymText; end
  class SymMultilineText; end
  class RibbonSprite
    attr_accessor :data, :visible
    def select(*); end
    def select_title(*); end
  end

  class SpriteStack
    attr_accessor :visible, :data
    attr_reader :texts
    def initialize(*); @visible = true; end
    def push(*); end
    def add_text(_x, _y, _width, _height, text, *, **)
      (@texts ||= []) << Text.new(text)
      @texts.last
    end
    def add_sprite(*, type: nil); type ? type.new : Object.new; end
  end

  class Page < SpriteStack
    attr_accessor :index, :ribbon_index, :offset
    attr_reader :skills
    def initialize(*); super; @index = 0; @ribbon_index = -1; @skills = []; end
  end
  class Summary_Memo < Page; end
  class Summary_Skills < Page; end
  class Summary_Contest < Summary_Skills; end
  NO_INITIAL_IMAGE = nil
end

def catalog_text(file, id)
  language = ENV.fetch('TEST_GAME_LANGUAGE', 'en')
  path = File.expand_path("../../Data/Text/Dialogs/#{file}.#{language}.dat", __dir__)
  Marshal.load(File.binread(path))[id] || "Unable to find text #{id} in dialog file #{file}."
end
def text_get(file, id); file == 74 ? catalog_text(100_074, id) : 'Ability'; end
def ext_text(file, id)
  return catalog_text(file, id) if file == 190_000 || (file == 9000 && id == 170)

  "text #{id}"
end
require_relative '../../scripts/00000 Plugins/00000 OnlineText/00000 OnlineText'
Ability = Struct.new(:name, :descr)
def data_ability(id); Ability.new("Ability #{id}", "Description #{id}"); end

source_path = File.expand_path('../../scripts/psdk_scripts/4_Systems_102_Party.rb', __dir__)
source = File.read(source_path)
stat_start = source.index('  class Summary_Stat < SpriteStack')
stat_end = source.index("\n  # Window responsive", stat_start + 1)
ribbon_start = source.index('  class Summary_Ribbons < SpriteStack')
ribbon_end = source.index("\n  class Summary_Remind", ribbon_start)
raise 'PSDK summary pages not found' unless stat_start && stat_end && ribbon_start && ribbon_end
UI.module_eval(source[stat_start...stat_end], source_path, source[0...stat_start].count("\n") + 1)
UI.module_eval(source[ribbon_start...ribbon_end], source_path, source[0...ribbon_start].count("\n") + 1)
class UI::Summary_Stat
  def initialize(viewport); super(viewport); end
end
start = source.index('  class Summary < BaseCleanUpdate::FrameBalanced')
finish = source.index("\n  end\nend\nGamePlay.party_menu_mixin", start)
raise 'PSDK summary class not found' unless start && finish
module GamePlay; end
GamePlay.module_eval(source[start...(finish + "\n  end".length)], source_path, source[0...start].count("\n") + 1)

plugin = File.expand_path('../../scripts/00000 Plugins/00003 DMC_SummaryRevamp/00000 SummaryRevamp.rb', __dir__)
require plugin if File.file?(plugin)

stat = UI::Summary_Stat.allocate
stat.send(:init_ability)
errors = []
errors << 'individual ability is still shown on stats page' unless stat.texts.nil? || stat.texts.empty?

Creature = Struct.new(:abilities, :ribbons, :title_ribbon) do
  def get_data; self; end
  def egg?; false; end
end
creature = Creature.new([1, 2, 3], [])
scene = GamePlay::Summary.new(creature)
scene.instance_variable_set(:@viewport, nil)
scene.instance_variable_set(:@base_ui, Struct.new(:mode).new)
scene.send(:create_uis)
pages = scene.instance_variable_get(:@uis)
raise 'contest page remains' if pages.any? { |page| page.is_a?(UI::Summary_Contest) }
page = pages.find { |item| item.class.name == 'UI::Summary_Abilities' }
raise 'abilities page missing' unless page
errors << 'moves page missing' unless pages.any? { |p| p.is_a?(UI::Summary_Skills) }
errors << 'ribbons page still exists' if pages.any? { |p| p.is_a?(UI::Summary_Ribbons) }
ENV['TEST_GAME_LANGUAGE'] = 'en'
raise errors.join('; ') unless errors.empty?
page.data = creature
rows = page.instance_variable_get(:@rows)
descriptions = page.instance_variable_get(:@description_lines)
raise 'three abilities not shown' unless rows.map(&:text).map(&:strip) == ['> Ability 1', 'Ability 2', 'Ability 3']
raise 'first description missing' unless descriptions.map(&:text).join.include?('Description 1')
page.move_index(1)
raise 'selected description did not change' unless descriptions.map(&:text).join.include?('Description 2')
page.visible = false
page.visible = true
page.data = Creature.new([1, 1])
page.visible = false
page.visible = true
raise 'duplicate or empty rows shown' unless rows.count(&:visible) == 1

scene.instance_variable_set(:@index, pages.index(page))
Input.key = :DOWN
scene.send(:update_inputs_view)
raise 'ability navigation not handled' unless page.index == 0 # one distinct ability
page.data = creature
scene.send(:update_inputs_view)
raise 'ability selection not handled' unless page.index == 1
scene.send(:update_mouse_move_button)
scene.send(:mouse_next_ability)
raise 'mouse ability selection not handled' unless page.index == 2
raise 'moves label missing ability page' unless scene.send(:load_texts)[14][2].include?('abilities')
raise 'abilities controls are incorrect' unless scene.send(:ctrl_id_state) == 16
Input.key = :RIGHT
scene.send(:update_inputs_view)
raise 'keyboard did not wrap to memo' unless scene.instance_variable_get(:@index) == 0
raise 'memo controls are incorrect' unless scene.send(:ctrl_id_state) == 18
Input.key = :LEFT
scene.send(:update_inputs_view)
raise 'keyboard did not wrap backwards to abilities' unless scene.instance_variable_get(:@index) == 3
scene.send(:mouse_right)
raise 'mouse did not wrap to memo' unless scene.instance_variable_get(:@index) == 0
scene.send(:mouse_left)
raise 'mouse did not wrap to abilities' unless scene.instance_variable_get(:@index) == 3
Configs.settings.show_ribbons_summary_page = false
scene.send(:mouse_right)
raise 'mouse did not wrap to memo' unless scene.instance_variable_get(:@index) == 0
raise 'memo controls are incorrect without ribbons' unless scene.send(:ctrl_id_state) == 18
scene.send(:mouse_left)
raise 'mouse did not skip ribbons backwards' unless scene.instance_variable_get(:@index) == 3
raise 'abilities controls are incorrect without ribbons' unless scene.send(:ctrl_id_state) == 16
%w[en es].each do |language|
  ENV['TEST_GAME_LANGUAGE'] = language
  expected = language == 'en' ? ': abilities' : ': habilidades'
  controls = scene.send(:load_texts)
  raise "#{language}: memo control does not point to abilities" unless controls[18][1] == expected
  raise "#{language}: moves control does not point to abilities" unless controls[14][2] == expected
end
ENV['TEST_GAME_LANGUAGE'] = 'en'
page.data = Creature.new([])
raise 'empty list must not show rows' if rows.any?(&:visible)
page.data = Creature.new([1, 2, 3, 4])
page.move_index(3)
raise 'long list does not scroll' unless rows.last.text.include?('Ability 4')
skill_scene = GamePlay::Summary.new(creature, :skill)
raise 'skill selection opened wrong page' unless skill_scene.instance_variable_get(:@index) == pages.index { |p| p.is_a?(UI::Summary_Skills) }
puts 'summary abilities, navigation, moves and no ribbons or contest PASS'
