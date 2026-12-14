# frozen_string_literal: true

module DungeonCritters
  module Online
    module PauseMenu
      ICON_ROWS = {
        open_dex: 0, open_party: 1, open_bag: 2, open_tcard: 3,
        open_option: 4, open_save: 5, open_quit: 6,
        open_quests: 7, open_crafting: 8, open_leaderboard: 9,
        open_cloud_saves: 10, open_public_profile: 11
      }.freeze
      ICON_FALLBACKS = { open_leaderboard: 0, open_cloud_saves: 5, open_public_profile: 3 }.freeze
      LABELS = {
        open_quests: :menu_quests, open_crafting: :menu_crafting,
        open_leaderboard: :menu_ranking, open_cloud_saves: :menu_cloud,
        open_public_profile: :menu_profile
      }.freeze

      module Buttons
        private

        def create_icon
          if defined?(DungeonCritters::Online::BookUI)
            @icon = add_sprite(12, 0, DungeonCritters::Online::BookUI::MENU_ICONS, 2, 1, type: SpriteSheet)
          else
            @icon = add_sprite(12, 0, 'menu_icons', 2, 1, type: SpriteSheet)
          end
          @icon.nb_y = [@icon.bitmap.height / 22, 1].max
          @icon.select(0, icon_index)
          @icon.set_origin(@icon.width / 2, @icon.height / 2)
          @icon.set_position(@icon.x + @icon.ox, @icon.y + @icon.oy)
        end

        def create_background
          return super unless defined?(DungeonCritters::Online::BookUI)

          add_background(DungeonCritters::Online::BookUI::MENU_BUTTON)
        end

        def create_text
          return super unless defined?(DungeonCritters::Online::BookUI)

          theme = DungeonCritters::Online::BookUI
          text_object = nil
          with_font(theme::FONT_BODY) do
            text_object = add_text(40, 0, 0, 23, text.sub(PFM::Text::TRNAME[0], $trainer.name), 0, nil)
          end
          theme.paint(text_object, :ink)
        end

        def icon_index
          action = GamePlay::Menu::ACTION_LIST[@index]
          row = ICON_ROWS.fetch(action) { super }
          return row if row < @icon.nb_y

          ICON_FALLBACKS.fetch(action, 6).clamp(0, @icon.nb_y - 1)
        end

        def text
          key = LABELS[GamePlay::Menu::ACTION_LIST[@index]]
          key ? DungeonCritters::Online::Text.get(key) : super
        end
      end

      module GirlBagIcon
        private

        def icon_index
          2
        end
      end

      module Scene
        def update_mouse(moved)
          @buttons.each_with_index do |button, index|
            next unless button.visible && button.simple_mouse_in?

            if moved
              if @index != index
                @index = index
                update_buttons
                play_cursor_se
              end
            elsif Mouse.trigger?(:LEFT)
              @index = index
              update_buttons
              play_decision_se
              action
            end
            return false
          end
          true
        end

        def visible=(value)
          super
          @current_quest_card.visible = value if @in_save && @current_quest_card
          @book_chrome.visible = value if @book_chrome
          layout_menu_buttons if value && @buttons
        end

        private

        def create_background
          unless defined?(DungeonCritters::Online::BookUI) &&
                 defined?(DungeonCritters::Online::BookUI::PauseBackdrop)
            return super
          end

          @background = DungeonCritters::Online::BookUI::PauseBackdrop.new(@viewport)
          add_disposable(@background)
        end

        def create_graphics
          super
          create_book_chrome if defined?(DungeonCritters::Online::BookUI)
          create_current_quest_card
        end

        def create_book_chrome
          theme = DungeonCritters::Online::BookUI
          @book_chrome = UI::SpriteStack.new(@viewport)
          theme.add_text(@book_chrome, 0, 12, 320, 22, Text.get(:menu_book_title), align: 1,
                         font: theme::FONT_HEADING_SMALL, style: :heading)
          theme.decorate(@book_chrome, 90, 36)
          theme.add_text(@book_chrome, 196, 44, 112, 14, Text.get(:menu_book_contents),
                         font: theme::FONT_SMALL, style: :muted)
          theme.add_text(@book_chrome, 16, 222, 170, 14, Text.get(:menu_book_hint),
                         font: theme::FONT_SMALL, style: :muted)
          add_disposable(*@book_chrome.stack)
        end

        def create_current_quest_card
          quest_manager = if defined?($quests) && $quests
                            $quests
                          elsif defined?(PFM) && PFM.respond_to?(:game_state)
                            PFM.game_state.quests
                          end
          return unless quest_manager

          active = quest_manager.active_quests.values
          quest = active.reverse.find { |candidate| data_quest(candidate.quest_id).is_primary } || active.last
          return unless quest

          book = defined?(DungeonCritters::Online::BookUI)
          theme = book ? DungeonCritters::Online::BookUI : nil
          if book
            @current_quest_card = UI::SpriteStack.new(@viewport, 8, 62)
            theme.decorate(@current_quest_card, 0, 0, theme::QUEST_NOTE)
            title = theme.add_text(@current_quest_card, 10, 8, 148, 26,
                                   Text.get(:menu_active_quest, name: data_quest(quest.quest_id).name),
                                   font: theme::FONT_SMALL, style: :heading)
            title.multiline_text = Text.get(:menu_active_quest, name: data_quest(quest.quest_id).name) if title.respond_to?(:multiline_text=)
            objective = quest.objective_text_list.find { |entry| !entry[1] }
            objective_text = theme.add_text(@current_quest_card, 10, 38, 148, 50,
                                            objective ? objective[0] : '',
                                            font: theme::FONT_SMALL, style: :ink)
            objective_text.multiline_text = objective ? objective[0] : '' if objective_text.respond_to?(:multiline_text=)
          else
            @current_quest_card = UI::SpriteStack.new(@viewport)
            @current_quest_card.add_sprite(0, 0, 'quest/win_menu')
            @current_quest_card.add_text(10, 5, 165, 16,
                                         Text.get(:menu_active_quest, name: data_quest(quest.quest_id).name), color: 0)
            objective = quest.objective_text_list.find { |entry| !entry[1] }
            text = @current_quest_card.add_text(10, 26, 165, 16, '', color: 0)
            text.multiline_text = objective ? objective[0] : ''
          end
          add_disposable(*@current_quest_card.stack)
        end

        def init_indexes
          super
          additional = %i[open_quests open_crafting].filter_map do |action|
            index = GamePlay::Menu::ACTION_LIST.index(action)
            index if @image_indexes.delete(index)
          end
          first_online = @image_indexes.index do |index|
            %i[open_leaderboard open_cloud_saves open_public_profile open_quit].include?(GamePlay::Menu::ACTION_LIST[index])
          end || @image_indexes.length
          @image_indexes.insert(first_online, *additional)
        end

        def create_buttons
          super
          layout_menu_buttons
        end

        def update_buttons
          super
          layout_menu_buttons
        end

        def layout_menu_buttons
          top = UI::PSDKMenuButtonBase::BASIC_COORDINATE.last
          spacing = UI::PSDKMenuButtonBase::OFFSET_COORDINATE.last
          top = 58 if defined?(DungeonCritters::Online::BookUI)
          spacing = 22 if defined?(DungeonCritters::Online::BookUI)
          count = [(Graphics.height - top) / spacing, 1].max
          @menu_scroll_offset ||= 0
          @menu_scroll_offset = @index if @index < @menu_scroll_offset
          @menu_scroll_offset = @index - count + 1 if @index >= @menu_scroll_offset + count
          @menu_scroll_offset = @menu_scroll_offset.clamp(0, [@buttons.length - count, 0].max)
          @buttons.each_with_index do |button, index|
            target_y = top + (index - @menu_scroll_offset) * spacing
            button.move(0, target_y - button.y)
            button.visible = index >= @menu_scroll_offset && index < @menu_scroll_offset + count
          end
        end

        def open_quests
          GamePlay.open_quest_ui
        end

        def open_crafting
          GamePlay.open_craft_system_ui
        end
      end
    end
  end
end

if defined?(GamePlay::Menu) && defined?(UI::PSDKMenuButtonBase)
  menu = GamePlay::Menu
  menu.register_button(:open_quests) { GamePlay.respond_to?(:open_quest_ui) } unless menu::ACTION_LIST.include?(:open_quests)
  menu.register_button(:open_crafting) { GamePlay.respond_to?(:open_craft_system_ui) } unless menu::ACTION_LIST.include?(:open_crafting)
  UI::PSDKMenuButtonBase.prepend(DungeonCritters::Online::PauseMenu::Buttons)
  UI::GirlBagMenuButton.prepend(DungeonCritters::Online::PauseMenu::GirlBagIcon) if defined?(UI::GirlBagMenuButton)
  menu.prepend(DungeonCritters::Online::PauseMenu::Scene)
end
