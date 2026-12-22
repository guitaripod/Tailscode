#include "shelf.h"

#pragma clang diagnostic ignored "-Wc23-extensions"

static const _Alignas(16) uint8_t effects__arrow_land_ogg[] = {
#embed "effects/arrow-land.ogg"
};
static const _Alignas(16) uint8_t effects__arrow_loose_ogg[] = {
#embed "effects/arrow-loose.ogg"
};
static const _Alignas(16) uint8_t effects__block_ogg[] = {
#embed "effects/block.ogg"
};
static const _Alignas(16) uint8_t effects__bomb_beep_ogg[] = {
#embed "effects/bomb-beep.ogg"
};
static const _Alignas(16) uint8_t effects__bomb_blast_ogg[] = {
#embed "effects/bomb-blast.ogg"
};
static const _Alignas(16) uint8_t effects__bomb_defused_ogg[] = {
#embed "effects/bomb-defused.ogg"
};
static const _Alignas(16) uint8_t effects__bomb_plant_ogg[] = {
#embed "effects/bomb-plant.ogg"
};
static const _Alignas(16) uint8_t effects__boss_charge_ogg[] = {
#embed "effects/boss-charge.ogg"
};
static const _Alignas(16) uint8_t effects__boss_death_ogg[] = {
#embed "effects/boss-death.ogg"
};
static const _Alignas(16) uint8_t effects__buff_ogg[] = {
#embed "effects/buff.ogg"
};
static const _Alignas(16) uint8_t effects__cast_dark_ogg[] = {
#embed "effects/cast-dark.ogg"
};
static const _Alignas(16) uint8_t effects__cast_fire_ogg[] = {
#embed "effects/cast-fire.ogg"
};
static const _Alignas(16) uint8_t effects__cast_ice_ogg[] = {
#embed "effects/cast-ice.ogg"
};
static const _Alignas(16) uint8_t effects__cast_light_ogg[] = {
#embed "effects/cast-light.ogg"
};
static const _Alignas(16) uint8_t effects__cast_thunder_ogg[] = {
#embed "effects/cast-thunder.ogg"
};
static const _Alignas(16) uint8_t effects__cast_wind_ogg[] = {
#embed "effects/cast-wind.ogg"
};
static const _Alignas(16) uint8_t effects__freeze_ogg[] = {
#embed "effects/freeze.ogg"
};
static const _Alignas(16) uint8_t effects__heal_ogg[] = {
#embed "effects/heal.ogg"
};
static const _Alignas(16) uint8_t effects__hit_critical_ogg[] = {
#embed "effects/hit-critical.ogg"
};
static const _Alignas(16) uint8_t effects__hit_heavy_ogg[] = {
#embed "effects/hit-heavy.ogg"
};
static const _Alignas(16) uint8_t effects__hit_light_ogg[] = {
#embed "effects/hit-light.ogg"
};
static const _Alignas(16) uint8_t effects__impact_dark_ogg[] = {
#embed "effects/impact-dark.ogg"
};
static const _Alignas(16) uint8_t effects__impact_fire_ogg[] = {
#embed "effects/impact-fire.ogg"
};
static const _Alignas(16) uint8_t effects__impact_ice_ogg[] = {
#embed "effects/impact-ice.ogg"
};
static const _Alignas(16) uint8_t effects__impact_light_ogg[] = {
#embed "effects/impact-light.ogg"
};
static const _Alignas(16) uint8_t effects__impact_thunder_ogg[] = {
#embed "effects/impact-thunder.ogg"
};
static const _Alignas(16) uint8_t effects__impact_wind_ogg[] = {
#embed "effects/impact-wind.ogg"
};
static const _Alignas(16) uint8_t effects__limit_charge_ogg[] = {
#embed "effects/limit-charge.ogg"
};
static const _Alignas(16) uint8_t effects__limit_release_ogg[] = {
#embed "effects/limit-release.ogg"
};
static const _Alignas(16) uint8_t effects__phase_change_ogg[] = {
#embed "effects/phase-change.ogg"
};
static const _Alignas(16) uint8_t effects__portal_ogg[] = {
#embed "effects/portal.ogg"
};
static const _Alignas(16) uint8_t effects__rally_good_ogg[] = {
#embed "effects/rally-good.ogg"
};
static const _Alignas(16) uint8_t effects__rally_miss_ogg[] = {
#embed "effects/rally-miss.ogg"
};
static const _Alignas(16) uint8_t effects__rally_perfect_ogg[] = {
#embed "effects/rally-perfect.ogg"
};
static const _Alignas(16) uint8_t effects__roar_demon_ogg[] = {
#embed "effects/roar-demon.ogg"
};
static const _Alignas(16) uint8_t effects__roar_dragon_ogg[] = {
#embed "effects/roar-dragon.ogg"
};
static const _Alignas(16) uint8_t effects__roar_duck_ogg[] = {
#embed "effects/roar-duck.ogg"
};
static const _Alignas(16) uint8_t effects__roar_knight_ogg[] = {
#embed "effects/roar-knight.ogg"
};
static const _Alignas(16) uint8_t effects__roar_machine_ogg[] = {
#embed "effects/roar-machine.ogg"
};
static const _Alignas(16) uint8_t effects__roar_ogre_ogg[] = {
#embed "effects/roar-ogre.ogg"
};
static const _Alignas(16) uint8_t effects__roar_porcelain_ogg[] = {
#embed "effects/roar-porcelain.ogg"
};
static const _Alignas(16) uint8_t effects__roar_serpent_ogg[] = {
#embed "effects/roar-serpent.ogg"
};
static const _Alignas(16) uint8_t effects__roar_slime_ogg[] = {
#embed "effects/roar-slime.ogg"
};
static const _Alignas(16) uint8_t effects__roar_sorcerer_ogg[] = {
#embed "effects/roar-sorcerer.ogg"
};
static const _Alignas(16) uint8_t effects__roar_stone_ogg[] = {
#embed "effects/roar-stone.ogg"
};
static const _Alignas(16) uint8_t effects__roar_straw_ogg[] = {
#embed "effects/roar-straw.ogg"
};
static const _Alignas(16) uint8_t effects__roar_titan_ogg[] = {
#embed "effects/roar-titan.ogg"
};
static const _Alignas(16) uint8_t effects__shatter_ogg[] = {
#embed "effects/shatter.ogg"
};
static const _Alignas(16) uint8_t effects__slam_demon_ogg[] = {
#embed "effects/slam-demon.ogg"
};
static const _Alignas(16) uint8_t effects__slam_dragon_ogg[] = {
#embed "effects/slam-dragon.ogg"
};
static const _Alignas(16) uint8_t effects__slam_duck_ogg[] = {
#embed "effects/slam-duck.ogg"
};
static const _Alignas(16) uint8_t effects__slam_knight_ogg[] = {
#embed "effects/slam-knight.ogg"
};
static const _Alignas(16) uint8_t effects__slam_machine_ogg[] = {
#embed "effects/slam-machine.ogg"
};
static const _Alignas(16) uint8_t effects__slam_ogre_ogg[] = {
#embed "effects/slam-ogre.ogg"
};
static const _Alignas(16) uint8_t effects__slam_porcelain_ogg[] = {
#embed "effects/slam-porcelain.ogg"
};
static const _Alignas(16) uint8_t effects__slam_serpent_ogg[] = {
#embed "effects/slam-serpent.ogg"
};
static const _Alignas(16) uint8_t effects__slam_slime_ogg[] = {
#embed "effects/slam-slime.ogg"
};
static const _Alignas(16) uint8_t effects__slam_sorcerer_ogg[] = {
#embed "effects/slam-sorcerer.ogg"
};
static const _Alignas(16) uint8_t effects__slam_stone_ogg[] = {
#embed "effects/slam-stone.ogg"
};
static const _Alignas(16) uint8_t effects__slam_straw_ogg[] = {
#embed "effects/slam-straw.ogg"
};
static const _Alignas(16) uint8_t effects__slam_titan_ogg[] = {
#embed "effects/slam-titan.ogg"
};
static const _Alignas(16) uint8_t effects__stagger_break_ogg[] = {
#embed "effects/stagger-break.ogg"
};
static const _Alignas(16) uint8_t effects__step_demon_ogg[] = {
#embed "effects/step-demon.ogg"
};
static const _Alignas(16) uint8_t effects__step_dragon_ogg[] = {
#embed "effects/step-dragon.ogg"
};
static const _Alignas(16) uint8_t effects__step_duck_ogg[] = {
#embed "effects/step-duck.ogg"
};
static const _Alignas(16) uint8_t effects__step_knight_ogg[] = {
#embed "effects/step-knight.ogg"
};
static const _Alignas(16) uint8_t effects__step_machine_ogg[] = {
#embed "effects/step-machine.ogg"
};
static const _Alignas(16) uint8_t effects__step_ogre_ogg[] = {
#embed "effects/step-ogre.ogg"
};
static const _Alignas(16) uint8_t effects__step_porcelain_ogg[] = {
#embed "effects/step-porcelain.ogg"
};
static const _Alignas(16) uint8_t effects__step_serpent_ogg[] = {
#embed "effects/step-serpent.ogg"
};
static const _Alignas(16) uint8_t effects__step_slime_ogg[] = {
#embed "effects/step-slime.ogg"
};
static const _Alignas(16) uint8_t effects__step_sorcerer_ogg[] = {
#embed "effects/step-sorcerer.ogg"
};
static const _Alignas(16) uint8_t effects__step_stone_ogg[] = {
#embed "effects/step-stone.ogg"
};
static const _Alignas(16) uint8_t effects__step_straw_ogg[] = {
#embed "effects/step-straw.ogg"
};
static const _Alignas(16) uint8_t effects__step_titan_ogg[] = {
#embed "effects/step-titan.ogg"
};
static const _Alignas(16) uint8_t effects__summon_ogg[] = {
#embed "effects/summon.ogg"
};
static const _Alignas(16) uint8_t effects__swing_heavy_ogg[] = {
#embed "effects/swing-heavy.ogg"
};
static const _Alignas(16) uint8_t effects__swing_light_ogg[] = {
#embed "effects/swing-light.ogg"
};
static const _Alignas(16) uint8_t effects__ui_accept_ogg[] = {
#embed "effects/ui-accept.ogg"
};
static const _Alignas(16) uint8_t effects__ui_back_ogg[] = {
#embed "effects/ui-back.ogg"
};
static const _Alignas(16) uint8_t effects__ui_move_ogg[] = {
#embed "effects/ui-move.ogg"
};
static const _Alignas(16) uint8_t effects__volley_ogg[] = {
#embed "effects/volley.ogg"
};

