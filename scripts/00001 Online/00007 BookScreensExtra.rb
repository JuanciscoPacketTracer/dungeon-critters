# frozen_string_literal: true

# Extra book-styled screens and polish:
# - sewn control buttons for every PSDK screen (via BookAssets pokedex redirect)
# - smooth fade in/out for the pause menu
# - readable options description
# - old notebook quest menu background
# - old crafting-bench crafting menu background
if defined?(DungeonCritters::Online::BookUI)
  module DungeonCritters
    module Online
      module BookScreensExtra
        class NotebookBase < BookUI::Base
          private

          def background_filename
            'book/notebook_page'
          end
        end

        class BenchBase < BookUI::Base
          private

          def background_filename
            'book/crafting_bench'
          end
        end

        if defined?(UI::GenericBaseMultiMode)
          class BenchMultiBase < UI::GenericBaseMultiMode
            private

            def background_filename
              'book/crafting_bench'
            end

            def create_background_animation; end
          end
        end

        # Options description: keep PSDK's layout but use the book palette so
        # the white description text stays readable on the leather panel.
        module OptionsDescriptionStyle
          def create_sprites
            super
            return unless defined?(DungeonCritters::Online::BookUI)

            theme = DungeonCritters::Online::BookUI
            { @name => :gold, @descr => :light }.each do |text, style|
              next unless text

              theme.paint(text, style)
              text.load_color(theme::COLOR_IDS.fetch(style)) if text.respond_to?(:load_color)
            end
          rescue StandardError
            nil
          end
        end

        # Quest UI: old notebook page behind PSDK's quest frames.
        module QuestBaseUi
          def create_base_ui
            @base_ui = DungeonCritters::Online::BookScreensExtra::NotebookBase.new(
              @viewport, button_texts, nil, false
            )
          end
        end

        # Crafting UI: old wooden bench behind the crafting composition.
        module CraftBaseUi
          def create_base_ui
            texts = button_texts
            @base_ui = DungeonCritters::Online::BookScreensExtra::BenchMultiBase.new(
              @viewport, texts, [UI::GenericBase::DEFAULT_KEYS] * texts.size
            )
            @base_ui.ctrl
          end
        end

        # Smooth pause menu transition: a full-screen black curtain fades out
        # on open and fades to black before the scene closes.
        module PauseCurtain
          CURTAIN_OPEN_STEP = 20
          CURTAIN_CLOSE_STEP = 24

          def create_graphics
            super
            create_book_curtain
          end

          def update_graphics
            super
            update_book_curtain
          end

          def update_quitting_animation
            return super unless @book_curtain

            unless @book_quitting_done
              @animation ||= create_quitting_animation
              @animation.update
              if @animation.done?
                @book_quitting_done = true
                @animation = nil
              end
            end
            @book_curtain_phase = :out if @book_curtain
          end

          private

          def create_book_curtain
            return if @book_curtain || !defined?(Sprite)

            @book_curtain = Sprite.new(@viewport)
            @book_curtain.set_bitmap('book/fade', :interface)
            @book_curtain.set_z(10_000)
            @book_curtain.opacity = defined?(DungeonCritters::Online::BookUI) ? 255 : 0
            @book_curtain_phase = :in
            add_disposable(@book_curtain)
          rescue StandardError
            @book_curtain = nil
          end

          def update_book_curtain
            return unless @book_curtain

            case @book_curtain_phase
            when :in
              @book_curtain.opacity = [@book_curtain.opacity - CURTAIN_OPEN_STEP, 0].max
              @book_curtain_phase = nil if @book_curtain.opacity <= 0
            when :out
              @book_curtain.opacity = [@book_curtain.opacity + CURTAIN_CLOSE_STEP, 255].min
              if @book_curtain.opacity >= 255
                @book_curtain_phase = nil
                @running = false
              end
            end
          end
        end
      end
    end
  end

  if defined?(UI::Options::Description)
    UI::Options::Description.prepend(DungeonCritters::Online::BookScreensExtra::OptionsDescriptionStyle)
  end
  if defined?(GamePlay::QuestUI)
    GamePlay::QuestUI.prepend(DungeonCritters::Online::BookScreensExtra::QuestBaseUi)
  end
  if defined?(GamePlay::CraftSystemUI)
    GamePlay::CraftSystemUI.prepend(DungeonCritters::Online::BookScreensExtra::CraftBaseUi)
  end
  if defined?(GamePlay::Menu)
    GamePlay::Menu.prepend(DungeonCritters::Online::BookScreensExtra::PauseCurtain)
  end
end
