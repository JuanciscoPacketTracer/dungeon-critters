module UI
  class Summary_Stat
    private

    def init_ability
    end
  end

  class Summary_Abilities < SpriteStack
    VISIBLE_ROWS = 3

    attr_reader :index

    def initialize(viewport)
      super(viewport, 0, 0, default_cache: :interface)
      @entries = []
      @index = 0
      @offset = 0
      push(0, 0, 'summary/stats')
      add_text(113, 20, 194, 16, "#{text_get(33, 142)}: ", color: 0)
      @rows = Array.new(VISIBLE_ROWS) do |row|
        add_text(113, 51 + row * 18, 194, 16, '', color: 0)
      end
      @empty_text = add_text(13, 50, 180, 16, text_get(22, 108), color: 2)
      @description_lines = Array.new(5) do |line|
        add_text(13, 138 + line * 16, 294, 16, '', color: 0)
      end
    end

    def data=(pokemon)
      @data = pokemon
      @entries = pokemon.get_data.abilities.uniq.map { |id| data_ability(id) }
      self.index = 0
    end

    def move_index(delta)
      self.index = @index + delta
    end

    def index=(value)
      @index = @entries.empty? ? 0 : value.to_i.clamp(0, @entries.size - 1)
      @offset = [[@index - 1, 0].max, [@entries.size - VISIBLE_ROWS, 0].max].min
      refresh
    end

    def visible=(value)
      super
      refresh if value
    end

    private

    def refresh
      @rows.each_with_index do |text, line|
        ability = @entries[@offset + line]
        text.visible = visible && !ability.nil?
        next unless ability

        selected = @offset + line == @index
        text.text = "#{selected ? '>' : ' '} #{ability.name}"
        text.load_color(selected ? 1 : 0)
      end
      @empty_text.visible = visible && @entries.empty?
      words = @entries[@index]&.descr.to_s.split(/\s+/)
      lines = []
      words.each do |word|
        if lines.empty? || (lines.last.length + word.length + 1 > 42)
          break if lines.size == @description_lines.size
          lines << word
        else
          lines[-1] += " #{word}"
        end
      end
      @description_lines.each_with_index { |line, index| line.text = lines[index] || '' }
    end
  end
end

module GamePlay
  class Summary
    module DungeonCrittersAbilitiesPage
      EXTRA_KEYS = [
        %i[A LEFT RIGHT B], %i[DOWN LEFT RIGHT B], %i[DOWN LEFT RIGHT B],
        %i[A LEFT RIGHT B], %i[DOWN LEFT RIGHT B]
      ].freeze
      EXTRA_ACTIONS = [
        %i[mouse_a mouse_left mouse_right mouse_quit],
        %i[mouse_next_ability mouse_left mouse_right mouse_quit],
        %i[mouse_next_ability mouse_left mouse_right mouse_quit],
        %i[mouse_a mouse_left mouse_right mouse_quit],
        %i[mouse_next mouse_left mouse_right mouse_quit]
      ].freeze

      private

      def create_base
        @base_ui = UI::GenericBaseMultiMode.new(@viewport, load_texts, KEYS + EXTRA_KEYS, ctrl_id_state)
        init_win_text
      end

      def load_texts
        ability = ": #{DungeonCritters::Online::Text.get(:summary_abilities)}"
        next_text, moves, stats, quit, memo, select =
          [112, 113, 114, 115, 116, 117].map { |id| ext_text(9000, id) }
        texts = super
        texts[0][1] = ability
        texts[12][2] = ability
        texts + [
          [select, stats, ability, quit],
          [select, moves, memo, quit],
          [select, moves, memo, quit],
          [select, ability, memo, quit],
          [next_text, ability, stats, quit]
        ]
      end

      def create_uis
        @uis = [
          UI::Summary_Memo.new(@viewport),
          UI::Summary_Stat.new(@viewport),
          UI::Summary_Skills.new(@viewport),
          UI::Summary_Abilities.new(@viewport)
        ]
      end

      def ui_available?(ui)
        return false unless ui

        super
      end

      def update_ctrl_state
        return super unless @index == 3

        @base_ui.mode = ctrl_id_state
      end

      def ctrl_id_state
        return 16 if @index == 3
        return 18 if @index == 0
        return 14 if @index == 2 && @mode != :skill && @skill_index < 0 && !@selecting_move

        super
      end

      def update_inputs_view
        return super unless @index == 3
        return true if update_inputs_basic(false)

        @uis[3].move_index(-1) if Input.repeat?(:UP)
        @uis[3].move_index(1) if Input.repeat?(:DOWN)
        true
      end

      def update_mouse_move_button
        super unless @index == 3
      end

      def update_mouse_ctrl
        actions = ACTIONS + EXTRA_ACTIONS
        update_mouse_ctrl_buttons(@base_ui.ctrl, actions[ctrl_id_state], @mode == :skill)
      end

      def mouse_next_ability
        @uis[3].move_index(1)
      end

      def mouse_left
        move_summary_page(-1)
      end

      def mouse_right
        move_summary_page(1)
      end

      def move_summary_page(direction)
        return if @mode == :skill || @pokemon.egg?

        play_decision_se
        begin
          @index = (@index + direction) % (LAST_STATE + 1)
        end until ui_available?(@uis[@index])
        update_ui_visibility
      end
    end

    prepend DungeonCrittersAbilitiesPage
  end
end
