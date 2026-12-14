# frozen_string_literal: true

require_relative '../test_helper'

# Headless exercise of the "old book" theme. It runs the theme source in an
# isolated module with a tiny PSDK-like runtime so it does not replace the UI
# stubs used by the rest of the suite.
module BookUiSandbox
  module_function

  def build_runtime
    sandbox = Module.new
    sandbox.module_eval <<~RUBY, __FILE__, __LINE__ + 1
      module Graphics
        @callbacks = []
        class << self
          def height
            240
          end

          def on_start(&block)
            @callbacks << block
          end

          def callbacks
            @callbacks
          end
        end
      end

      class Color
        attr_reader :channels

        def initialize(*channels)
          @channels = channels
        end
      end

      class Sprite
        attr_accessor :opacity
        attr_reader :bitmap, :z, :position

        def initialize(_viewport = nil)
          @opacity = 255
        end

        def set_bitmap(file, _cache = nil)
          @bitmap = file
          self
        end

        def set_z(value)
          @z = value
          self
        end

        def set_position(x, y)
          @position = [x, y]
          self
        end
      end

      module LiteRGSS
        module Fonts
          class << self
            def load_font(id, file)
              (@fonts ||= {})[id] = file
            end

            def set_default_size(id, size)
              (@sizes ||= {})[id] = size
            end

            def load_line_height(id, height)
              (@lines ||= {})[id] = height
            end

            def define_fill_color(id, color)
              (@fills ||= {})[id] = color
            end

            def define_outline_color(id, color)
              (@outlines ||= {})[id] = color
            end

            def define_shadow_color(id, color)
              (@shadows ||= {})[id] = color
            end

            def fonts
              @fonts ||= {}
            end

            def sizes
              @sizes ||= {}
            end

            def line_heights
              @lines ||= {}
            end
          end
        end
      end

      module UI
        class Text
          attr_accessor :text, :fill_color, :outline_color

          def initialize(string = '')
            @text = string
          end

          def multiline_text=(value)
            @text = value
          end
        end

        class SpriteStack
          attr_accessor :font_id

          def initialize(_viewport = nil)
            @texts = []
            @sprites = []
          end

          def add_text(_x, _y, _width, _height, string, _align = 0, _outline = nil, **_options)
            text = Text.new(string)
            @texts << text
            text
          end

          def add_sprite(_x, _y, bitmap, *_args, **_options)
            sprite = Sprite.new
            sprite.set_bitmap(bitmap)
            @sprites << sprite
            sprite
          end
          alias push add_sprite
          alias add_background add_sprite

          def with_font(font_id)
            previous = @font_id
            @font_id = font_id
            yield
          ensure
            @font_id = previous
          end

          def stack
            @sprites + @texts
          end

          def update_background_animation; end

          def move(_dx, _dy); end

          def simple_mouse_in?
            true
          end
        end

        class GenericBase < SpriteStack
          DEFAULT_KEYS = %i[A X Y B].freeze

          def initialize(viewport, _texts = [], _keys = DEFAULT_KEYS, hide_background_and_button: false)
            super(viewport)
          end
        end

        class Window < SpriteStack
          attr_reader :width, :height, :skin

          def initialize(viewport, _x = 2, _y = 2, width = 316, height = 48, skin: nil)
            super(viewport)
            @width = width
            @height = height
            @skin = skin
            @window_builder = [16, 16, 8, 8, 16, 8]
          end

          def window_builder
            @window_builder
          end

          def window_builder=(value)
            @window_builder = value
          end

          def sprite_stack
            @sprite_stack ||= SpriteStack.new(self)
          end

          def add_text(*arguments, **options)
            sprite_stack.add_text(*arguments, **options)
          end

          def push(*arguments, **options)
            sprite_stack.push(*arguments, **options)
          end

          def stack
            sprite_stack.stack
          end
        end
      end
    RUBY
    sandbox
  end
end

BOOKUI_SANDBOX = BookUiSandbox.build_runtime
BOOKUI_PATH = File.expand_path('../../scripts/00001 Online/00000 0 0 BookUI.rb', __dir__)
BOOKUI_SANDBOX.module_eval(File.read(BOOKUI_PATH), BOOKUI_PATH, 1)
BOOKUI = BOOKUI_SANDBOX.const_get(:DungeonCritters)::Online::BookUI
BOOKUI_RUNTIME = BOOKUI_SANDBOX

module GamePlay
  unless const_defined?(:BaseCleanUpdate, false)
    class BaseCleanUpdate
      def initialize; end
    end
  end
end

require_relative '../../scripts/00001 Online/00000 AuthClient'
require_relative '../../scripts/00001 Online/00002 CloudSaveClient'
require_relative '../../scripts/00001 Online/00003 CloudSaveScene'

