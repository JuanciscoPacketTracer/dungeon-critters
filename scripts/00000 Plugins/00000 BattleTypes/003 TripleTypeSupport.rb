# frozen_string_literal: true

module UI
  class BattleType3Sprite < BattleType1Sprite
    def data=(pokemon)
      super
      self.visible = false if pokemon && pokemon.type3.zero?
    end

    private

    def data_source
      :type3
    end
  end
end

module DungeonCrittersBattleTypeSupport
  def create_type_sprite
    super
    add_sprite(*type3_coordinates, nil, type: UI::BattleType3Sprite)
  end

  private

  def type3_coordinates
    enemy? ? [-1, 2] : [154, 10]
  end
end

BattleUI::InfoBar.prepend(DungeonCrittersBattleTypeSupport)
