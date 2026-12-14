# frozen_string_literal: true

# Critter Cells: crafted capture devices.
#
# This is a runtime plugin/monkey patch: it adds the new BallItem and material
# items to the Studio database without touching Data/Studio/psdk.dat, merges the
# crafting recipes into the existing crafting system, registers the conditional
# capture-rate bonuses and teaches the summary screen to show the cell icon.
#
# Text lives in Data/Text/Dialogs/190002.csv (en/es), generated from
# Data/configs/critter_cells.json by tools/generate_critter_cells.py.
require 'json'

module DungeonCritters
  module CritterCells
    TEXT_FILE = 190_002
    CATALOG = JSON.parse(File.read(File.join(Dir.pwd, 'Data', 'configs', 'critter_cells.json')))
    LEGACY_BALLS = {
      poke_ball: :rough, great_ball: :copper, ultra_ball: :iron, master_ball: :nether,
      premier_ball: :copper, heal_ball: :moss, net_ball: :moss, nest_ball: :root,
      dive_ball: :river, dusk_ball: :spirit, timer_ball: :iron, quick_ball: :starfall,
      repeat_ball: :copper, luxury_ball: :starfall, friend_ball: :root,
      lure_ball: :river, level_ball: :iron, love_ball: :spirit, moon_ball: :starfall,
      fast_ball: :starfall, heavy_ball: :iron, dream_ball: :spirit,
      beast_ball: :starfall, safari_ball: :rough, sport_ball: :rough
    }.freeze

    module_function

    def text(index)
      Object.new.send(:ext_text, TEXT_FILE, index)
    rescue StandardError
      ''
    end

    def category_name
      text(CATEGORY_TEXT_INDEX)
    end

    def cell?(db_symbol)
      cell_catalog.any? { |cell| cell['db_symbol'].to_sym == db_symbol.to_sym }
    end

    def legacy_sprite(db_symbol)
      key = LEGACY_BALLS[db_symbol.to_sym]
      key && "critter_cell_#{key}"
    end

    def legacy_icon(db_symbol)
      key = LEGACY_BALLS[db_symbol.to_sym]
      key && "cell_#{key}"
    end

    def summary_icon(pokemon)
      item = Object.new.send(:data_item, pokemon.captured_with) rescue nil
      return item.icon if item.is_a?(Studio::BallItem) && cell?(item.db_symbol)

      'cell_rough'
    end

    def cell_catalog
      CATALOG.fetch('cells')
    end

    def material_catalog
      CATALOG.fetch('materials')
    end

    def category_text_index
      CATEGORY_TEXT_INDEX
    end

    # Install the items, crafting recipes and battle hooks. Called from a
    # Graphics.on_start callback, after PSDK has loaded Data/Studio/psdk.dat.
    def install!
      return if @installed

      @installed = true
      data = Object.new.send(:__game_data)
      material_template = data[:items][:pebble] || data.dig(:items, :wooden_root) ||
                          data[:items].values.find { |item| item.is_a?(Studio::Item) && !item.is_a?(Studio::BallItem) }
      cell_template = data[:items][:poke_ball] || data[:items].values.find { |item| item.is_a?(Studio::BallItem) }
      return unless material_template && cell_template

      next_id = 1_150
      material_catalog.each_with_index do |material, index|
        next_id += 1
        add_item(data, material_template, material, next_id, index, ball: false)
      end
      cell_catalog.each_with_index do |cell, index|
        next_id += 1
        add_item(data, cell_template, cell, next_id, index, ball: true)
      end
      install_recipes!
      install_capture_hooks!
      install_summary_icon!
      recipe_count = defined?(CraftSystem::Recipes) ? CraftSystem::Recipes.data.size : 0
      cell_name = Object.new.send(:data_item, :cell_rough).name
      rough = Object.new.send(:data_item, :cell_rough)
      legacy = Object.new.send(:data_item, :poke_ball)
      categories = defined?(CraftSystem::Recipes) ? CraftSystem::Recipes.categories : []
      category_name = defined?(CraftSystem::Recipes) ? CraftSystem::Recipes.category_name(:cells) : ''
      debug_status("installed materials=#{material_catalog.size} cells=#{cell_catalog.size} next_id=#{next_id} items=#{data[:items].size} recipes=#{recipe_count} cell=#{cell_name.inspect} categories=#{categories.inspect} category=#{category_name.inspect} rough_icon=#{rough.icon.inspect} rough_sprite=#{rough.sprite_filename.inspect} legacy_icon=#{legacy.icon.inspect} legacy_sprite=#{legacy.sprite_filename.inspect}")
    rescue StandardError => error
      debug_status("error #{error.class}: #{error.message}\n#{Array(error.backtrace).first(12).join("\n")}")
      warn("DungeonCritters CritterCells: #{error.class}: #{error.message}")
    end

    def debug_status(message)
      return unless ENV['DUNGEON_CRITTERS_DEBUG'] == '1'

      File.write(File.join(Dir.pwd, 'tools', '.critter_cells_status'), message)
    rescue StandardError
      nil
    end

    def add_item(data, template, entry, id, index, ball:)
      item = template.dup
      item.instance_variable_set(:@id, id)
      item.instance_variable_set(:@db_symbol, entry['db_symbol'].to_sym)
      item.instance_variable_set(:@icon, entry['icon'])
      item.instance_variable_set(:@price, 0)
      item.instance_variable_set(:@position, 7_000 + index)
      if ball
        item.instance_variable_set(:@sprite_filename, entry['sprite'])
        item.instance_variable_set(:@catch_rate, entry['catch_rate'])
        item.instance_variable_set(:@color, Color.new(*entry['color']))
      end
      name_index = text_index(entry, :name)
      desc_index = text_index(entry, :description)
      item.define_singleton_method(:name) { DungeonCritters::CritterCells.text(name_index) }
      item.define_singleton_method(:exact_name) { name }
      item.define_singleton_method(:plural_name) { name }
      item.define_singleton_method(:description) { DungeonCritters::CritterCells.text(desc_index) }
      data[:items][entry['db_symbol'].to_sym] = item
      data[:items__id] << item unless data[:items__id].any? { |known| known.id == id }
      item
    end

    def text_index(entry, field)
      materials = material_catalog
      material_index = materials.index { |material| material.equal?(entry) }
      return material_index * 2 + (field == :name ? 0 : 1) if material_index

      cell_index = cell_catalog.index { |cell| cell.equal?(entry) }
      materials.size * 2 + cell_index * 2 + (field == :name ? 0 : 1)
    end

    def install_recipes!
      return unless defined?(CraftSystem::Recipes)

      patch = Module.new do
        def data
          base = super
          DungeonCritters::CritterCells.merge_recipes!(base)
          base
        end

        def categories
          base = super
          base.include?(:cells) ? base : base + [:cells]
        end

        def category_name(category)
          return DungeonCritters::CritterCells.category_name if category.to_sym == :cells

          super
        end
      end
      CraftSystem::Recipes.singleton_class.prepend(patch) unless CraftSystem::Recipes.singleton_class.ancestors.include?(patch)
    end

    def merge_recipes!(recipes)
      return if @recipes_merged

      @recipes_merged = true
      cell_catalog.each do |cell|
        recipe = cell['recipe']
        recipes[cell['db_symbol'].to_sym] = build_recipe(recipe, cell['db_symbol'].to_sym, 1)
      end
      CATALOG.fetch('extra_recipes', []).each do |recipe|
        recipes[recipe['key'].to_sym] = build_recipe(recipe, recipe['result'].to_sym, recipe.fetch('quantity', 1))
      end
    end

    def build_recipe(recipe, result, quantity)
      ingredients = (recipe['ingredients'] || {}).transform_keys(&:to_sym)
      condition = if recipe['unlock'] == true
                    nil
                  elsif recipe['unlock_item']
                    { type: :item, item: recipe['unlock_item'].to_sym, quantity: 1 }
                  else
                    { type: :manual, value: false }
                  end
      {
        ingredients: ingredients,
        result: result,
        quantity: quantity,
        category: :cells,
        unlock_condition: condition
      }
    end

    def install_capture_hooks!
      return unless defined?(Battle::Logic::CatchHandler)

      cell_catalog.each do |cell|
        special = cell['special']
        next unless special

        Battle::Logic::CatchHandler.add_ball_rate_calculation(cell['db_symbol'].to_sym) do |target, _ally|
          DungeonCritters::CritterCells.special_rate(cell, target)
        end
      end
    end

    def special_rate(cell, target)
      ratio = 1.0
      special = cell['special'] || {}
      types = type_symbols(target)
      wanted = Array(special['types']).map(&:to_sym)
      if wanted.any? && (types & wanted).any?
        ratio = [ratio, special['ratio'].to_f].max
      end
      if special['aquatic_ratio'] && aquatic_battle?
        ratio = [ratio, special['aquatic_ratio'].to_f].max
      end
      if special['night_cave_ratio'] && haunted_environment?
        ratio = [ratio, special['night_cave_ratio'].to_f].max
      end
      target.rareness * ratio
    rescue StandardError
      target.rareness
    end

    def type_symbols(target)
      [target.type1, target.type2, (target.respond_to?(:type3) ? target.type3 : nil)]
        .compact
        .map { |id| Object.new.send(:data_type, id).db_symbol }
        .compact
    rescue StandardError
      []
    end

    def aquatic_battle?
      return true if $game_player.respond_to?(:surfing?) && $game_player.surfing?

      $scene.respond_to?(:battle_info) && $scene.battle_info.respond_to?(:fishing) && $scene.battle_info.fishing
    rescue StandardError
      false
    end

    def haunted_environment?
      return false unless defined?($env) && $env

      $env.respond_to?(:cave?) && $env.cave? && $env.respond_to?(:night?) && $env.night?
    rescue StandardError
      false
    end

    def install_summary_icon!
      return unless defined?(UI::Summary_Top)

      patch = Module.new do
        def data=(pokemon)
          super
          @ball.set_bitmap(DungeonCritters::CritterCells.summary_icon(pokemon), :icon) if @ball
        end
      end
      UI::Summary_Top.prepend(patch) unless UI::Summary_Top.ancestors.include?(patch)
    end
  end
end

# Existing ball items keep working but now display their closest Critter Cell
# artwork (monochrome, handmade).
if defined?(Studio::BallItem)
  module DungeonCritters
    module CritterCells
      module LegacyBallArt
        def sprite_filename
          mapped = DungeonCritters::CritterCells.legacy_sprite(db_symbol)
          mapped || super
        end

        def icon
          mapped = DungeonCritters::CritterCells.legacy_icon(db_symbol)
          mapped || super
        end
      end
    end
  end
  Studio::BallItem.prepend(DungeonCritters::CritterCells::LegacyBallArt)
end

# Text indices: each catalog entry uses two rows (name, description), followed
# by the localized crafting category name.
if defined?(DungeonCritters::CritterCells)
  module DungeonCritters
    module CritterCells
      CATEGORY_TEXT_INDEX = (CATALOG['materials'].size + CATALOG['cells'].size) * 2
    end
  end
end

if defined?(Graphics) && Graphics.respond_to?(:on_start)
  Graphics.on_start { DungeonCritters::CritterCells.install! }
elsif defined?(DungeonCritters::CritterCells)
  DungeonCritters::CritterCells.install!
end
