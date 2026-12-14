# frozen_string_literal: true

require 'csv'

module Graphics
  def self.height
    240
  end
end

module GamePlay
  class << self
    attr_accessor :menu_mixin, :menu_class, :last_opened

    def open_quest_ui
      self.last_opened = :quests
    end

    def open_craft_system_ui
      self.last_opened = :crafting
    end
  end
  class BaseCleanUpdate
    def index_changed(variable, sub_key, add_key, max, min = 0)
      current = instance_variable_get(variable)
      delta = Input.repeat?(sub_key) ? -1 : (Input.repeat?(add_key) ? 1 : 0)
      instance_variable_set(variable, (current - min + delta) % (max - min + 1) + min)
      current != instance_variable_get(variable)
    end
  end
end

module Input
  class << self
    attr_accessor :key

    def repeat?(key); self.key == key; end
    def trigger?(_key); false; end
  end
end

class SpriteSheet
  attr_accessor :nb_y, :angle
  attr_reader :bitmap, :selected

  def initialize(rows)
    @nb_y = rows
    @bitmap = Struct.new(:height).new(ENV.fetch('ICON_HEIGHT', '198').to_i)
  end

  def select(x, y)
    @selected = [x, y]
  end

  def width; 23; end
  def height; 22; end
  def x; 0; end
  def y; 0; end
  def ox; 0; end
  def oy; 0; end
  def set_origin(*); end
  def set_position(*); end
end

module UI
  class SpriteStack
    Text = Struct.new(:text) do
      def multiline_text=(value)
        self.text = value
      end
    end
    attr_reader :x, :y, :icon, :label, :texts, :stack
    attr_accessor :visible

    def initialize(_viewport, x = 0, y = 0)
      @x, @y, @visible = x, y, true
      @texts, @stack = [], []
    end

    def add_background(*); end
    def add_sprite(_x, _y, _file, _columns = nil, rows = nil, type: nil)
      return if type.nil?

      @icon = type.new(rows)
    end
    def add_text(_x, _y, _width, _height, text, *, **)
      @label = text
      Text.new(text).tap { |item| @texts << item }
    end
    def move(dx, dy)
      @x += dx
      @y += dy
    end
    def simple_mouse_in?; true; end
  end
end

module PFM
  module Text
    TRNAME = ['[PLAYER]'].freeze
  end
end

def text_get(_file, index)
  "base-#{index}"
end

def ext_text(file, index)
  return 'Exit' if file == 9000 && index == 26

  rows = CSV.read(File.join(__dir__, '..', '..', 'Data', 'Text', 'Dialogs', "#{file}.csv"))
  rows.fetch(index + 1).fetch(rows.first.index(ENV.fetch('LANGUAGE', 'en')))
end

def play_decision_se; end
def play_cursor_se; end

$trainer = Struct.new(:name, :playing_girl).new('Player', false)
require_relative '../../scripts/psdk_scripts/4_Systems_100_Menu'
require_relative '../../scripts/00000 Plugins/00000 OnlineText/00000 OnlineText'
class UI::PSDKMenuButtonBase
  private

  def create_animation; end
end
%i[open_leaderboard open_cloud_saves open_public_profile].each do |action|
  GamePlay::Menu.register_button(action) { true }
end
extra_actions = Array.new(ENV.fetch('EXTRA_OPTIONS', '0').to_i) { |index| :"extra_#{index}" }
extra_actions.each { |action| GamePlay::Menu.register_button(action) { true } }
hook = File.expand_path('../../scripts/00001 Online/00004 PauseMenu.rb', __dir__)
require hook if File.file?(hook)

menu = GamePlay::Menu.allocate
conditions = GamePlay::Menu::ACTION_LIST.map do |action|
  ENV['HIDE_ONLINE'] != '1' || !%i[open_leaderboard open_cloud_saves open_public_profile].include?(action)
end
menu.instance_variable_set(:@conditions, conditions)
menu.send(:init_indexes)
indexes = menu.instance_variable_get(:@image_indexes)
actions = indexes.map { |index| GamePlay::Menu::ACTION_LIST[index] }
expected = %i[open_dex open_party open_bag open_tcard open_option open_save open_quests open_crafting]
expected.concat(%i[open_leaderboard open_cloud_saves open_public_profile]) unless ENV['HIDE_ONLINE'] == '1'
expected.concat(extra_actions).push(:open_quit)
raise "wrong menu actions: #{actions.inspect}" unless actions == expected