class ZzBookUiTest < Minitest::Test
  PNG_HEADER = 16

  def png_size(path)
    header = File.binread(path, PNG_HEADER + 8)
    header.byteslice(PNG_HEADER, 8).unpack('NN')
  end

  def test_graphics_on_start_registers_the_ofl_fonts
    BOOKUI_RUNTIME::Graphics.callbacks.each(&:call)
    fonts = BOOKUI_RUNTIME::LiteRGSS::Fonts.fonts

    assert_equal 'Fonts/PixelifySans.ttf', fonts[BOOKUI::FONT_BODY]
    assert_equal 'Fonts/Jacquard24-Regular.ttf', fonts[BOOKUI::FONT_HEADING]
    assert_equal 24, BOOKUI_RUNTIME::LiteRGSS::Fonts.sizes.fetch(BOOKUI::FONT_HEADING)
    assert_equal 14, BOOKUI_RUNTIME::LiteRGSS::Fonts.line_heights.fetch(BOOKUI::FONT_BODY)
  end

  def test_book_assets_exist_with_the_expected_dimensions
    root = File.expand_path('../..', __dir__)
    assets = {
      'graphics/interface/book/open_book.png' => [320, 240],
      'graphics/interface/book/screen_frame.png' => [320, 240],
      'graphics/interface/book/tcard_panel.png' => [320, 240],
      'graphics/interface/book/divider.png' => [160, 10],
      'graphics/interface/book/ribbon_cursor.png' => [10, 16],
      'graphics/interface/book/seal.png' => [16, 16],
      'graphics/interface/book/quest_note.png' => [168, 96],
      'graphics/interface/book/menu_button.png' => [116, 20],
      'graphics/interface/book/notebook_page.png' => [320, 240],
      'graphics/interface/book/crafting_bench.png' => [320, 240],
      'graphics/interface/book/fade.png' => [320, 240],
      'graphics/pokedex/book_buttons.png' => [149, 39],
      'graphics/windowskins/book_page.png' => [24, 24],
      'graphics/interface/menu_icons_book.png' => [46, 264]
    }
    assets.each do |path, size|
      full = File.join(root, path)
      assert File.file?(full), "missing #{path}"
      assert_equal size, png_size(full), "unexpected size for #{path}"
    end
    {
      'graphics/interface/book/assets/load/box_main.png' => [226, 124],
      'graphics/interface/book/assets/team/but_party.png' => [131, 221],
      'graphics/interface/book/assets/summary/memo.png' => [320, 214],
      'graphics/interface/book/assets/tcard/button_background.png' => [320, 26]
    }.each do |path, size|
      full = File.join(root, path)
      assert File.file?(full), "missing #{path}"
      assert_equal size, png_size(full), "unexpected size for #{path}"
    end
    %w[PixelifySans.ttf Jacquard12-Regular.ttf Jacquard24-Regular.ttf OFL-PixelifySans.txt OFL-Jacquard12.txt OFL-Jacquard24.txt].each do |font|
      assert File.file?(File.join(root, 'Fonts', font)), "missing font #{font}"
    end
  end

  def test_window_helper_uses_the_book_skin_and_builder
    window = BOOKUI.window(nil, 8, 8, 304, 224)

    assert_instance_of BOOKUI::BookWindow, window
    assert_equal 'book_page', window.skin
    assert_equal [8, 8, 8, 8, 8, 8], window.send(:current_window_builder, 'book_page')
  end

  def test_base_uses_the_open_book_background
    base = BOOKUI.base(nil)

    assert_instance_of BOOKUI::Base, base
    assert_equal 'book/open_book', base.send(:background_filename)
  end

  def test_text_helper_applies_the_ink_palette
    stack = BOOKUI_RUNTIME::UI::SpriteStack.new
    text = BOOKUI.add_text(stack, 0, 0, 100, 18, 'hello')

    assert_kind_of BOOKUI_RUNTIME::UI::Text, text
    assert_equal [52, 35, 22], text.fill_color.channels
    assert_equal [238, 224, 190], text.outline_color.channels
  end

  def test_roman_numerals
    assert_equal 'I', BOOKUI.roman(1)
    assert_equal 'IV', BOOKUI.roman(4)
    assert_equal 'XII', BOOKUI.roman(12)
  end

  def test_pause_backdrop_is_a_static_book_screen
    backdrop = BOOKUI::PauseBackdrop.new(nil)

    assert_equal 'book/open_book', backdrop.bitmap
    assert_equal(-10, backdrop.z)
    assert_equal 0, backdrop.opacity
    assert_nil backdrop.update_snapshot
  end

  def test_online_hub_scene_builds_the_book_layout
    online = ::DungeonCritters::Online
    had_book_ui = online.const_defined?(:BookUI, false)
    online.const_set(:BookUI, BOOKUI) unless had_book_ui
    hub = online::OnlineHubScene.new
    hub.send(:create_graphics)
    hub.update_graphics

    assert_kind_of BOOKUI::BookWindow, hub.instance_variable_get(:@window)
    assert_equal DungeonCritters::Online::Text.get(:hub_title),
                 hub.instance_variable_get(:@title_text).text
    options = hub.instance_variable_get(:@option_texts)
    assert_equal 4, options.length
    assert_match(/\AI\.\s/, options.first.text)
    assert_instance_of BOOKUI_RUNTIME::Sprite, hub.instance_variable_get(:@choice_ribbon)
  ensure
    online.send(:remove_const, :BookUI) if defined?(online) && !had_book_ui && online.const_defined?(:BookUI, false)
  end
end
