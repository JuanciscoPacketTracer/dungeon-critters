# frozen_string_literal: true

# Runtime redirect for the standalone interface art that was recoloured into
# the old-book pixel palette by tools/bookify_ui_assets.py.
#
# The original engine assets are never overwritten: an alternative file is
# generated under graphics/interface/book/assets/<same path>. This module only
# redirects the RPG::Cache lookups used by the bag, options, load/save, party
# and summary screens, and only when the generated file exists.
module DungeonCritters
  module Online
    module BookAssets
      MAPPED_DIRECTORIES = %w[load bag options summary quest crafting].freeze
      TCARD_ALLOWED = %w[button_background].freeze
      TEAM_ALLOWED = %w[
        but_choice but_object but_party but_partyen buttons cursors
        dark1 dark2 dark3 dark4 dark5 dark6 frameen framefr item key_short
        key_shortred select_button win_txt
      ].freeze

      class << self
        def redirect(filename)
          name = filename.to_s.downcase
          return nil if name.empty? || name.start_with?('book/')

          directory, basename = name.split('/', 2)
          return nil unless basename

          if directory == 'team'
            return nil unless TEAM_ALLOWED.include?(basename)
          elsif directory == 'tcard'
            return nil unless TCARD_ALLOWED.include?(basename)
          elsif !MAPPED_DIRECTORIES.include?(directory)
            return nil
          end

          (@cache ||= {}).fetch(name) do
            target = "book/assets/#{name}"
            @cache[name] = File.exist?(File.join('graphics', 'interface', "#{target}.png")) ? target : nil
          end
        end
      end
    end

    # Prepend the cache lookup so every engine component (nested sprite stacks,
    # bars, buttons, cursors...) uses the bookified file without editing PSDK.
    module InterfaceRedirect
      def interface(filename, hue = 0)
        mapped = DungeonCritters::Online::BookAssets.redirect(filename)
        super(mapped || filename, hue)
      end
    end

    # PSDK control buttons use the :pokedex cache with the "buttons" texture.
    # Redirect only that texture so every screen gets the sewn book buttons.
    module PokedexRedirect
      def pokedex(filename, hue = 0)
        super(filename.to_s.downcase == 'buttons' ? 'book_buttons' : filename, hue)
      end
    end

    # Load/Save keeps its control handling but uses the book page background.
    module LoadBookBase
      def create_base_ui
        return super unless defined?(DungeonCritters::Online::BookUI)

        @base_ui = DungeonCritters::Online::BookUI.base(@viewport, texts: button_texts, hide: false)
      end
    end
  end
end

if defined?(RPG::Cache)
  unless RPG::Cache.singleton_class.ancestors.include?(DungeonCritters::Online::InterfaceRedirect)
    RPG::Cache.singleton_class.prepend(DungeonCritters::Online::InterfaceRedirect)
  end
  if RPG::Cache.respond_to?(:pokedex) &&
     !RPG::Cache.singleton_class.ancestors.include?(DungeonCritters::Online::PokedexRedirect)
    RPG::Cache.singleton_class.prepend(DungeonCritters::Online::PokedexRedirect)
  end
end

if defined?(RPG::Cache)
  unless RPG::Cache.singleton_class.ancestors.include?(DungeonCritters::Online::InterfaceRedirect)
    RPG::Cache.singleton_class.prepend(DungeonCritters::Online::InterfaceRedirect)
  end
end

if defined?(GamePlay::Load)
  klass = GamePlay::Load
  unless klass.ancestors.include?(DungeonCritters::Online::LoadBookBase)
    klass.prepend(DungeonCritters::Online::LoadBookBase)
  end
end