menu.instance_variable_set(:@viewport, nil)
menu.instance_variable_set(:@index, actions.length - 1)
menu.instance_variable_set(:@max_index, actions.length - 1)
menu.instance_variable_set(:@entering, false)
menu.instance_variable_set(:@quiting, false)
menu.send(:create_buttons)
buttons = menu.instance_variable_get(:@buttons)
raise 'saved last selection not visible' unless buttons.last.visible
custom = %i[open_quests open_crafting open_leaderboard open_cloud_saves open_public_profile] & actions
labels = ENV.fetch('LANGUAGE', 'en') == 'es' ?
  ['Misiones', 'Fabricación', 'Clasificación', 'Partidas en nube', 'Perfil público'] :
  ['Quests', 'Crafting', 'Ranking', 'Cloud saves', 'Public profile']
all_custom = %i[open_quests open_crafting open_leaderboard open_cloud_saves open_public_profile]
custom.each do |action|
  button = buttons.fetch(actions.index(action))
  raise "#{action} has wrong label" unless button.label == labels.fetch(all_custom.index(action))
  raise "#{action} is not using 22px rows" unless button.icon.nb_y == ENV.fetch('ICON_HEIGHT', '198').to_i / 22
  row = DungeonCritters::Online::PauseMenu::ICON_ROWS.fetch(action)
  row = DungeonCritters::Online::PauseMenu::ICON_FALLBACKS.fetch(action) if row >= button.icon.nb_y
  raise "#{action} has wrong icon" unless button.icon.selected == [0, row]
end
actions.each_index do |index|
  Input.key = :DOWN
  menu.update_inputs
  raise "wrong keyboard selection #{index}" unless menu.instance_variable_get(:@index) == index
  button = buttons[index]
  raise "selection #{index} not visible" unless button.visible && button.y >= 16 && button.y + 22 <= Graphics.height
  visible = buttons.select(&:visible)
  raise 'visible buttons overlap' unless visible.map(&:y).uniq.length == visible.length
  raise 'too many visible buttons' if visible.length > 9
end
Input.key = nil
first_visible = buttons.index(&:visible)
menu.update_mouse(true)
raise 'hidden button intercepted mouse' unless menu.instance_variable_get(:@index) == first_visible
menu.instance_variable_set(:@in_save, true)
menu.visible = false
menu.visible = true
raise 'hidden buttons became visible after returning from save' unless buttons.count(&:visible) <= 9

%i[open_quests open_crafting].each do |action|
  menu.instance_variable_set(:@index, actions.index(action))
  menu.send(:action)
  raise "#{action} did not open its scene" unless GamePlay.last_opened == (action == :open_quests ? :quests : :crafting)
end

quest = Struct.new(:quest_id, :objective_text_list)
$quests = Struct.new(:active_quests).new({
  1 => quest.new(1, [['First objective', true], ['Next objective', false]]),
  2 => quest.new(2, [['Side objective', false]])
})
def data_quest(id)
  Struct.new(:name, :is_primary).new(id == 1 ? 'Primary mission' : 'Side mission', id == 1)
end
menu.define_singleton_method(:create_viewport) { @viewport = nil }
menu.define_singleton_method(:create_background) {}
menu.define_singleton_method(:add_disposable) { |*| }
menu.send(:create_graphics)
card = menu.instance_variable_get(:@current_quest_card)
raise 'active quest card missing' unless card
raise 'primary quest not displayed' unless card.texts.first.text.include?('Primary mission')
raise 'next quest objective not displayed' unless card.texts.last.text == 'Next objective'
menu.visible = false
raise 'quest card visible behind save' if card.visible
menu.visible = true
raise 'quest card not restored after save' unless card.visible
$quests.active_quests.clear
empty_menu = GamePlay::Menu.allocate
empty_menu.instance_variable_set(:@conditions, conditions)
empty_menu.send(:init_indexes)
empty_menu.instance_variable_set(:@index, 0)
empty_menu.define_singleton_method(:create_viewport) { @viewport = nil }
empty_menu.define_singleton_method(:create_background) {}
empty_menu.send(:create_graphics)
raise 'quest card shown with no active quests' if empty_menu.instance_variable_get(:@current_quest_card)
puts 'pause menu actions, labels, icons and scrolling PASS'
