# frozen_string_literal: true

class SpriteSheet
  attr_accessor :visible, :sy
  attr_reader :x, :y

  def initialize(*)
    @visible = true
  end

  def load(*); end
  def set_position(x, y); @x, @y = x, y; end
end

module RPG
  module Cache
    def self.interface_exist?(*); false; end
  end
end

def each_data_type; Array.new(59); end
$options = Struct.new(:language).new('en')

module UI
  class SpriteStack
    def data=(pokemon)
      @sprites.each { |sprite| sprite.data = pokemon }
    end
  end
end

module BattleUI
  class InfoBar < UI::SpriteStack
    include UI
    NO_INITIAL_IMAGE = nil
    attr_reader :sprites

    def initialize(enemy)
      @enemy = enemy
      @sprites = []
      create_sprites
    end

    def enemy?; @enemy; end
    def create_sprites; end
    def add_sprite(x, y, _image, type:)
      type.new(nil).tap { |sprite| sprite.set_position(x, y); @sprites << sprite }
    end
  end
end

require_relative '../../scripts/00000 Plugins/00000 BattleTypes/001 UI'
require_relative '../../scripts/00000 Plugins/00000 BattleTypes/002 InfoBar'
support = File.expand_path('../../scripts/00000 Plugins/00000 BattleTypes/003 TripleTypeSupport.rb', __dir__)
require support if File.file?(support)
require_relative '../../scripts/00000 Plugins/00002 DMC_TripleTypes/00000 Config'

raise 'historical third type is missing' unless DMC::TypeRework::CREATURE_TYPE_3[[:nibblet, 0]] == :flying
raise 'unknown species should have no third type' unless DMC::TypeRework::CREATURE_TYPE_3[[:unknown, 0]] == :__undef__
pokemon = Struct.new(:type1, :type2, :type3)
[false, true].each do |enemy|
  bar = BattleUI::InfoBar.new(enemy)
  raise 'battle bar must create three type sprites' unless bar.sprites.length == 3
  bar.data = pokemon.new(1, 2, 3)
  raise 'third type not shown' unless bar.sprites.last.visible && bar.sprites.last.sy == 3
  coords = bar.sprites.map { |sprite| [sprite.x, sprite.y] }
  coords.combination(2) do |a, b|
    raise 'type sprites overlap' if (a[0] - b[0]).abs < 19 && (a[1] - b[1]).abs < 19
  end
  bar.data = pokemon.new(1, 2, 0)
  raise 'undefined third type shown' if bar.sprites.last.visible
  bar.data = pokemon.new(1, 2, 3)
  raise 'third type not restored after switching' unless bar.sprites.last.visible
end
puts 'battle type sprites and restored type data PASS'