static const TSRaidFile files[] = {
    {"effects/arrow-land.ogg", effects__arrow_land_ogg, sizeof effects__arrow_land_ogg},
    {"effects/arrow-loose.ogg", effects__arrow_loose_ogg, sizeof effects__arrow_loose_ogg},
    {"effects/block.ogg", effects__block_ogg, sizeof effects__block_ogg},
    {"effects/bomb-beep.ogg", effects__bomb_beep_ogg, sizeof effects__bomb_beep_ogg},
    {"effects/bomb-blast.ogg", effects__bomb_blast_ogg, sizeof effects__bomb_blast_ogg},
    {"effects/bomb-defused.ogg", effects__bomb_defused_ogg, sizeof effects__bomb_defused_ogg},
    {"effects/bomb-plant.ogg", effects__bomb_plant_ogg, sizeof effects__bomb_plant_ogg},
    {"effects/boss-charge.ogg", effects__boss_charge_ogg, sizeof effects__boss_charge_ogg},
    {"effects/boss-death.ogg", effects__boss_death_ogg, sizeof effects__boss_death_ogg},
    {"effects/buff.ogg", effects__buff_ogg, sizeof effects__buff_ogg},
    {"effects/cast-dark.ogg", effects__cast_dark_ogg, sizeof effects__cast_dark_ogg},
    {"effects/cast-fire.ogg", effects__cast_fire_ogg, sizeof effects__cast_fire_ogg},
    {"effects/cast-ice.ogg", effects__cast_ice_ogg, sizeof effects__cast_ice_ogg},
    {"effects/cast-light.ogg", effects__cast_light_ogg, sizeof effects__cast_light_ogg},
    {"effects/cast-thunder.ogg", effects__cast_thunder_ogg, sizeof effects__cast_thunder_ogg},
    {"effects/cast-wind.ogg", effects__cast_wind_ogg, sizeof effects__cast_wind_ogg},
    {"effects/freeze.ogg", effects__freeze_ogg, sizeof effects__freeze_ogg},
    {"effects/heal.ogg", effects__heal_ogg, sizeof effects__heal_ogg},
    {"effects/hit-critical.ogg", effects__hit_critical_ogg, sizeof effects__hit_critical_ogg},
    {"effects/hit-heavy.ogg", effects__hit_heavy_ogg, sizeof effects__hit_heavy_ogg},
    {"effects/hit-light.ogg", effects__hit_light_ogg, sizeof effects__hit_light_ogg},
    {"effects/impact-dark.ogg", effects__impact_dark_ogg, sizeof effects__impact_dark_ogg},
    {"effects/impact-fire.ogg", effects__impact_fire_ogg, sizeof effects__impact_fire_ogg},
    {"effects/impact-ice.ogg", effects__impact_ice_ogg, sizeof effects__impact_ice_ogg},
    {"effects/impact-light.ogg", effects__impact_light_ogg, sizeof effects__impact_light_ogg},
    {"effects/impact-thunder.ogg", effects__impact_thunder_ogg, sizeof effects__impact_thunder_ogg},
    {"effects/impact-wind.ogg", effects__impact_wind_ogg, sizeof effects__impact_wind_ogg},
    {"effects/limit-charge.ogg", effects__limit_charge_ogg, sizeof effects__limit_charge_ogg},
    {"effects/limit-release.ogg", effects__limit_release_ogg, sizeof effects__limit_release_ogg},
    {"effects/phase-change.ogg", effects__phase_change_ogg, sizeof effects__phase_change_ogg},
    {"effects/portal.ogg", effects__portal_ogg, sizeof effects__portal_ogg},
    {"effects/rally-good.ogg", effects__rally_good_ogg, sizeof effects__rally_good_ogg},
    {"effects/rally-miss.ogg", effects__rally_miss_ogg, sizeof effects__rally_miss_ogg},
    {"effects/rally-perfect.ogg", effects__rally_perfect_ogg, sizeof effects__rally_perfect_ogg},
    {"effects/roar-demon.ogg", effects__roar_demon_ogg, sizeof effects__roar_demon_ogg},
    {"effects/roar-dragon.ogg", effects__roar_dragon_ogg, sizeof effects__roar_dragon_ogg},
    {"effects/roar-duck.ogg", effects__roar_duck_ogg, sizeof effects__roar_duck_ogg},
    {"effects/roar-knight.ogg", effects__roar_knight_ogg, sizeof effects__roar_knight_ogg},
    {"effects/roar-machine.ogg", effects__roar_machine_ogg, sizeof effects__roar_machine_ogg},
    {"effects/roar-ogre.ogg", effects__roar_ogre_ogg, sizeof effects__roar_ogre_ogg},
    {"effects/roar-porcelain.ogg", effects__roar_porcelain_ogg, sizeof effects__roar_porcelain_ogg},
    {"effects/roar-serpent.ogg", effects__roar_serpent_ogg, sizeof effects__roar_serpent_ogg},
    {"effects/roar-slime.ogg", effects__roar_slime_ogg, sizeof effects__roar_slime_ogg},
    {"effects/roar-sorcerer.ogg", effects__roar_sorcerer_ogg, sizeof effects__roar_sorcerer_ogg},
    {"effects/roar-stone.ogg", effects__roar_stone_ogg, sizeof effects__roar_stone_ogg},
    {"effects/roar-straw.ogg", effects__roar_straw_ogg, sizeof effects__roar_straw_ogg},
    {"effects/roar-titan.ogg", effects__roar_titan_ogg, sizeof effects__roar_titan_ogg},
    {"effects/shatter.ogg", effects__shatter_ogg, sizeof effects__shatter_ogg},
    {"effects/slam-demon.ogg", effects__slam_demon_ogg, sizeof effects__slam_demon_ogg},
    {"effects/slam-dragon.ogg", effects__slam_dragon_ogg, sizeof effects__slam_dragon_ogg},
    {"effects/slam-duck.ogg", effects__slam_duck_ogg, sizeof effects__slam_duck_ogg},
    {"effects/slam-knight.ogg", effects__slam_knight_ogg, sizeof effects__slam_knight_ogg},
    {"effects/slam-machine.ogg", effects__slam_machine_ogg, sizeof effects__slam_machine_ogg},
    {"effects/slam-ogre.ogg", effects__slam_ogre_ogg, sizeof effects__slam_ogre_ogg},
    {"effects/slam-porcelain.ogg", effects__slam_porcelain_ogg, sizeof effects__slam_porcelain_ogg},
    {"effects/slam-serpent.ogg", effects__slam_serpent_ogg, sizeof effects__slam_serpent_ogg},
    {"effects/slam-slime.ogg", effects__slam_slime_ogg, sizeof effects__slam_slime_ogg},
    {"effects/slam-sorcerer.ogg", effects__slam_sorcerer_ogg, sizeof effects__slam_sorcerer_ogg},
    {"effects/slam-stone.ogg", effects__slam_stone_ogg, sizeof effects__slam_stone_ogg},
    {"effects/slam-straw.ogg", effects__slam_straw_ogg, sizeof effects__slam_straw_ogg},
    {"effects/slam-titan.ogg", effects__slam_titan_ogg, sizeof effects__slam_titan_ogg},
    {"effects/stagger-break.ogg", effects__stagger_break_ogg, sizeof effects__stagger_break_ogg},
    {"effects/step-demon.ogg", effects__step_demon_ogg, sizeof effects__step_demon_ogg},
    {"effects/step-dragon.ogg", effects__step_dragon_ogg, sizeof effects__step_dragon_ogg},
    {"effects/step-duck.ogg", effects__step_duck_ogg, sizeof effects__step_duck_ogg},
    {"effects/step-knight.ogg", effects__step_knight_ogg, sizeof effects__step_knight_ogg},
    {"effects/step-machine.ogg", effects__step_machine_ogg, sizeof effects__step_machine_ogg},
    {"effects/step-ogre.ogg", effects__step_ogre_ogg, sizeof effects__step_ogre_ogg},
    {"effects/step-porcelain.ogg", effects__step_porcelain_ogg, sizeof effects__step_porcelain_ogg},
    {"effects/step-serpent.ogg", effects__step_serpent_ogg, sizeof effects__step_serpent_ogg},
    {"effects/step-slime.ogg", effects__step_slime_ogg, sizeof effects__step_slime_ogg},
    {"effects/step-sorcerer.ogg", effects__step_sorcerer_ogg, sizeof effects__step_sorcerer_ogg},
    {"effects/step-stone.ogg", effects__step_stone_ogg, sizeof effects__step_stone_ogg},
    {"effects/step-straw.ogg", effects__step_straw_ogg, sizeof effects__step_straw_ogg},
    {"effects/step-titan.ogg", effects__step_titan_ogg, sizeof effects__step_titan_ogg},
    {"effects/summon.ogg", effects__summon_ogg, sizeof effects__summon_ogg},
    {"effects/swing-heavy.ogg", effects__swing_heavy_ogg, sizeof effects__swing_heavy_ogg},
    {"effects/swing-light.ogg", effects__swing_light_ogg, sizeof effects__swing_light_ogg},
    {"effects/ui-accept.ogg", effects__ui_accept_ogg, sizeof effects__ui_accept_ogg},
    {"effects/ui-back.ogg", effects__ui_back_ogg, sizeof effects__ui_back_ogg},
    {"effects/ui-move.ogg", effects__ui_move_ogg, sizeof effects__ui_move_ogg},
    {"effects/volley.ogg", effects__volley_ogg, sizeof effects__volley_ogg},
};

const TSRaidShelf ts_raid_effects = {files, sizeof files / sizeof *files};
