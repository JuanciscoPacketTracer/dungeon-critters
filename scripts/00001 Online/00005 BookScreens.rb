# frozen_string_literal: true

# Pixel-art book styling for the PSDK screens outside the online subset:
# bag, options, trainer card, party and critter summary.
#
# The screens keep their original layouts, data and localized texts; this file
# only replaces the generic background with the book page, swaps background
# artwork where it is a plain template, tints the existing pixel-art panels
# with parchment tones and adds the pixel book frame. No visible text is added
# or hardcoded here: all labels still come from the project's CSV catalogues.
module DungeonCritters
  module Online
    module BookScreens
      module_function

      def available?
        defined?(DungeonCritters::Online::BookUI)
      end

      # Apply the shared tint + frame pass after a screen built its graphics.
      def apply(scene)
        return scene unless available?

        DungeonCritters::Online::BookUI.tint_scene(scene)
      end

      # Recolor the trainer card texts so they read as ink on the parchment card
      # and pull the header texts inside the page border.
      def paint_tcard(scene)
        return scene unless available?

        texts = scene.instance_variable_get(:@texts)
        return scene unless texts.respond_to?(:stack)

        theme = DungeonCritters::Online::BookUI
        texts.stack.each { |item| theme.paint(item, :ink) if item.respond_to?(:fill_color=) }
        stack = texts.stack.select { |item| item.respond_to?(:load_color) }
        color_id = theme::COLOR_IDS[:ink]
        stack.each { |item| item.load_color(color_id) }
        place_tcard_text(stack)
        scene
      rescue StandardError
        scene
      end

      # Positions of the six engine texts, in creation order.
      def place_tcard_text(stack)
        positions = {
          0 => [14, 12, 0],     # adventure start date
          1 => [208, 12, 94],   # money (right aligned)
          2 => [198, 95, 102],  # trainer name (name plate)
          3 => [198, 124, 102], # ID number
          4 => [122, 151, 176], # badges
          5 => [122, 184, 176]  # play time
        }
        stack.each_with_index do |text, index|
          data = positions[index]
          next unless data

          x, y, width = data
          text.set_position(x, y) if text.respond_to?(:set_position)
          text.width = width if width.positive? && text.respond_to?(:width=)
        end
      end

      # Fit the engine trainer sprite inside the certificate portrait frame.
      def fit_tcard_player(scene)
        sprite = scene.instance_variable_get(:@trainer_sprite)
        return unless sprite

        sprite.set_origin(sprite.width / 2, sprite.height / 2) if sprite.respond_to?(:set_origin)
        sprite.set_position(249, 52) if sprite.respond_to?(:set_position)
        if sprite.respond_to?(:zoom_x=)
          sprite.zoom_x = 0.72
          sprite.zoom_y = 0.72
        end
      rescue StandardError
        nil
      end

      module BagBaseUi
        def create_base_ui
          @base_ui = DungeonCritters::Online::BookUI.base(@viewport, texts: button_texts, hide: false)
        end
      end

      module OptionsBaseUi
        def create_base_ui
          @base_ui = DungeonCritters::Online::BookUI.base(@viewport, texts: button_texts, hide: false)
        end
      end

      module TCardBaseUi
        def create_base_ui
          @base_ui = DungeonCritters::Online::BookUI.base(@viewport, texts: button_texts, hide: false)
          @mouse_button_cancel = @base_ui.ctrl.last
        end

        def create_sub_background
          @sub_background = Sprite.new(@viewport).set_bitmap(
            DungeonCritters::Online::BookUI::TCARD_PANEL, :interface
          )
        end
      end

      module PartyBaseUi
        def create_base_ui
          @base_ui = DungeonCritters::Online::BookUI.base(@viewport, texts: button_texts, hide: false)
          auto_adjust_button
        end
      end

      module SummaryBaseUi
        # Keep the engine's multi-mode control bar (14 key layouts) and only
        # replace the generic background with the book page. Rebuilding the
        # multi-mode base here caused a text/key size mismatch.
        def create_base
          super
          return unless DungeonCritters::Online::BookScreens.available?

          base = instance_variable_get(:@base_ui)
          return unless base.respond_to?(:background)

          background = base.background
          background.visible = false if background.respond_to?(:visible=)
          book = DungeonCritters::Online::BookUI.sprite(
            @viewport, 0, 0, DungeonCritters::Online::BookUI::BACKGROUND
          )
          return unless book

          book.set_z(-10)
          add_disposable(book)
          instance_variable_set(:@book_background, book)
        end
      end

      module SceneTint
        def create_graphics
          super
          DungeonCritters::Online::BookScreens.apply(self)
        end
      end

      module TCardTint
        def create_graphics
          super
          DungeonCritters::Online::BookScreens.apply(self)
          DungeonCritters::Online::BookScreens.paint_tcard(self)
          DungeonCritters::Online::BookScreens.fit_tcard_player(self)
        end
      end
    end
  end
end

if defined?(DungeonCritters::Online::BookUI)
  {
    GamePlay::Bag => [DungeonCritters::Online::BookScreens::BagBaseUi,
                      DungeonCritters::Online::BookScreens::SceneTint],
    GamePlay::Options => [DungeonCritters::Online::BookScreens::OptionsBaseUi,
                          DungeonCritters::Online::BookScreens::SceneTint],
    GamePlay::TCard => [DungeonCritters::Online::BookScreens::TCardBaseUi,
                        DungeonCritters::Online::BookScreens::TCardTint],
    GamePlay::Party_Menu => [DungeonCritters::Online::BookScreens::PartyBaseUi,
                             DungeonCritters::Online::BookScreens::SceneTint],
    GamePlay::Summary => [DungeonCritters::Online::BookScreens::SummaryBaseUi,
                          DungeonCritters::Online::BookScreens::SceneTint]
  }.each do |klass, modules|
    next unless defined?(klass)

    modules.each { |mod| klass.prepend(mod) unless klass.ancestors.include?(mod) }
  end
end
