#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <clientprefs>
#include <tf2>
#include <tf2_stocks>
#include <tf2utils>
#include <tf2attributes>
#include <dhooks>
#include <morecolors>
#include <math>

#undef REQUIRE_EXTENSIONS
#tryinclude <sourcescramble>
#define REQUIRE_EXTENSIONS

#if defined __sourcescramble_ext_included
#define MEMORY_PATCHES
#if defined NO_MEMPATCHES && defined MEMORY_PATCHES
#undef MEMORY_PATCHES
#endif
#endif

#pragma semicolon 1
#pragma newdecls required

#define PLUGIN_NAME "TF2 Weapon Reverts Extended"
#define PLUGIN_DESC "Reverts nerfed weapons back to their glory days"
#define PLUGIN_AUTHOR "Bakugo, NotnHeavy, random, huutti, VerdiusArcana, MindfulProtons, EricZhang456"

#define PLUGIN_VERSION_NUM "2.0.6"
#if defined MEMORY_PATCHES
#define PLUGIN_VERSION PLUGIN_VERSION_NUM
#else
#define PLUGIN_VERSION PLUGIN_VERSION_NUM ... "-patchless"
#endif

//#define GIT_COMMIT

#if defined GIT_COMMIT
#define PLUGIN_VERSION_GIT PLUGIN_VERSION ... "%GIT_COMMIT%"
#endif

#define PLUGIN_URL "https://castaway.tf"

public Plugin myinfo = {
	name = PLUGIN_NAME,
	description = PLUGIN_DESC,
	author = PLUGIN_AUTHOR,
#if defined GIT_COMMIT
	version = PLUGIN_VERSION_GIT,
#else
	version = PLUGIN_VERSION,
#endif
	url = PLUGIN_URL
};

#define MAX_NETWORKED_ENTITIES 2048
#define MAX_VARIANTS 3 // not including base version, increase as needed
#define STUNFLAG_RESIST_DAMAGE (1 << 9) // No such flag exists in the game, used here for 2009 Sandman
#define SQUARED(%1) ((%1) * (%1))

enum
{
	BAZAAR_LOSE = -1,
	BAZAAR_IDLE = 0,
	BAZAAR_GAIN
}

int resistance_mapping[] =
{
	DMG_BULLET | DMG_BUCKSHOT,
	DMG_BLAST,
	DMG_IGNITE | DMG_BURN
};

// flags for item definitions
#define CLASSFLAG_SCOUT		(1 << 0)
#define CLASSFLAG_SNIPER	(1 << 1)
#define CLASSFLAG_SOLDIER	(1 << 2)
#define CLASSFLAG_DEMOMAN	(1 << 3)
#define CLASSFLAG_MEDIC		(1 << 4)
#define CLASSFLAG_HEAVY		(1 << 5)
#define CLASSFLAG_PYRO		(1 << 6)
#define CLASSFLAG_SPY		(1 << 7)
#define CLASSFLAG_ENGINEER	(1 << 8)

#define ITEMFLAG_DISABLED	(1 << 9) // Disabled by default
#define ITEMFLAG_MEMPATCH	(1 << 10) // Uses memory patches

// game code defs
#define EF_NODRAW 0x20
#define FSOLID_USE_TRIGGER_BOUNDS 0x80
#define DMG_MELEE DMG_BLAST_SURFACE
#define DMG_DONT_COUNT_DAMAGE_TOWARDS_CRIT_RATE DMG_DISSOLVE
#define TF_DEATH_FEIGN_DEATH 0x20
#define TF_FLAGTYPE_PLAYER_DESTRUCTION 6
#define SHIELD_NORMAL_VALUE 0.33
#define LOADOUT_POSITION_SECONDARY 1
#define SENTRYGUN_ADD_SHELLS 40
#define SENTRYGUN_MAX_SHELLS_1 150
#define TF_WEAPON_SNIPERRIFLE_CHARGE_PER_SEC 50.0
#define TF_WEAPON_SNIPERRIFLE_DAMAGE_MAX 150.0
#define FLIGHT_TIME_TO_MAX_STUN_OLD	1.0
#define FLIGHT_TIME_TO_MAX_STUN_NEW	0.8
#define TF_CANNONBALL_FORCE_SCALE 80.0
#define TF_CANNONBALL_FORCE_UPWARD 300.0
#define GR_STATE_PREROUND 3
#define GR_STATE_TEAM_WIN 5
#define SOLID_BSP 1 // brush model
#define FSOLID_NOT_SOLID 0x0004
#define TFCOLLISION_GROUP_RESPAWNROOMS 25 // only collides with players
#define JUMP_SPEED 268.3281572999747

enum
{
	SHIELD_NONE = 0,
	SHIELD_NORMAL,	// 33% damage taken, no tracking
	SHIELD_MAX,		// 10% damage taken, tracking
};

TFCond debuffs[] =
{
	TFCond_OnFire,
	TFCond_Jarated,
	TFCond_Bleeding,
	TFCond_Milked,
	TFCond_Gas
};

enum
{
	EUREKA_FIRST_TARGET = 0,
	EUREKA_TELEPORT_HOME = 0,
	EUREKA_TELEPORT_TELEPORTER_EXIT,
	EUREKA_LAST_TARGET = EUREKA_TELEPORT_TELEPORTER_EXIT,
	EUREKA_NUM_TARGETS
};

enum
{
	kAmmoSource_Pickup,					// this came from either a box of ammo or a player's dropped weapon
	kAmmoSource_Resupply,				// resupply cabinet and/or full respawn
	kAmmoSource_DispenserOrCart,		// the player is standing next to an engineer's dispenser or pushing the cart in a payload game
	kAmmoSource_ResourceMeter			// it regenerated after a cooldown
};

enum
{
	TF_AMMO_DUMMY = 0,	// Dummy index to make the CAmmoDef indices correct for the other ammo types.
	TF_AMMO_PRIMARY,
	TF_AMMO_SECONDARY,
	TF_AMMO_METAL,
	TF_AMMO_GRENADES1,
	TF_AMMO_GRENADES2,
	TF_AMMO_GRENADES3,	// Utility Slot Grenades
	TF_AMMO_COUNT,
};

enum
{
	LUNCHBOX_STANDARD = 0,		// Careful, can be the Scout BONK drink, or the Heavy sandvich.
	LUNCHBOX_CHOCOLATE_BAR,
	LUNCHBOX_ADDS_MINICRITS,
	LUNCHBOX_STANDARD_ROBO,
	LUNCHBOX_STANDARD_FESTIVE,
	LUNCHBOX_ADDS_AMMO,
	LUNCHBOX_BANANA,
	LUNCHBOX_FISHCAKE,
};

enum
{
	MELEE_NOCRIT = 0,
	MELEE_MINICRIT = 1,
	MELEE_CRIT = 2,
};

enum
{
	SHOVEL_STANDARD = 0,
	SHOVEL_DAMAGE_BOOST,
	SHOVEL_SPEED_BOOST,
};

enum
{
	TF_GL_MODE_REGULAR = 0,
	TF_GL_MODE_REMOTE_DETONATE,
	TF_GL_MODE_REMOTE_DETONATE_PRACTICE,
	TF_GL_MODE_CANNONBALL,
};

enum
{
	PATTACH_ABSORIGIN = 0,			// Create at absorigin, but don't follow
	PATTACH_ABSORIGIN_FOLLOW,		// Create at absorigin, and update to follow the entity
	PATTACH_CUSTOMORIGIN,			// Create at a custom origin, but don't follow
	PATTACH_POINT,					// Create on attachment point, but don't follow
	PATTACH_POINT_FOLLOW,			// Create on attachment point, and update to follow the entity

	PATTACH_WORLDORIGIN,			// Used for control points that don't attach to an entity

	PATTACH_ROOTBONE_FOLLOW,		// Create at the root bone of the entity, and update to follow

	MAX_PATTACH_TYPES,
};

enum
{
	MEDIGUN_STANDARD = 0,
	MEDIGUN_UBER,
	MEDIGUN_QUICKFIX,
	MEDIGUN_RESIST,
};

enum OperatingSystem
{
	LINUX = 0,
	WINDOWS,
	MAC,
	LINUX64,
	WINDOWS64,
	MAC64
}

char class_names[][] = {
	"SCOUT",
	"SNIPER",
	"SOLDIER",
	"DEMOMAN",
	"MEDIC",
	"HEAVY",
	"PYRO",
	"SPY",
	"ENGINEER"
};

enum struct Item {
	char key[64];
	int flags;
	int num_variants;
	ConVar cvar;
}

enum struct Player {
	//int respawn; // frame to force a respawn after
	bool received_help_notice;

	// gameplay vars
	int headshot_frame;
	int projectile_touch_frame;
	int projectile_touch_entity;
	int beggars_ammo;
	int sleeper_piss_frame;
	float sleeper_piss_duration;
	bool sleeper_piss_explode;
	float medic_amputator_current_uber;
	float cleaver_regen_time;
	int scout_airdash_value;
	int scout_airdash_count;
	float backstab_time;
	int old_health;
	bool is_under_hype;
	int charge_tick;
	int fall_damage_frame;
	bool holding_jump;
	bool holding_attack2;
	int drain_victim;
	float drain_time;
	float rage_meter;
	int mmmph_use_frame;
	float weapon_switch_time;
	bool deny_metal_collection;
	int bazaar_shot;
	int stun_frame;
	int stun_inflictor;
	int fireproof_frame;
	int cannonball_frame;
	int old_metal;
	int zatoichi_frame;
	int powerjack_frame;
	int feign_frame;
	int no_effect_stun_frame;
	int circuit_collected_entcount;
	int minisentry_hit_frame;
	float sniper_quickscope_fov_time;
	bool sniper_quickscope_modified;
	int dalokohs_frame;
	bool fan_jump_used;
}

enum struct Entity {
	float spawn_time;
	int old_shield;
	float minisentry_health;
	int patient;
	bool has_run_post;
	float prev_charge;
	bool bolt_heal;
}

ConVar cvar_enable;
ConVar cvar_show_moonshot;
ConVar cvar_old_falldmg_sfx;
ConVar cvar_no_reverts_info_by_default;
ConVar cvar_sticky_taunt_detonate;
ConVar cvar_pre_toughbreak_switch;
ConVar cvar_enable_shortstop_shove;
ConVar cvar_weapon_cache_delay;
ConVar cvar_bison_damage_formula;
ConVar cvar_pomson_damage_formula;

ConVar cvar_ref_sv_proj_stunball_damage;
ConVar cvar_ref_tf_airblast_cray;
ConVar cvar_ref_tf_damage_range;
ConVar cvar_ref_tf_damageforcescale_other;
ConVar cvar_ref_tf_double_donk_window;
ConVar cvar_ref_tf_dropped_weapon_lifetime;
ConVar cvar_ref_tf_feign_death_activate_damage_scale;
ConVar cvar_ref_tf_feign_death_damage_scale;
ConVar cvar_ref_tf_feign_death_duration;
ConVar cvar_ref_tf_feign_death_speed_duration;
ConVar cvar_ref_tf_fireball_radius;
ConVar cvar_ref_tf_parachute_maxspeed_xy;
ConVar cvar_ref_tf_parachute_maxspeed_onfire_z;
ConVar cvar_ref_tf_parachute_deploy_toggle_allowed;
ConVar cvar_ref_tf_scout_air_dash_count;
ConVar cvar_ref_tf_scout_hype_mod;
ConVar cvar_ref_tf_scout_stunball_base_duration;
ConVar cvar_ref_tf_stealth_damage_reduction;
ConVar cvar_ref_tf_sticky_airdet_radius;
ConVar cvar_ref_weapon_medigun_charge_rate;
ConVar cvar_ref_weapon_medigun_chargerelease_rate;
ConVar cvar_ref_weapon_medigun_resist_num_chunks;
ConVar cvar_ref_weapon_vaccinator_resist_duration;

Handle sdkcall_JarExplode;
Handle sdkcall_GetMaxHealth;
Handle sdkcall_CTFWeaponBaseGun_GetProjectileDamage;
Handle sdkcall_CTFWeaponBaseGun_GetWeaponSpread;
Handle sdkcall_CTFSniperRifle_SniperRifleChargeRateMod;
Handle sdkcall_CTFWeaponBase_SecondaryAttack;
Handle sdkcall_CTFPlayer_ApplyAbsVelocityImpulse;

DynamicHook dhook_CTFWeaponBase_PrimaryAttack;
DynamicHook dhook_CTFWeaponBase_SecondaryAttack;
DynamicHook dhook_CTFWeaponBase_CanAttack;
DynamicHook dhook_CTFBaseRocket_GetRadius;
DynamicHook dhook_CTFPowerup_MyTouch;
DynamicHook dhook_CBaseObject_OnWrenchHit;
DynamicHook dhook_CTFSniperRifle_SniperRifleChargeRateMod;
DynamicHook dhook_CBaseObject_StartBuilding;
DynamicHook dhook_CBaseObject_Construct;
DynamicHook dhook_CTFMinigun_GetProjectileDamage;
DynamicHook dhook_CTFMinigun_GetWeaponSpread;
DynamicHook dhook_CBaseCombatWeapon_ItemPostFrame;
DynamicHook dhook_CTFRevolver_CanFireCriticalShot;
DynamicHook dhook_CTFStunBall_ApplyBallImpactEffectOnVictim;
DynamicHook dhook_CTFWeaponBaseGrenadeProj_GetEnemy;
DynamicHook dhook_CTFWeaponBaseMelee_GetMeleeDamage;
DynamicHook dhook_CTFProjectile_HealingBolt_ImpactTeamPlayer;
DynamicHook dhook_CBaseObject_Command_Repair;
DynamicHook dhook_CTFWeaponBase_WeaponReset;
DynamicHook dhook_CTFPlayer_Event_KilledOther;
DynamicHook dhook_CTFPlayer_TakeHealth;
DynamicHook dhook_CTFWeaponBase_GetSpeedMod;
DynamicHook dhook_CTFGameRules_PlayerMayCapturePoint;
DynamicHook dhook_CTFWeaponBaseGrenadeProj_InitGrenade;
DynamicHook dhook_CTFSniperRifle_CanFireCriticalShot;
DynamicHook dhook_CTFWeaponBase_ApplyPostHitEffects;
DynamicHook dhook_CTFWeaponBase_FireBullet;

DynamicDetour dhook_CTFPlayer_CanDisguise;
DynamicDetour dhook_CTFPlayer_CalculateMaxSpeed;
DynamicDetour dhook_CTFPlayer_AddToSpyKnife;
DynamicDetour dhook_CTFProjectile_Arrow_BuildingHealingArrow;
DynamicDetour dhook_CTFPlayer_RegenThink;
DynamicDetour dhook_CTFPlayer_GiveAmmo;
DynamicDetour dhook_CTFLunchBox_DrainAmmo;
DynamicDetour dhook_AI_CriteriaSet_AppendCriteria;
DynamicDetour dhook_CBaseObject_OnConstructionHit;
DynamicDetour dhook_CBaseObject_CreateAmmoPack;
DynamicDetour dhook_CTFPlayerShared_AddToSpyCloakMeter;
DynamicDetour dhook_CWeaponMedigun_FindAndHealTargets;
DynamicDetour dhook_CTFLunchBox_ApplyBiteEffects;
DynamicDetour dhook_CTFPlayer_PickupWeaponFromOther;
DynamicDetour dhook_CTFDroppedWeapon_ChargeLevelDegradeThink;
DynamicDetour dhook_CTFPlayerShared_StunPlayer;
DynamicDetour dhook_CTFPlayerShared_AddCond;
DynamicDetour dhook_CTFPlayerShared_RemoveCond;
DynamicDetour dhook_CTFPlayer_ApplyPunchImpulseX;
DynamicDetour dhook_CTFPlayer_ApplyPushFromDamage;
DynamicDetour dhook_CTFPlayer_ApplyAbsVelocityImpulse;
DynamicDetour dhook_CTFProjectile_EnergyRing_ShouldPenetrate;

#if defined MEMORY_PATCHES
bool g_bPatchesAvailable;

MemoryPatch patch_RevertDragonsFury_CenterHitForBonusDmg;

MemoryPatch patch_RevertFlamethrowers_Density_DmgScale;
MemoryPatch patch_RevertFlamethrowers_Density_OnCollide;

MemoryPatch patch_RevertIronBomber_PipeHitbox;

float g_flMadMilkHealTarget = 0.75;
MemoryPatch patch_RevertMadMilk_ChgFloatAddr;
Address MadMilk_PatchOffset;

float g_flWranglerSpreadTarget = 0.01745;
MemoryPatch patch_RevertWranglerSpreadCone_X; // windows
MemoryPatch patch_RevertWranglerSpreadCone_Y;
MemoryPatch patch_RevertWranglerSpreadCone_Z;
MemoryPatch patch_RevertWranglerSpreadCone_SSE; // linux
Address Wrangler_PatchOffset_X;
Address Wrangler_PatchOffset_Y;
Address Wrangler_PatchOffset_Z;
Address Wrangler_PatchOffset_SSE;

float g_flSteakCapTarget = 10.0; // arbitrary
float g_flSteakBoostTarget = 1.35;
MemoryPatch patch_RevertSteakCapValue;
MemoryPatch patch_RevertSteakBoostValue;
Address SteakCap_PatchOffset;
Address SteakBoost_PatchOffset;

ConVar cvar_dropped_weapon_enable;
MemoryPatch patch_DroppedWeapon;
DynamicDetour dhook_CTFDroppedWeapon_Create;
DynamicDetour dhook_CTFAmmoPack_MakeHolidayPack;
#endif

// EntData offsets derived from SendProps
int CBaseObject_m_flHealth;
int CObjectSentrygun_m_flShieldFadeTime;
int CTFPlayerShared_m_flFeignDeathEnd;
int CTFLunchBox_m_hThrownPowerUp;
int CTFWeaponBase_m_bCurrentAttackIsDuringDemoCharge;
int CTFPlayerShared_m_fEnergyDrinkConsumeRate;
int CTFStunBall_m_flCreationTime;
int CTFPlayer_m_bIsTeleportingUsingEurekaEffect;
int CTFPlayer_m_eEurekaTeleportTarget;
int CWeaponMedigun_m_flReleaseStartedAt;
int CWeaponMedigun_m_bAttack2Down;
int CWeaponMedigun_m_flEndResistCharge;
int CTFPlayer_m_flTauntNextStartTime;

// Offsets loaded from gamedata
Address CTakeDamageInfo_m_hWeapon;
Address CTakeDamageInfo_m_flDamage;
Address CTakeDamageInfo_m_bitsDamageType;
Address CTakeDamageInfo_m_iDamageCustom;

Player players[MAXPLAYERS+1];
Entity entities[MAX_NETWORKED_ENTITIES];
int frame;
Handle hudsync;
// Menu menu_pick;
int rocket_create_entity;
int rocket_create_frame;
int team_round_timer_entity;
bool playing_mvm;
bool forcing_sticky_detonate;

OperatingSystem operatingSystem;

//cookies
Cookie g_hClientMessageCookie;
Cookie g_hClientShowMoonshot;

//weapon caching
//add weapons to the FRONT of this enum to maintain the player_weapons array size
enum
{
	// Generic class features
	Feat_Airblast,
#if defined MEMORY_PATCHES
	Feat_Flamethrower, // All Flamethrowers
#endif
	Feat_Grenade, // All Grenade Launchers
	Feat_Lunchbox, // All Lunchbox Items
	Feat_Medigun, // All Mediguns
	Feat_Minigun, // All Miniguns
	Feat_Sentry, // All Sentry Guns
	Feat_SniperRifle, // All Sniper Rifles
	Feat_Stickybomb, // All Stickybomb Launchers
	Feat_Sword, // All Swords

	// Item sets
	Set_SpDelivery,		// Scout
	Set_TankBuster,		// Soldier
	Set_GasJockey,		// Pyro
	Set_Expert,			// Demoman
	Set_Hibernate,		// Heavy
	Set_Medieval,		// Medic
	Set_CrocoStyle,		// Sniper
	Set_Saharan, 		// Spy

	// Specific weapons
	Wep_Airstrike,
	Wep_Ambassador,
	Wep_Amputator,
	Wep_Atomizer,
	Wep_Axtinguisher,
	Wep_BabyFace,
	Wep_Backburner,
	Wep_BaseJumper,
	Wep_Battalions,
	Wep_BazaarBargain,
	Wep_Beggars,
	Wep_BlackBox,
	Wep_Blutsauger,
	Wep_Bonk,
	Wep_Booties,
	Wep_BrassBeast,
	Wep_BuffaloSteak,
	Wep_BuffBanner,
	Wep_Bushwacka,
	Wep_CharginTarge,
	Wep_Claidheamh,
	Wep_CleanerCarbine,
	Wep_Concheror,
	Wep_CowMangler,
	Wep_CozyCamper,
	Wep_CritCola,
	Wep_Crossbow,
	Wep_Dalokohs,
	Wep_Darwin,
	Wep_DeadRinger,
	Wep_Degreaser,
	Wep_DirectHit,
	Wep_Disciplinary,
	Wep_DragonFury,
	Wep_Enforcer,
	Wep_Pickaxe, // Equalizer
	Wep_EurekaEffect,
	Wep_Eviction,
	Wep_FistsSteel,
	Wep_Cleaver, // Flying Guillotine
	Wep_FaN,
	Wep_GRU, // Gloves of Running Urgently
	Wep_Gunboats,
	Wep_Gunslinger,
	Wep_Zatoichi, // Half-Zatoichi
	Wep_Huntsman,
#if defined MEMORY_PATCHES
	Wep_IronBomber,
#endif
	Wep_Jag,
	Wep_LibertyLauncher,
	Wep_LochLoad,
	Wep_LooseCannon,
#if defined MEMORY_PATCHES
	Wep_MadMilk,
#endif
	Wep_MarketGardener,
	Wep_Natascha,
	Wep_PanicAttack,
	Wep_Persian,
	Wep_Phlogistinator,
	Wep_PocketPistol,
	Wep_Pomson,
	Wep_Powerjack,
	Wep_QuickFix,
	Wep_Quickiebomb,
	Wep_Razorback,
	Wep_RedTape,
	Wep_RescueRanger,
	Wep_ReserveShooter,
	Wep_Bison, // Righteous Bison
	Wep_RocketJumper,
	Wep_Sandman,
	Wep_Sandvich,
	Wep_Scottish,
	Wep_ShortCircuit,
	Wep_Shortstop,
	Wep_SodaPopper,
	Wep_Solemn,
	Wep_SplendidScreen,
	Wep_Spycicle,
	Wep_StickyJumper,
	Wep_SydneySleeper,
	Wep_TideTurner,
	Wep_Tomislav,
	Wep_TribalmansShiv,
	Wep_Caber, // Ullapool Caber
	Wep_Vaccinator,
	Wep_VitaSaw,
	Wep_WarriorSpirit,
	Wep_Wrangler,
	Wep_EternalReward, // Your Eternal Reward
	//must always be at the end of the enum!
	NUM_ITEMS,
}
bool player_weapons[MAXPLAYERS+1][NUM_ITEMS];
//is there a more elegant way to do this?
bool prev_player_weapons[MAXPLAYERS+1][NUM_ITEMS];
Item items[NUM_ITEMS];
char items_desc[NUM_ITEMS][MAX_VARIANTS+1][256];

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max) {
	char game[128];
	GetGameFolderName(game, sizeof(game));
	if (!(StrEqual(game, "tf") && GetEngineVersion() == Engine_TF2)) {
		strcopy(error, err_max, "This plugin only works on Team Fortress 2");
		return APLRes_SilentFailure;
	}

	// load the game data now so we can refuse to load if we're on 64-bit
	GameData gamedata = new GameData("reverts");
	if (!gamedata) {
		strcopy(error, err_max, "Cannot load gamedata to determine the operating system");
		return APLRes_Failure;
	}
	int osOffset = gamedata.GetOffset("OperatingSystem");
	if (osOffset == -1) {
		delete gamedata;
		strcopy(error, err_max, "Gamedata has no OperatingSystem value");
		return APLRes_Failure;
	}
	operatingSystem = view_as<OperatingSystem>(osOffset);
	switch (operatingSystem) {
		case MAC, MAC64: {
			delete gamedata;
			strcopy(error, err_max, "This plugin will not work for your operating system");
			return APLRes_SilentFailure;
		}
		case WINDOWS64, LINUX64: {
			delete gamedata;
			strcopy(error, err_max, "This plugin doesn't support 64-bit yet");
			return APLRes_SilentFailure;
		}
	}
	delete gamedata;
	return APLRes_Success;
}

public void OnPluginStart() {
	int idx;
	GameData conf;
	bool hook_fail = false;
	char tmp[64];

	CCheckTrie();

	LoadTranslations("reverts.phrases.txt");

#if defined MEMORY_PATCHES
	g_bPatchesAvailable = (
		LibraryExists("sourcescramble") &&
		GetFeatureStatus(FeatureType_Native, "MemoryPatch.CreateFromConf") == FeatureStatus_Available
	);
	if (g_bPatchesAvailable) {
		conf = new GameData("memorypatch_reverts");
		if (conf == null) {
			g_bPatchesAvailable = false;
			LogError("memorypatch_reverts.txt unavailable, using patchless fallbacks");
		}
		delete conf;
	} else {
		LogMessage("SourceScramble unavailable, using patchless fallbacks");
	}
#endif

	CreateConVar(
		"sm_reverts__version",
#if defined GIT_COMMIT
		PLUGIN_VERSION_GIT,
#else
		PLUGIN_VERSION,
#endif
		PLUGIN_NAME ... " - Version",
		FCVAR_NOTIFY | FCVAR_DONTRECORD
	);

	cvar_enable = CreateConVar("sm_reverts__enable", "1", (PLUGIN_NAME ... " - Enable plugin"), _, true, 0.0, true, 1.0);
	cvar_show_moonshot = CreateConVar("sm_reverts__show_moonshot", "0", (PLUGIN_NAME ... " - Show a HUD message when someone lands a moonshot"), _, true, 0.0, true, 1.0);
	cvar_old_falldmg_sfx = CreateConVar("sm_reverts__old_falldmg_sfx", "0", (PLUGIN_NAME ... " - Enable old (pre-inferno) fall damage sound (old bone crunch, no hurt voicelines)"), _, true, 0.0, true, 1.0);
	cvar_no_reverts_info_by_default = CreateConVar("sm_reverts__no_reverts_info_on_spawn", "0", (PLUGIN_NAME ... " - Disable loadout change reverts info by default"), _, true, 0.0, true, 1.0);
	cvar_pre_toughbreak_switch = CreateConVar("sm_reverts__pre_toughbreak_switch", "0", (PLUGIN_NAME ... " - Use pre-toughbreak weapon switch time (0.67 sec instead of 0.5 sec)"), _, true, 0.0, true, 1.0);
	cvar_weapon_cache_delay = CreateConVar("sm_reverts__weapon_cache_delay", "0", (PLUGIN_NAME ... " - Time delay for weapon caching on inventory application. Set to 0 for no delay"), _, true, 0.0);
	cvar_bison_damage_formula = CreateConVar("sm_reverts__bison_damage_formula", "0", (PLUGIN_NAME ... " - Damage formula for reverted Bison\n 0: Vanilla (120% near, ~50% far, no crit falloff)\n 1: Pre-MYM (100% near, 70% far, crit falloff)\n 2: Pre-TB (100% near, 60% far, crit falloff)"), _, true, 0.0, true, 2.0);
	cvar_pomson_damage_formula = CreateConVar("sm_reverts__pomson_damage_formula", "0", (PLUGIN_NAME ... " - Damage formula for reverted Pomson\n 0: Vanilla (120% near, ~50% far, no crit falloff)\n 1: Pre-MYM (100% near, 70% far, crit falloff)\n 2: Pre-TB (100% near, 60% far, crit falloff)"), _, true, 0.0, true, 2.0);

	cvar_sticky_taunt_detonate = CreateConVar("sm_reverts__allow_detonate_stickies_while_taunting", "0", (PLUGIN_NAME ... " - Allow detonation of stickies while taunting via sm_detonatestickies"), _, true, 0.0, true, 1.0);
	cvar_sticky_taunt_detonate.AddChangeHook(OnStickyTauntDetonateCvarChange);
	cvar_enable_shortstop_shove = CreateConVar("sm_reverts__enable_shortstop_shove", "0", (PLUGIN_NAME ... " - Enable alt-fire shove for reverted Shortstop"), _, true, 0.0, true, 1.0);
	cvar_enable_shortstop_shove.AddChangeHook(OnShortstopShoveCvarChange);
#if defined MEMORY_PATCHES
	if (g_bPatchesAvailable) {
		cvar_dropped_weapon_enable = CreateConVar("sm_reverts__enable_dropped_weapon", "0", (PLUGIN_NAME ... " - Revert dropped weapons to be ammo pickups"), _, true, 0.0, true, 1.0);
		cvar_dropped_weapon_enable.AddChangeHook(OnDroppedWeaponCvarChange);
	}
#endif

	// Generic class features
	ItemDefine("airblast", "Airblast_PreJI", CLASSFLAG_PYRO, Feat_Airblast);
#if defined MEMORY_PATCHES
	if (g_bPatchesAvailable) ItemDefine("flamethrower", "Flamethrower_PreBM", CLASSFLAG_PYRO | ITEMFLAG_MEMPATCH, Feat_Flamethrower);
#endif
	ItemDefine("grenade", "Grenade_Pre2014", CLASSFLAG_DEMOMAN | ITEMFLAG_DISABLED, Feat_Grenade);
	ItemDefine("lunchbox", "Lunchbox_Pre2012", CLASSFLAG_HEAVY | ITEMFLAG_DISABLED, Feat_Lunchbox);
	ItemDefine("medigun", "Medigun_PreMYM", CLASSFLAG_MEDIC, Feat_Medigun);
	ItemDefine("miniramp", "Minigun_ramp_PreLW", CLASSFLAG_HEAVY, Feat_Minigun);
	ItemDefine("sentry", "Sentry_PreTB", CLASSFLAG_ENGINEER, Feat_Sentry);
	ItemDefine("sniperrifles", "SniperRifle_PreLW", CLASSFLAG_SNIPER, Feat_SniperRifle);
	ItemVariant(Feat_SniperRifle, "SniperRifle_Pre2008");
	ItemDefine("stickybomb", "Stickybomb_PreLW", CLASSFLAG_DEMOMAN | ITEMFLAG_DISABLED, Feat_Stickybomb);
	ItemVariant(Feat_Stickybomb, "Stickybomb_Pre2009");
	ItemDefine("swords", "Swords_PreTB", CLASSFLAG_DEMOMAN, Feat_Sword);

	// Item sets
	ItemDefine("spdelivery", "SpDelivery_Release", CLASSFLAG_SCOUT | ITEMFLAG_DISABLED, Set_SpDelivery);
	ItemVariant(Set_SpDelivery, "SpDelivery_StockMelee");
	ItemDefine("tankbuster", "TankBuster_Release", CLASSFLAG_SOLDIER | ITEMFLAG_DISABLED, Set_TankBuster);
	ItemDefine("gasjockey", "GasJockey_Release", CLASSFLAG_PYRO | ITEMFLAG_DISABLED, Set_GasJockey);
	ItemDefine("expert", "Expert_Release", CLASSFLAG_DEMOMAN | ITEMFLAG_DISABLED, Set_Expert);
	ItemDefine("hibernate", "Hibernate_Release", CLASSFLAG_HEAVY | ITEMFLAG_DISABLED, Set_Hibernate);
	ItemDefine("medieval", "Medieval_Release", CLASSFLAG_MEDIC | ITEMFLAG_DISABLED, Set_Medieval);
	ItemDefine("crocostyle", "CrocoStyle_Release", CLASSFLAG_SNIPER | ITEMFLAG_DISABLED, Set_CrocoStyle);
	ItemDefine("saharan", "Saharan_Release", CLASSFLAG_SPY | ITEMFLAG_DISABLED, Set_Saharan);
	ItemVariant(Set_Saharan, "Saharan_ExtraCloak");

	// Specific weapons
	ItemDefine("airstrike", "Airstrike_PreTB", CLASSFLAG_SOLDIER, Wep_Airstrike);
	ItemDefine("ambassador", "Ambassador_PreJI", CLASSFLAG_SPY, Wep_Ambassador);
	ItemDefine("amputator", "Amputator_PreTB", CLASSFLAG_MEDIC, Wep_Amputator);
	ItemVariant(Wep_Amputator, "Amputator_PreTB_Historical");
	ItemDefine("atomizer", "Atomizer_PreJI", CLASSFLAG_SCOUT, Wep_Atomizer);
	ItemVariant(Wep_Atomizer, "Atomizer_PreBM");
	ItemDefine("axtinguish", "Axtinguisher_PreLW", CLASSFLAG_PYRO, Wep_Axtinguisher);
	ItemVariant(Wep_Axtinguisher, "Axtinguisher_PreTB");
	ItemDefine("backburner", "Backburner_PreHat", CLASSFLAG_PYRO, Wep_Backburner);
	ItemVariant(Wep_Backburner, "Backburner_119");
	ItemVariant(Wep_Backburner, "Backburner_Release");
	ItemDefine("basejump", "BaseJumper_PreTB", CLASSFLAG_SOLDIER | CLASSFLAG_DEMOMAN, Wep_BaseJumper);
	ItemDefine("babyface", "BabyFace_PreGM", CLASSFLAG_SCOUT, Wep_BabyFace);
	ItemVariant(Wep_BabyFace, "BabyFace_Release");
	ItemDefine("battalions", "Battalions_PreHat", CLASSFLAG_SOLDIER | ITEMFLAG_DISABLED, Wep_Battalions);
	ItemDefine("bazaar", "Bazaar_PreGM", CLASSFLAG_SNIPER | ITEMFLAG_DISABLED, Wep_BazaarBargain);
	ItemVariant(Wep_BazaarBargain, "Bazaar_Pre2013");
	ItemDefine("beggars", "Beggars_Pre2013", CLASSFLAG_SOLDIER, Wep_Beggars);
	ItemVariant(Wep_Beggars, "Beggars_PreTB");
	ItemDefine("blackbox", "BlackBox_PreGM", CLASSFLAG_SOLDIER, Wep_BlackBox);
	ItemDefine("blutsauger", "Blutsauger_Release", CLASSFLAG_MEDIC | ITEMFLAG_DISABLED, Wep_Blutsauger);
	ItemDefine("bonk", "Bonk_PreJI", CLASSFLAG_SCOUT, Wep_Bonk);
	ItemDefine("booties", "Booties_PreMYM", CLASSFLAG_DEMOMAN, Wep_Booties);
	ItemDefine("brassbeast", "BrassBeast_PreMYM", CLASSFLAG_HEAVY, Wep_BrassBeast);
	ItemDefine("bushwacka", "Bushwacka_PreLW", CLASSFLAG_SNIPER, Wep_Bushwacka);
	ItemVariant(Wep_Bushwacka, "Bushwacka_PreGM");
	ItemDefine("buffalosteak", "BuffaloSteak_PreMYM", CLASSFLAG_HEAVY | ITEMFLAG_MEMPATCH, Wep_BuffaloSteak);
	ItemVariant(Wep_BuffaloSteak, "BuffaloSteak_Release");
	ItemDefine("buffbanner", "BuffBanner_Release", CLASSFLAG_SOLDIER | ITEMFLAG_DISABLED, Wep_BuffBanner);
	ItemDefine("targe", "Targe_PreTB", CLASSFLAG_DEMOMAN, Wep_CharginTarge);
	ItemDefine("claidheamh", "Claidheamh_PreTB", CLASSFLAG_DEMOMAN, Wep_Claidheamh);
	ItemDefine("carbine", "Carbine_Release", CLASSFLAG_SNIPER, Wep_CleanerCarbine);
	ItemVariant(Wep_CleanerCarbine, "Carbine_PreTB");
	ItemDefine("concheror", "Concheror_PreTB", CLASSFLAG_SOLDIER, Wep_Concheror);
	ItemDefine("cowmangler", "CowMangler_Pre2013", CLASSFLAG_SOLDIER | ITEMFLAG_DISABLED, Wep_CowMangler);
	ItemDefine("cozycamper", "CozyCamper_PreMYM", CLASSFLAG_SNIPER, Wep_CozyCamper);
	ItemDefine("crossbow", "CrusadersCrossbow_PreJI", CLASSFLAG_MEDIC, Wep_Crossbow);
	ItemDefine("critcola", "CritCola_PreMYM", CLASSFLAG_SCOUT, Wep_CritCola);
	ItemVariant(Wep_CritCola, "CritCola_PreJI");
	ItemVariant(Wep_CritCola, "CritCola_PreJuly2013");
	ItemDefine("dalokohsbar", "DalokohsBar_PreJI", CLASSFLAG_HEAVY, Wep_Dalokohs);
	ItemDefine("darwin", "Darwin_PreJI", CLASSFLAG_SNIPER, Wep_Darwin);
	ItemVariant(Wep_Darwin, "Darwin_Pre2013");
	ItemDefine("ringer", "Ringer_PreGM", CLASSFLAG_SPY, Wep_DeadRinger);
	ItemVariant(Wep_DeadRinger, "Ringer_PreJI");
	ItemVariant(Wep_DeadRinger, "Ringer_Pre2013");
	ItemDefine("degreaser", "Degreaser_PreTB", CLASSFLAG_PYRO, Wep_Degreaser);
	ItemDefine("directhit", "DirectHit_PreJI", CLASSFLAG_SOLDIER, Wep_DirectHit);
	ItemDefine("disciplinary", "Disciplinary_PreMYM", CLASSFLAG_SOLDIER, Wep_Disciplinary);
#if defined MEMORY_PATCHES
	if (g_bPatchesAvailable) {
		ItemDefine("dragonfury", "DragonFury_Release", CLASSFLAG_PYRO | ITEMFLAG_MEMPATCH, Wep_DragonFury);
		ItemVariant(Wep_DragonFury, "DragonFury_Release_Patchless");
	}
	else
#endif
	ItemDefine("dragonfury", "DragonFury_Release_Patchless", CLASSFLAG_PYRO, Wep_DragonFury);
	ItemDefine("enforcer", "Enforcer_PreGM", CLASSFLAG_SPY, Wep_Enforcer);
	ItemVariant(Wep_Enforcer, "Enforcer_Release");
	ItemDefine("equalizer", "Equalizer_PrePyro", CLASSFLAG_SOLDIER, Wep_Pickaxe);
	ItemVariant(Wep_Pickaxe, "Equalizer_PreHat");
	ItemVariant(Wep_Pickaxe, "Equalizer_Release");
	ItemDefine("eureka", "Eureka_SpawnRefill", CLASSFLAG_ENGINEER, Wep_EurekaEffect);
	ItemDefine("eviction", "Eviction_PreJI", CLASSFLAG_HEAVY, Wep_Eviction);
	ItemVariant(Wep_Eviction, "Eviction_PreMYM");
	ItemDefine("fiststeel", "FistSteel_PreJI", CLASSFLAG_HEAVY, Wep_FistsSteel);
	ItemVariant(Wep_FistsSteel, "FistSteel_PreTB");
	ItemVariant(Wep_FistsSteel, "FistSteel_Release");
	ItemDefine("guillotine", "Guillotine_PreJI", CLASSFLAG_SCOUT, Wep_Cleaver);
	ItemDefine("fan", "FaN_Pre2010", CLASSFLAG_SCOUT | ITEMFLAG_DISABLED, Wep_FaN);
	ItemVariant(Wep_FaN, "FaN_PreClassless");
	ItemDefine("glovesru", "GlovesRU_PreTB", CLASSFLAG_HEAVY, Wep_GRU);
	ItemVariant(Wep_GRU, "GlovesRU_PrePyro");
	ItemDefine("gunboats", "Gunboats_Release", CLASSFLAG_SOLDIER | ITEMFLAG_DISABLED, Wep_Gunboats);
	ItemDefine("gunslinger", "Gunslinger_PreGM", CLASSFLAG_ENGINEER, Wep_Gunslinger);
	ItemVariant(Wep_Gunslinger, "Gunslinger_Release");
	ItemDefine("zatoichi", "Zatoichi_PreTB", CLASSFLAG_SOLDIER | CLASSFLAG_DEMOMAN, Wep_Zatoichi);
	ItemDefine("huntsman", "Huntsman_Pre2013", CLASSFLAG_SNIPER, Wep_Huntsman);
#if defined MEMORY_PATCHES
	if (g_bPatchesAvailable) ItemDefine("ironbomber", "IronBomber_Pre2022", CLASSFLAG_DEMOMAN | ITEMFLAG_DISABLED | ITEMFLAG_MEMPATCH, Wep_IronBomber);
#endif
	ItemDefine("jag", "Jag_PreTB", CLASSFLAG_ENGINEER, Wep_Jag);
	ItemVariant(Wep_Jag, "Jag_PreGM");
	ItemDefine("liberty", "Liberty_Release", CLASSFLAG_SOLDIER, Wep_LibertyLauncher);
	ItemDefine("lochload", "LochLoad_PreGM", CLASSFLAG_DEMOMAN, Wep_LochLoad);
	ItemVariant(Wep_LochLoad, "LochLoad_2013");
	ItemDefine("cannon", "Cannon_PreTB", CLASSFLAG_DEMOMAN, Wep_LooseCannon);
	ItemVariant(Wep_LooseCannon, "Cannon_Pre2013");
#if defined MEMORY_PATCHES
	if (g_bPatchesAvailable) ItemDefine("madmilk", "MadMilk_Release", CLASSFLAG_SCOUT | ITEMFLAG_MEMPATCH, Wep_MadMilk);
#endif
	ItemDefine("gardener", "Gardener_PreTB", CLASSFLAG_SOLDIER, Wep_MarketGardener);
	ItemDefine("natascha", "Natascha_PreMYM", CLASSFLAG_HEAVY, Wep_Natascha);
	ItemVariant(Wep_Natascha, "Natascha_PreGM");
	ItemVariant(Wep_Natascha, "Natascha_PreDec2010");
	ItemDefine("panic", "Panic_PreJI", CLASSFLAG_SOLDIER | CLASSFLAG_PYRO | CLASSFLAG_HEAVY | CLASSFLAG_ENGINEER, Wep_PanicAttack);
	ItemDefine("persuader", "Persuader_PreTB", CLASSFLAG_DEMOMAN, Wep_Persian);
	ItemVariant(Wep_Persian, "Persuader_PreMnvy");
	ItemDefine("phlog", "Phlog_Pyro", CLASSFLAG_PYRO, Wep_Phlogistinator);
	ItemVariant(Wep_Phlogistinator, "Phlog_Release");
	ItemVariant(Wep_Phlogistinator, "Phlog_March2012");
	ItemVariant(Wep_Phlogistinator, "Phlog_Pre2016");
	ItemDefine("pomson", "Pomson_PreGM", CLASSFLAG_ENGINEER, Wep_Pomson);
	ItemVariant(Wep_Pomson, "Pomson_Release");
	ItemVariant(Wep_Pomson, "Pomson_PreMYM");
	ItemDefine("powerjack", "Powerjack_PreGM", CLASSFLAG_PYRO, Wep_Powerjack);
	ItemVariant(Wep_Powerjack, "Powerjack_Release");
	ItemVariant(Wep_Powerjack, "Powerjack_Pre2013");
	ItemDefine("pocket", "Pocket_Release", CLASSFLAG_SCOUT, Wep_PocketPistol);
	ItemVariant(Wep_PocketPistol, "Pocket_PreBM");
	ItemVariant(Wep_PocketPistol, "Pocket_PreJI");
	ItemDefine("quickfix", "Quickfix_PreTB", CLASSFLAG_MEDIC, Wep_QuickFix);
	ItemVariant(Wep_QuickFix, "Quickfix_PreMYM");
	ItemDefine("quickiebomb", "Quickiebomb_PreMYM", CLASSFLAG_DEMOMAN | ITEMFLAG_DISABLED, Wep_Quickiebomb);
	ItemDefine("razorback", "Razorback_PreJI", CLASSFLAG_SNIPER, Wep_Razorback);
	ItemDefine("redtape", "RedTape_Release", CLASSFLAG_SPY | ITEMFLAG_DISABLED, Wep_RedTape);
	ItemDefine("rescueranger", "RescueRanger_PreGM", CLASSFLAG_ENGINEER, Wep_RescueRanger);
	ItemVariant(Wep_RescueRanger, "RescueRanger_PreJI");
	ItemVariant(Wep_RescueRanger, "RescueRanger_PreTB");
	ItemDefine("reserve", "Reserve_PreTB", CLASSFLAG_SOLDIER | CLASSFLAG_PYRO, Wep_ReserveShooter);
	ItemVariant(Wep_ReserveShooter, "Reserve_PreJI");
	ItemVariant(Wep_ReserveShooter, "Reserve_Release");
	ItemDefine("bison", "Bison_PreMYM", CLASSFLAG_SOLDIER, Wep_Bison);
	ItemDefine("rocketjmp", "RocketJmp_Pre2013", CLASSFLAG_SOLDIER, Wep_RocketJumper);
	ItemVariant(Wep_RocketJumper, "RocketJmp_Release");
	ItemDefine("sandman", "Sandman_PreJI", CLASSFLAG_SCOUT, Wep_Sandman);
	ItemVariant(Wep_Sandman, "Sandman_PreApr2010");
	ItemVariant(Wep_Sandman, "Sandman_PreWAR");
	ItemVariant(Wep_Sandman, "Sandman_PreClassless");
	ItemDefine("sandvich", "Sandvich_PreEngineer", CLASSFLAG_HEAVY, Wep_Sandvich);
	ItemVariant(Wep_Sandvich, "Sandvich_Pre2012");
	ItemDefine("scottish", "Scottish_Release", CLASSFLAG_DEMOMAN | ITEMFLAG_DISABLED, Wep_Scottish);
	ItemDefine("circuit", "Circuit_PreMYM", CLASSFLAG_ENGINEER, Wep_ShortCircuit);
	ItemVariant(Wep_ShortCircuit, "Circuit_PreGM");
	ItemVariant(Wep_ShortCircuit, "Circuit_PreFeb2014");
	ItemVariant(Wep_ShortCircuit, "Circuit_Dec2013");
	ItemDefine("shortstop", "Shortstop_PreMnvy", CLASSFLAG_SCOUT, Wep_Shortstop);
	ItemVariant(Wep_Shortstop, "Shortstop_Release");
	ItemDefine("sodapop", "Sodapop_PreMYM", CLASSFLAG_SCOUT, Wep_SodaPopper);
	ItemVariant(Wep_SodaPopper, "Sodapop_Pre2013");
	ItemDefine("solemn", "Solemn_PreGM", CLASSFLAG_MEDIC, Wep_Solemn);
	ItemDefine("splendid", "Splendid_PreTB", CLASSFLAG_DEMOMAN, Wep_SplendidScreen);
	ItemVariant(Wep_SplendidScreen, "Splendid_Release");
	ItemDefine("spycicle", "SpyCicle_PreGM", CLASSFLAG_SPY, Wep_Spycicle);
	ItemVariant(Wep_Spycicle, "SpyCicle_Pre2011");
	ItemDefine("stkjumper", "StkJumper_Pre2013", CLASSFLAG_DEMOMAN, Wep_StickyJumper);
	ItemVariant(Wep_StickyJumper, "StkJumper_Pre2013_Intel");
	ItemVariant(Wep_StickyJumper, "StkJumper_Pre2011");
	ItemDefine("sleeper", "Sleeper_PreBM", CLASSFLAG_SNIPER, Wep_SydneySleeper);
	ItemVariant(Wep_SydneySleeper, "Sleeper_PreGM");
	ItemDefine("turner", "Turner_PreTB", CLASSFLAG_DEMOMAN, Wep_TideTurner);
	ItemVariant(Wep_TideTurner, "Turner_PreDec2014");
	ItemDefine("tomislav", "Tomislav_PreLWSoundOnly", CLASSFLAG_HEAVY, Wep_Tomislav);
	ItemVariant(Wep_Tomislav, "Tomislav_PrePyro");
	ItemVariant(Wep_Tomislav, "Tomislav_Release");
	ItemDefine("tribalshiv", "TribalShiv_Release", CLASSFLAG_SNIPER, Wep_TribalmansShiv);
	ItemDefine("caber", "Caber_PreGM", CLASSFLAG_DEMOMAN, Wep_Caber);
	ItemDefine("vaccinator", "Vaccinator_PreTB", CLASSFLAG_MEDIC | ITEMFLAG_DISABLED, Wep_Vaccinator);
	ItemVariant(Wep_Vaccinator, "Vaccinator_PreGM");
	ItemDefine("vitasaw", "VitaSaw_PreJI", CLASSFLAG_MEDIC, Wep_VitaSaw);
	ItemDefine("warrior", "Warrior_PreTB", CLASSFLAG_HEAVY, Wep_WarriorSpirit);
	ItemDefine("wrangler", "Wrangler_PreGM", CLASSFLAG_ENGINEER | ITEMFLAG_MEMPATCH, Wep_Wrangler);
	ItemVariant(Wep_Wrangler, "Wrangler_PreLW");
#if defined MEMORY_PATCHES
	if (g_bPatchesAvailable) ItemVariant(Wep_Wrangler, "Wrangler_Release");
#endif
	ItemDefine("eternal", "Eternal_PreJI", CLASSFLAG_SPY, Wep_EternalReward);

	ItemFinalize();

	AutoExecConfig(true, "reverts", "sourcemod");

	RegServerCmd("sm_reverts__disable_all", Command_DisableAll, (PLUGIN_NAME ... " - Disable all reverts"), 0);

	g_hClientMessageCookie = new Cookie("reverts_messageinfo_cookie","Weapon Reverts Message Info Cookie",CookieAccess_Protected);
	g_hClientShowMoonshot = new Cookie("reverts_show_moonshot", "Weapon Reverts Show Moonshot Message", CookieAccess_Protected);

	hudsync = CreateHudSynchronizer();

	cvar_ref_sv_proj_stunball_damage = FindConVar("sv_proj_stunball_damage");
	cvar_ref_tf_airblast_cray = FindConVar("tf_airblast_cray");
	cvar_ref_tf_damage_range = FindConVar("tf_damage_range");
	cvar_ref_tf_damageforcescale_other = FindConVar("tf_damageforcescale_other");
	cvar_ref_tf_double_donk_window = FindConVar("tf_double_donk_window");
	cvar_ref_tf_dropped_weapon_lifetime = FindConVar("tf_dropped_weapon_lifetime");
	cvar_ref_tf_feign_death_activate_damage_scale = FindConVar("tf_feign_death_activate_damage_scale");
	cvar_ref_tf_feign_death_damage_scale = FindConVar("tf_feign_death_damage_scale");
	cvar_ref_tf_feign_death_duration = FindConVar("tf_feign_death_duration");
	cvar_ref_tf_feign_death_speed_duration = FindConVar("tf_feign_death_speed_duration");
	cvar_ref_tf_fireball_radius = FindConVar("tf_fireball_radius");
	cvar_ref_tf_parachute_maxspeed_xy = FindConVar("tf_parachute_maxspeed_xy");
	cvar_ref_tf_parachute_maxspeed_onfire_z = FindConVar("tf_parachute_maxspeed_onfire_z");
	cvar_ref_tf_parachute_deploy_toggle_allowed = FindConVar("tf_parachute_deploy_toggle_allowed");
	cvar_ref_tf_scout_air_dash_count = FindConVar("tf_scout_air_dash_count");
	cvar_ref_tf_scout_hype_mod = FindConVar("tf_scout_hype_mod");
	cvar_ref_tf_scout_stunball_base_duration = FindConVar("tf_scout_stunball_base_duration");
	cvar_ref_tf_stealth_damage_reduction = FindConVar("tf_stealth_damage_reduction");
	cvar_ref_tf_sticky_airdet_radius = FindConVar("tf_sticky_airdet_radius");
	cvar_ref_weapon_medigun_charge_rate = FindConVar("weapon_medigun_charge_rate");
	cvar_ref_weapon_medigun_chargerelease_rate = FindConVar("weapon_medigun_chargerelease_rate");
	cvar_ref_weapon_medigun_resist_num_chunks = FindConVar("weapon_medigun_resist_num_chunks");
	cvar_ref_weapon_vaccinator_resist_duration = FindConVar("weapon_vaccinator_resist_duration");

	RegConsoleCmd("sm_revert", Command_Menu, (PLUGIN_NAME ... " - Open reverts menu"), 0);
	RegConsoleCmd("sm_reverts", Command_Menu, (PLUGIN_NAME ... " - Open reverts menu"), 0);
	RegConsoleCmd("sm_revertinfo", Command_Info, (PLUGIN_NAME ... " - Show reverts info in console"), 0);
	RegConsoleCmd("sm_revertsinfo", Command_Info, (PLUGIN_NAME ... " - Show reverts info in console"), 0);
	RegConsoleCmd("sm_classrevert", Command_ClassInfo, (PLUGIN_NAME ... " - Show reverts for the current class"), 0);
	RegConsoleCmd("sm_classreverts", Command_ClassInfo, (PLUGIN_NAME ... " - Show reverts for the current class"), 0);
	RegConsoleCmd("sm_toggleinfo", Command_ToggleInfo, (PLUGIN_NAME ... " - Toggle the revert info dump in chat when changing loadouts"), 0);
	RegConsoleCmd("sm_detonatestickies", Command_DetonateStickies, (PLUGIN_NAME ... " - Detonate stickybombs (can be used while taunting)"), 0);

	HookEvent("player_spawn", Event_OnPlayerSpawn, EventHookMode_Post);
	HookEvent("player_death", Event_OnPlayerDeath, EventHookMode_Pre);
	HookEvent("post_inventory_application", Event_OnPostInventoryApplication, EventHookMode_Post);
	HookEvent("object_destroyed", Event_OnObjectDestroyed, EventHookMode_Post);

	AddNormalSoundHook(OnSoundNormal);

	{
		conf = new GameData("reverts");

		if (conf == null) SetFailState("Failed to load reverts conf");

		StartPrepSDKCall(SDKCall_Static);
		PrepSDKCall_SetFromConf(conf, SDKConf_Signature, "JarExplode");
		PrepSDKCall_AddParameter(SDKType_PlainOldData, SDKPass_Plain); // int iEntIndex
		PrepSDKCall_AddParameter(SDKType_CBasePlayer, SDKPass_Pointer); // CTFPlayer* pAttacker
		PrepSDKCall_AddParameter(SDKType_CBaseEntity, SDKPass_Pointer); // CBaseEntity* pOriginalWeapon
		PrepSDKCall_AddParameter(SDKType_CBaseEntity, SDKPass_Pointer); // CBaseEntity* pWeapon
		PrepSDKCall_AddParameter(SDKType_Vector, SDKPass_ByRef); // Vector& vContactPoint
		PrepSDKCall_AddParameter(SDKType_PlainOldData, SDKPass_Plain); // int iTeam
		PrepSDKCall_AddParameter(SDKType_Float, SDKPass_Plain); // float flRadius
		PrepSDKCall_AddParameter(SDKType_PlainOldData, SDKPass_Plain); // ETFCond cond
		PrepSDKCall_AddParameter(SDKType_Float, SDKPass_Plain); // float flDuration
		PrepSDKCall_AddParameter(SDKType_String, SDKPass_Pointer); // char* pszImpactEffect
		PrepSDKCall_AddParameter(SDKType_String, SDKPass_Pointer); // char* pszSound
		sdkcall_JarExplode = EndPrepSDKCall();

		StartPrepSDKCall(SDKCall_Entity);
		PrepSDKCall_SetFromConf(conf, SDKConf_Signature, "CTFWeaponBaseGun::GetProjectileDamage");
		PrepSDKCall_SetReturnInfo(SDKType_Float, SDKPass_Plain);
		sdkcall_CTFWeaponBaseGun_GetProjectileDamage = EndPrepSDKCall();

		StartPrepSDKCall(SDKCall_Entity);
		PrepSDKCall_SetFromConf(conf, SDKConf_Signature, "CTFWeaponBaseGun::GetWeaponSpread");
		PrepSDKCall_SetReturnInfo(SDKType_Float, SDKPass_Plain);
		sdkcall_CTFWeaponBaseGun_GetWeaponSpread = EndPrepSDKCall();

		StartPrepSDKCall(SDKCall_Entity);
		PrepSDKCall_SetFromConf(conf, SDKConf_Virtual, "CTFSniperRifle::SniperRifleChargeRateMod");
		PrepSDKCall_SetReturnInfo(SDKType_Float, SDKPass_Plain);
		sdkcall_CTFSniperRifle_SniperRifleChargeRateMod = EndPrepSDKCall();

		StartPrepSDKCall(SDKCall_Entity);
		PrepSDKCall_SetFromConf(conf, SDKConf_Virtual, "CTFWeaponBase::SecondaryAttack");
		sdkcall_CTFWeaponBase_SecondaryAttack = EndPrepSDKCall();

		StartPrepSDKCall(SDKCall_Player);
		PrepSDKCall_SetFromConf(conf, SDKConf_Signature, "CTFPlayer::ApplyAbsVelocityImpulse");
		PrepSDKCall_AddParameter(SDKType_Vector, SDKPass_Pointer);
		sdkcall_CTFPlayer_ApplyAbsVelocityImpulse = EndPrepSDKCall();

		dhook_CTFWeaponBase_PrimaryAttack = DynamicHook.FromConf(conf, "CTFWeaponBase::PrimaryAttack");
		dhook_CTFWeaponBase_SecondaryAttack = DynamicHook.FromConf(conf, "CTFWeaponBase::SecondaryAttack");
		dhook_CTFBaseRocket_GetRadius = DynamicHook.FromConf(conf, "CTFBaseRocket::GetRadius");
		dhook_CTFPowerup_MyTouch = DynamicHook.FromConf(conf, "CTFPowerup::MyTouch");
		dhook_CBaseObject_OnWrenchHit = DynamicHook.FromConf(conf, "CBaseObject::OnWrenchHit");
		dhook_CTFSniperRifle_SniperRifleChargeRateMod = DynamicHook.FromConf(conf, "CTFSniperRifle::SniperRifleChargeRateMod");
		dhook_CBaseObject_StartBuilding = DynamicHook.FromConf(conf, "CBaseObject::StartBuilding");
		dhook_CBaseObject_Construct = DynamicHook.FromConf(conf, "CBaseObject::Construct");
		dhook_CTFMinigun_GetProjectileDamage = DynamicHook.FromConf(conf, "CTFMinigun::GetProjectileDamage");
		dhook_CTFMinigun_GetWeaponSpread = DynamicHook.FromConf(conf, "CTFMinigun::GetWeaponSpread");
		dhook_CBaseCombatWeapon_ItemPostFrame = DynamicHook.FromConf(conf, "CBaseCombatWeapon::ItemPostFrame");
		dhook_CTFRevolver_CanFireCriticalShot = DynamicHook.FromConf(conf, "CTFRevolver::CanFireCriticalShot");
		dhook_CTFStunBall_ApplyBallImpactEffectOnVictim = DynamicHook.FromConf(conf, "CTFStunBall::ApplyBallImpactEffectOnVictim");
		dhook_CTFWeaponBaseGrenadeProj_GetEnemy = DynamicHook.FromConf(conf, "CTFWeaponBaseGrenadeProj::GetEnemy");
		dhook_CTFWeaponBaseMelee_GetMeleeDamage = DynamicHook.FromConf(conf, "CTFWeaponBaseMelee::GetMeleeDamage");
		dhook_CTFProjectile_HealingBolt_ImpactTeamPlayer = DynamicHook.FromConf(conf, "CTFProjectile_HealingBolt::ImpactTeamPlayer");
		dhook_CBaseObject_Command_Repair = DynamicHook.FromConf(conf, "CBaseObject::Command_Repair");
		dhook_CTFWeaponBase_WeaponReset = DynamicHook.FromConf(conf, "CTFWeaponBase::WeaponReset");
		dhook_CTFPlayer_Event_KilledOther = DynamicHook.FromConf(conf, "CTFPlayer::Event_KilledOther");
		dhook_CTFPlayer_TakeHealth = DynamicHook.FromConf(conf, "CTFPlayer::TakeHealth");
		dhook_CTFWeaponBase_GetSpeedMod = DynamicHook.FromConf(conf, "CTFWeaponBase::GetSpeedMod");
		dhook_CTFGameRules_PlayerMayCapturePoint = DynamicHook.FromConf(conf, "CTFGameRules::PlayerMayCapturePoint");
		dhook_CTFWeaponBaseGrenadeProj_InitGrenade = DynamicHook.FromConf(conf, "CTFWeaponBaseGrenadeProj::InitGrenade");
		dhook_CTFWeaponBase_CanAttack = DynamicHook.FromConf(conf, "CTFWeaponBase::CanAttack");
		dhook_CTFSniperRifle_CanFireCriticalShot = DynamicHook.FromConf(conf, "CTFSniperRifle::CanFireCriticalShot");
		dhook_CTFWeaponBase_ApplyPostHitEffects = DynamicHook.FromConf(conf, "CTFWeaponBase::ApplyPostHitEffects");
		dhook_CTFWeaponBase_FireBullet = DynamicHook.FromConf(conf, "CTFWeaponBase::FireBullet");

		dhook_CTFPlayer_CanDisguise = DynamicDetour.FromConf(conf, "CTFPlayer::CanDisguise");
		dhook_CTFPlayer_CalculateMaxSpeed = DynamicDetour.FromConf(conf, "CTFPlayer::TeamFortress_CalculateMaxSpeed");
		dhook_CTFPlayer_AddToSpyKnife = DynamicDetour.FromConf(conf, "CTFPlayer::AddToSpyKnife");
		dhook_CTFProjectile_Arrow_BuildingHealingArrow = DynamicDetour.FromConf(conf, "CTFProjectile_Arrow::BuildingHealingArrow");
		dhook_CTFPlayer_RegenThink = DynamicDetour.FromConf(conf, "CTFPlayer::RegenThink");
		dhook_CTFPlayer_GiveAmmo = DynamicDetour.FromConf(conf, "CTFPlayer::GiveAmmo");
		dhook_CTFLunchBox_DrainAmmo = DynamicDetour.FromConf(conf, "CTFLunchBox::DrainAmmo");
		dhook_AI_CriteriaSet_AppendCriteria = DynamicDetour.FromConf(conf, "AI_CriteriaSet::AppendCriteria");
		dhook_CBaseObject_OnConstructionHit = DynamicDetour.FromConf(conf, "CBaseObject::OnConstructionHit");
		dhook_CBaseObject_CreateAmmoPack = DynamicDetour.FromConf(conf, "CBaseObject::CreateAmmoPack");
		dhook_CTFPlayerShared_AddToSpyCloakMeter = DynamicDetour.FromConf(conf, "CTFPlayerShared::AddToSpyCloakMeter");
		dhook_CWeaponMedigun_FindAndHealTargets = DynamicDetour.FromConf(conf, "CWeaponMedigun::FindAndHealTargets");
		dhook_CTFLunchBox_ApplyBiteEffects = DynamicDetour.FromConf(conf, "CTFLunchBox::ApplyBiteEffects");
		dhook_CTFPlayer_PickupWeaponFromOther = DynamicDetour.FromConf(conf, "CTFPlayer::PickupWeaponFromOther");
		dhook_CTFDroppedWeapon_ChargeLevelDegradeThink = DynamicDetour.FromConf(conf, "CTFDroppedWeapon::ChargeLevelDegradeThink");
		dhook_CTFPlayer_ApplyPunchImpulseX = DynamicDetour.FromConf(conf, "CTFPlayer::ApplyPunchImpulseX");
		dhook_CTFPlayer_ApplyPushFromDamage = DynamicDetour.FromConf(conf, "CTFPlayer::ApplyPushFromDamage");
		dhook_CTFPlayer_ApplyAbsVelocityImpulse = DynamicDetour.FromConf(conf, "CTFPlayer::ApplyAbsVelocityImpulse");
		dhook_CTFProjectile_EnergyRing_ShouldPenetrate = DynamicDetour.FromConf(conf, "CTFProjectile_EnergyRing::ShouldPenetrate");

		// load these from sm gamedata, the reverts gamedata holds the function definitions
		GameData smconf = new GameData("sm-tf2.games");
		if (smconf == null) SetFailState("Failed to load sm-tf2.games conf");
		dhook_CTFPlayerShared_StunPlayer = DynamicDetour.FromConf(smconf, "CTFPlayerShared::StunPlayer");
		dhook_CTFPlayerShared_AddCond = DynamicDetour.FromConf(smconf, "CTFPlayerShared::AddCond");
		dhook_CTFPlayerShared_RemoveCond = DynamicDetour.FromConf(smconf, "CTFPlayerShared::RemoveCond");
		delete smconf;

		#define VALIDATE_OFFSET(%1) hook_fail |= ValidateOffset(#%1, %1)

		CTakeDamageInfo_m_hWeapon = view_as<Address>(GameConfGetOffset(conf, "CTakeDamageInfo.m_hWeapon"));
		CTakeDamageInfo_m_flDamage = view_as<Address>(GameConfGetOffset(conf, "CTakeDamageInfo.m_flDamage"));
		CTakeDamageInfo_m_bitsDamageType = view_as<Address>(GameConfGetOffset(conf, "CTakeDamageInfo.m_bitsDamageType"));
		CTakeDamageInfo_m_iDamageCustom = view_as<Address>(GameConfGetOffset(conf, "CTakeDamageInfo.m_iDamageCustom"));

		VALIDATE_OFFSET(CTakeDamageInfo_m_hWeapon);
		VALIDATE_OFFSET(CTakeDamageInfo_m_flDamage);
		VALIDATE_OFFSET(CTakeDamageInfo_m_bitsDamageType);
		VALIDATE_OFFSET(CTakeDamageInfo_m_iDamageCustom);

		// EntData offsets
		CBaseObject_m_flHealth = DeriveOffsetFromEntProp("CBaseObject", "m_bHasSapper", conf, "m_flHealth");
		CObjectSentrygun_m_flShieldFadeTime = DeriveOffsetFromEntProp("CObjectSentrygun", "m_nShieldLevel", conf, "m_flShieldFadeTime");
		CTFPlayerShared_m_flFeignDeathEnd = DeriveOffsetFromEntProp("CTFPlayer", "m_bFeignDeathReady", conf, "m_flFeignDeathEnd");
		CTFLunchBox_m_hThrownPowerUp = DeriveOffsetFromEntProp("CTFLunchBox", "m_bBroken", conf, "m_hThrownPowerUp");
		CTFWeaponBase_m_bCurrentAttackIsDuringDemoCharge = DeriveOffsetFromEntProp("CTFWeaponBase", "m_flReloadPriorNextFire", conf, "m_bCurrentAttackIsDuringDemoCharge");
		CTFPlayerShared_m_fEnergyDrinkConsumeRate = DeriveOffsetFromEntProp("CTFPlayer", "m_flInvisChangeCompleteTime", conf, "m_fEnergyDrinkConsumeRate");
		CTFStunBall_m_flCreationTime = DeriveOffsetFromEntProp("CTFStunBall", "m_iType", conf, "m_flCreationTime");
		CTFPlayer_m_bIsTeleportingUsingEurekaEffect = DeriveOffsetFromEntProp("CTFPlayer", "m_flKartNextAvailableBoost", conf, "m_bIsTeleportingUsingEurekaEffect");
		CTFPlayer_m_eEurekaTeleportTarget = DeriveOffsetFromEntProp("CTFPlayer", "m_flHandScale", conf, "m_eEurekaTeleportTarget");
		CWeaponMedigun_m_flReleaseStartedAt = DeriveOffsetFromEntProp("CWeaponMedigun", "m_flChargeLevel", conf, "m_flReleaseStartedAt");
		CWeaponMedigun_m_bAttack2Down = DeriveOffsetFromEntProp("CWeaponMedigun", "m_nChargeResistType", conf, "m_bAttack2Down");
		CWeaponMedigun_m_flEndResistCharge = DeriveOffsetFromEntProp("CWeaponMedigun", "m_nChargeResistType", conf, "m_flEndResistCharge");
		CTFPlayer_m_flTauntNextStartTime = DeriveOffsetFromEntProp("CTFPlayer", "m_iSpawnCounter", conf, "m_flTauntNextStartTime");

		delete conf;
	}

#if defined MEMORY_PATCHES
	if (g_bPatchesAvailable) {
		conf = new GameData("memorypatch_reverts");

		if (conf == null) {
			g_bPatchesAvailable = false;
			LogError("Failed to load memorypatch_reverts.txt conf!");
		}

		if (g_bPatchesAvailable) {
			patch_RevertDragonsFury_CenterHitForBonusDmg = MemoryPatch.CreateFromConf(conf, "CTFProjectile_BallOfFire::Burn_SkipCenterHitRequirement");
			patch_RevertFlamethrowers_Density_DmgScale = MemoryPatch.CreateFromConf(conf, "CTFFlameManager::GetFlameDamageScale_SkipDensityClampingFlameDamage");
			patch_RevertFlamethrowers_Density_OnCollide = MemoryPatch.CreateFromConf(conf, "CTFFlameManager::OnCollide_SkipDensityClampingFlameDamage");
			patch_RevertMadMilk_ChgFloatAddr = MemoryPatch.CreateFromConf(conf, "CTFWeaponBase::ApplyOnHitAttributes_Milk_HealAmount");
			patch_RevertIronBomber_PipeHitbox = MemoryPatch.CreateFromConf(conf, "CTFWeaponBaseGun::FirePipeBomb_IronBomberHitboxRevert");
			if (operatingSystem == WINDOWS) {
				patch_RevertWranglerSpreadCone_X = MemoryPatch.CreateFromConf(conf, "CObjectSentrygun::Fire_2DegreeConeX");
				patch_RevertWranglerSpreadCone_Y = MemoryPatch.CreateFromConf(conf, "CObjectSentrygun::Fire_2DegreeConeY");
				patch_RevertWranglerSpreadCone_Z = MemoryPatch.CreateFromConf(conf, "CObjectSentrygun::Fire_2DegreeConeZ");
			} else {
				patch_RevertWranglerSpreadCone_SSE = MemoryPatch.CreateFromConf(conf, "CObjectSentrygun::Fire_2DegreeConeSSE");
			}
			patch_RevertSteakCapValue = MemoryPatch.CreateFromConf(conf, "CTFPlayer::TeamFortress_CalculateMaxSpeed_SteakCapValue");
			patch_RevertSteakBoostValue = MemoryPatch.CreateFromConf(conf, "CTFPlayer::TeamFortress_CalculateMaxSpeed_SteakBoostValue");

			patch_DroppedWeapon = MemoryPatch.CreateFromConf(conf, "CTFPlayer::DropAmmoPack");
			dhook_CTFDroppedWeapon_Create = DynamicDetour.FromConf(conf, "CTFDroppedWeapon::Create");
			dhook_CTFAmmoPack_MakeHolidayPack = DynamicDetour.FromConf(conf, "CTFAmmoPack::MakeHolidayPack");

			MadMilk_PatchOffset = view_as<Address>(conf.GetOffset("MadMilk_PatchOffset"));
			SteakCap_PatchOffset = view_as<Address>(conf.GetOffset("SteakCap_PatchOffset"));
			SteakBoost_PatchOffset = view_as<Address>(conf.GetOffset("SteakBoost_PatchOffset"));

			VALIDATE_OFFSET(MadMilk_PatchOffset);
			VALIDATE_OFFSET(SteakCap_PatchOffset);
			VALIDATE_OFFSET(SteakBoost_PatchOffset);

			if (operatingSystem == WINDOWS) {
				Wrangler_PatchOffset_X = view_as<Address>(conf.GetOffset("Wrangler_PatchOffset_X"));
				Wrangler_PatchOffset_Y = view_as<Address>(conf.GetOffset("Wrangler_PatchOffset_Y"));
				Wrangler_PatchOffset_Z = view_as<Address>(conf.GetOffset("Wrangler_PatchOffset_Z"));
				VALIDATE_OFFSET(Wrangler_PatchOffset_X);
				VALIDATE_OFFSET(Wrangler_PatchOffset_Y);
				VALIDATE_OFFSET(Wrangler_PatchOffset_Z);
			} else {
				Wrangler_PatchOffset_SSE = view_as<Address>(conf.GetOffset("Wrangler_PatchOffset_SSE"));
				VALIDATE_OFFSET(Wrangler_PatchOffset_SSE);
			}
		}

		delete conf;
	}
#endif

	{
		conf = LoadGameConfigFile("sdkhooks.games");

		if (conf == null) SetFailState("Failed to load sdkhooks conf");

		StartPrepSDKCall(SDKCall_Entity);
		PrepSDKCall_SetFromConf(conf, SDKConf_Virtual, "GetMaxHealth");
		PrepSDKCall_SetReturnInfo(SDKType_PlainOldData, SDKPass_Plain);
		sdkcall_GetMaxHealth = EndPrepSDKCall();

		delete conf;
	}

	// this is done this way so all failures are logged simultaneously rather than one by one
	// helps for fixing update breakage
	#define VALIDATE_HANDLE(%1) hook_fail |= ValidateHandle(#%1, %1)
	#define VALIDATE_PATCH(%1) hook_fail |= ValidatePatch(#%1, %1)

	VALIDATE_HANDLE(sdkcall_JarExplode);
	VALIDATE_HANDLE(sdkcall_GetMaxHealth);
	VALIDATE_HANDLE(sdkcall_CTFWeaponBaseGun_GetProjectileDamage);
	VALIDATE_HANDLE(sdkcall_CTFWeaponBaseGun_GetWeaponSpread);
	VALIDATE_HANDLE(sdkcall_CTFSniperRifle_SniperRifleChargeRateMod);
	VALIDATE_HANDLE(sdkcall_CTFWeaponBase_SecondaryAttack);
	VALIDATE_HANDLE(sdkcall_CTFPlayer_ApplyAbsVelocityImpulse);

	VALIDATE_HANDLE(dhook_CTFWeaponBase_PrimaryAttack);
	VALIDATE_HANDLE(dhook_CTFWeaponBase_SecondaryAttack);
	VALIDATE_HANDLE(dhook_CTFBaseRocket_GetRadius);
	VALIDATE_HANDLE(dhook_CTFPowerup_MyTouch);
	VALIDATE_HANDLE(dhook_CBaseObject_OnWrenchHit);
	VALIDATE_HANDLE(dhook_CTFSniperRifle_SniperRifleChargeRateMod);
	VALIDATE_HANDLE(dhook_CBaseObject_StartBuilding);
	VALIDATE_HANDLE(dhook_CBaseObject_Construct);
	VALIDATE_HANDLE(dhook_CTFMinigun_GetProjectileDamage);
	VALIDATE_HANDLE(dhook_CTFMinigun_GetWeaponSpread);
	VALIDATE_HANDLE(dhook_CBaseCombatWeapon_ItemPostFrame);
	VALIDATE_HANDLE(dhook_CTFRevolver_CanFireCriticalShot);
	VALIDATE_HANDLE(dhook_CTFStunBall_ApplyBallImpactEffectOnVictim);
	VALIDATE_HANDLE(dhook_CTFWeaponBaseGrenadeProj_GetEnemy);
	VALIDATE_HANDLE(dhook_CTFWeaponBaseMelee_GetMeleeDamage);
	VALIDATE_HANDLE(dhook_CTFProjectile_HealingBolt_ImpactTeamPlayer);
	VALIDATE_HANDLE(dhook_CBaseObject_Command_Repair);
	VALIDATE_HANDLE(dhook_CTFWeaponBase_WeaponReset);
	VALIDATE_HANDLE(dhook_CTFPlayer_Event_KilledOther);
	VALIDATE_HANDLE(dhook_CTFPlayer_TakeHealth);
	VALIDATE_HANDLE(dhook_CTFWeaponBase_GetSpeedMod);
	VALIDATE_HANDLE(dhook_CTFGameRules_PlayerMayCapturePoint);
	VALIDATE_HANDLE(dhook_CTFWeaponBaseGrenadeProj_InitGrenade);
	VALIDATE_HANDLE(dhook_CTFWeaponBase_CanAttack);
	VALIDATE_HANDLE(dhook_CTFSniperRifle_CanFireCriticalShot);
	VALIDATE_HANDLE(dhook_CTFWeaponBase_ApplyPostHitEffects);
	VALIDATE_HANDLE(dhook_CTFWeaponBase_FireBullet);

	VALIDATE_HANDLE(dhook_CTFPlayer_CanDisguise);
	VALIDATE_HANDLE(dhook_CTFPlayer_CalculateMaxSpeed);
	VALIDATE_HANDLE(dhook_CTFPlayer_AddToSpyKnife);
	VALIDATE_HANDLE(dhook_CTFProjectile_Arrow_BuildingHealingArrow);
	VALIDATE_HANDLE(dhook_CTFPlayer_RegenThink);
	VALIDATE_HANDLE(dhook_CTFPlayer_GiveAmmo);
	VALIDATE_HANDLE(dhook_CTFLunchBox_DrainAmmo);
	VALIDATE_HANDLE(dhook_AI_CriteriaSet_AppendCriteria);
	VALIDATE_HANDLE(dhook_CBaseObject_OnConstructionHit);
	VALIDATE_HANDLE(dhook_CBaseObject_CreateAmmoPack);
	VALIDATE_HANDLE(dhook_CTFPlayerShared_AddToSpyCloakMeter);
	VALIDATE_HANDLE(dhook_CWeaponMedigun_FindAndHealTargets);
	VALIDATE_HANDLE(dhook_CTFLunchBox_ApplyBiteEffects);
	VALIDATE_HANDLE(dhook_CTFPlayer_PickupWeaponFromOther);
	VALIDATE_HANDLE(dhook_CTFDroppedWeapon_ChargeLevelDegradeThink);
	VALIDATE_HANDLE(dhook_CTFPlayerShared_StunPlayer);
	VALIDATE_HANDLE(dhook_CTFPlayerShared_AddCond);
	VALIDATE_HANDLE(dhook_CTFPlayerShared_RemoveCond);
	VALIDATE_HANDLE(dhook_CTFPlayer_ApplyPunchImpulseX);
	VALIDATE_HANDLE(dhook_CTFPlayer_ApplyPushFromDamage);
	VALIDATE_HANDLE(dhook_CTFPlayer_ApplyAbsVelocityImpulse);
	VALIDATE_HANDLE(dhook_CTFProjectile_EnergyRing_ShouldPenetrate);

#if defined MEMORY_PATCHES
	if (g_bPatchesAvailable) {
		VALIDATE_PATCH(patch_RevertDragonsFury_CenterHitForBonusDmg);
		VALIDATE_PATCH(patch_RevertFlamethrowers_Density_DmgScale);
		VALIDATE_PATCH(patch_RevertFlamethrowers_Density_OnCollide);
		VALIDATE_PATCH(patch_RevertMadMilk_ChgFloatAddr);
		VALIDATE_PATCH(patch_RevertIronBomber_PipeHitbox);
		if (operatingSystem == WINDOWS) {
			VALIDATE_PATCH(patch_RevertWranglerSpreadCone_X);
			VALIDATE_PATCH(patch_RevertWranglerSpreadCone_Y);
			VALIDATE_PATCH(patch_RevertWranglerSpreadCone_Z);
		} else {
			VALIDATE_PATCH(patch_RevertWranglerSpreadCone_SSE);
		}
		VALIDATE_PATCH(patch_RevertSteakCapValue);
		VALIDATE_PATCH(patch_RevertSteakBoostValue);

		VALIDATE_PATCH(patch_DroppedWeapon);
		VALIDATE_HANDLE(dhook_CTFDroppedWeapon_Create);
		VALIDATE_HANDLE(dhook_CTFAmmoPack_MakeHolidayPack);
	}
#endif

	if (hook_fail) {
		LogError("Failed to load dhooks, sdkcalls or patches");
	}

	dhook_CTFPlayer_CanDisguise.Enable(Hook_Pre, DHookCallback_CTFPlayer_CanDisguise_Pre);
	dhook_CTFPlayer_CalculateMaxSpeed.Enable(Hook_Post, DHookCallback_CTFPlayer_CalculateMaxSpeed_Post);
	dhook_CTFPlayer_AddToSpyKnife.Enable(Hook_Pre, DHookCallback_CTFPlayer_AddToSpyKnife_Pre);
	dhook_CTFProjectile_Arrow_BuildingHealingArrow.Enable(Hook_Pre, DHookCallback_CTFProjectile_Arrow_BuildingHealingArrow_Pre);
	dhook_CTFProjectile_Arrow_BuildingHealingArrow.Enable(Hook_Post, DHookCallback_CTFProjectile_Arrow_BuildingHealingArrow_Post);
	dhook_CTFPlayer_RegenThink.Enable(Hook_Pre, DHookCallback_CTFPlayer_RegenThink_Pre);
	dhook_CTFPlayer_RegenThink.Enable(Hook_Post, DHookCallback_CTFPlayer_RegenThink_Post);
	dhook_CTFPlayer_GiveAmmo.Enable(Hook_Pre, DHookCallback_CTFPlayer_GiveAmmo_Pre);
	dhook_CTFLunchBox_DrainAmmo.Enable(Hook_Pre, DHookCallback_CTFLunchBox_DrainAmmo_Pre);
	dhook_AI_CriteriaSet_AppendCriteria.Enable(Hook_Pre, DHookCallback_AI_CriteriaSet_AppendCriteria_Pre);
	dhook_CBaseObject_OnConstructionHit.Enable(Hook_Pre, DHookCallback_CBaseObject_OnConstructionHit_Pre);
	dhook_CBaseObject_CreateAmmoPack.Enable(Hook_Pre, DHookCallback_CBaseObject_CreateAmmoPack_Pre);
	dhook_CTFPlayerShared_AddToSpyCloakMeter.Enable(Hook_Pre, DHookCallback_CTFPlayerShared_AddToSpyCloakMeter_Pre);
	dhook_CWeaponMedigun_FindAndHealTargets.Enable(Hook_Pre, DHookCallback_CWeaponMedigun_FindAndHealTargets_Pre);
	dhook_CTFLunchBox_ApplyBiteEffects.Enable(Hook_Pre, DHookCallback_CTFLunchBox_ApplyBiteEffects_Pre);
	dhook_CTFPlayer_PickupWeaponFromOther.Enable(Hook_Post, DHookCallback_CTFPlayer_PickupWeaponFromOther_Post);
	dhook_CTFDroppedWeapon_ChargeLevelDegradeThink.Enable(Hook_Pre, DHookCallback_CTFDroppedWeapon_ChargeLevelDegradeThink_Pre);
	dhook_CTFPlayerShared_StunPlayer.Enable(Hook_Pre, DHookCallback_CTFPlayerShared_StunPlayer_Pre);
	dhook_CTFPlayerShared_AddCond.Enable(Hook_Pre, DHookCallback_CTFPlayerShared_AddCond_Pre);
	dhook_CTFPlayerShared_RemoveCond.Enable(Hook_Pre, DHookCallback_CTFPlayerShared_RemoveCond_Pre);
	dhook_CTFPlayer_ApplyPunchImpulseX.Enable(Hook_Pre, DHookCallback_CTFPlayer_ApplyPunchImpulseX_Pre);
	dhook_CTFPlayer_ApplyPushFromDamage.Enable(Hook_Pre, DHookCallback_CTFPlayer_ApplyPushFromDamage_Pre);
	dhook_CTFPlayer_ApplyAbsVelocityImpulse.Enable(Hook_Pre, DHookCallback_CTFPlayer_ApplyAbsVelocityImpulse_Pre);
	dhook_CTFProjectile_EnergyRing_ShouldPenetrate.Enable(Hook_Pre, DHookCallback_CTFProjectile_EnergyRing_ShouldPenetrate_Pre);

#if defined MEMORY_PATCHES
	if (g_bPatchesAvailable) {
		dhook_CTFDroppedWeapon_Create.Enable(Hook_Pre, DHookCallback_CTFDroppedWeapon_Create);
		dhook_CTFAmmoPack_MakeHolidayPack.Enable(Hook_Pre, DHookCallback_CTFAmmoPack_MakeHolidayPack);
	}
#endif

	team_round_timer_entity = -1;
	playing_mvm = false;
	forcing_sticky_detonate = false;

	for (idx = 1; idx <= MaxClients; idx++) {
		if (IsClientConnected(idx)) OnClientConnected(idx);
		if (IsClientInGame(idx)) {
			OnClientPutInServer(idx);
			if (IsPlayerAlive(idx)) CacheWeapons(idx, false);
		}
	}

	for (idx = MaxClients + 1; idx < MAX_NETWORKED_ENTITIES; idx++) {
		if (IsValidEntity(idx)) {
			GetEntityClassname(idx, tmp, sizeof(tmp));
			OnEntityCreated(idx, tmp);
		}
	}
}


#if defined MEMORY_PATCHES
public void OnDroppedWeaponCvarChange(ConVar convar, const char[] oldValue, const char[] newValue) {
	SetConVarMaybe(cvar_ref_tf_dropped_weapon_lifetime, "0", convar.BoolValue);
	if (convar.BoolValue) {
		patch_DroppedWeapon.Enable();
	} else {
		patch_DroppedWeapon.Disable();
	}
}
#endif

public void OnShortstopShoveCvarChange(ConVar convar, const char[] oldValue, const char[] newValue) {
	UpdateShortstopDescription();
}

void UpdateShortstopDescription() {
	int i = Wep_Shortstop;
	char shove_str[] = "_Shove";

	for (int j = 0; j <= items[i].num_variants; j++) {
		if (cvar_enable_shortstop_shove.BoolValue) {
			if (StrContains(items_desc[i][j], shove_str) == -1) {
				Format(items_desc[i][j], sizeof(items_desc[][]), "%s%s", items_desc[i][j], shove_str);
			}
		} else {
			ReplaceString(items_desc[i][j], sizeof(items_desc[][]), shove_str, "");
		}
	}
}

public void OnStickyTauntDetonateCvarChange(ConVar convar, const char[] oldValue, const char[] newValue) {
	UpdateStickyLauncherDescription();
}

void UpdateStickyLauncherDescription() {
	int i = Feat_Stickybomb;
	char taunt_detonate_str[] = "_Taunt_Detonate";

	for (int j = 0; j <= items[i].num_variants; j++) {
		if (cvar_sticky_taunt_detonate.BoolValue) {
			if (StrContains(items_desc[i][j], taunt_detonate_str) == -1) {
				Format(items_desc[i][j], sizeof(items_desc[][]), "%s%s", items_desc[i][j], taunt_detonate_str);
			}
		} else {
			ReplaceString(items_desc[i][j], sizeof(items_desc[][]), taunt_detonate_str, "");
		}
	}
}

public void OnConfigsExecuted() {
#if defined MEMORY_PATCHES
	if (g_bPatchesAvailable) {
		ToggleMemoryPatchReverts(ItemIsEnabled(Wep_DragonFury), Wep_DragonFury);
		ToggleMemoryPatchReverts(ItemIsEnabled(Feat_Flamethrower), Feat_Flamethrower);
		ToggleMemoryPatchReverts(ItemIsEnabled(Wep_MadMilk), Wep_MadMilk);
		ToggleMemoryPatchReverts(ItemIsEnabled(Wep_IronBomber), Wep_IronBomber);
		ToggleMemoryPatchReverts(ItemIsEnabled(Wep_Wrangler), Wep_Wrangler);
		ToggleMemoryPatchReverts(ItemIsEnabled(Wep_BuffaloSteak), Wep_BuffaloSteak);
		OnDroppedWeaponCvarChange(cvar_dropped_weapon_enable, "0", "0");
	}
#endif
	UpdateStickyLauncherDescription();
	UpdateShortstopDescription();
}

bool ValidateOffset(const char[] name, any offset) {
	if (offset == -1) {
		LogError("Failed to load %s offset", name);
		return true;
	}
	return false;
}

/**
 * Derive a member offset from an EntProp via gamedata
 * @param cls		ServerClass name
 * @param prop		EntProp name
 * @param conf		Valid gamedata handle
 * @param member	Member name, used for gamedata entry
*/
int DeriveOffsetFromEntProp(const char[] cls, const char[] prop, const GameData conf, const char[] member) {
	char entry[128];
	int offset = FindSendPropInfo(cls, prop);
	if (offset != -1) {
		Format(entry, sizeof(entry), "%s.%s-%s", cls, prop, member);

		int conf_offset = conf.GetOffset(entry);
		if (conf_offset != -1) {
			// Prop first, subtract
			//LogMessage("subtracting %d from %s for %s", conf_offset, prop, member);
			offset -= conf_offset;
		}
		else {
			Format(entry, sizeof(entry), "%s.%s-%s", cls, member, prop);

			conf_offset = conf.GetOffset(entry);
			if (conf_offset != -1) {
				// Member first, add
				//LogMessage("adding %d to %s for %s", conf_offset, prop, member);
				offset += conf_offset;
			}
			else {
				LogError("Failed to get offset for %s (class %s, prop %s)", member, cls, prop);
			}
		}
	}
	else {
		LogError("Failed to find prop %s.%s for %s", cls, prop, member);
	}
	return offset;
}

bool ValidateHandle(const char[] name, Handle handle) {
	if (handle == null) {
		LogError("Failed to create %s", name);
		return true;
	}
	return false;
}

#if defined MEMORY_PATCHES
bool ValidatePatch(const char[] name, MemoryPatch patch) {
	if (ValidateAndNullCheck(patch) == false) {
		LogError("Failed to create %s", name);
		return true;
	}
	return false;
}

bool ValidateAndNullCheck(MemoryPatch patch) {
	return patch != null && patch.Validate();
}

void OnMemPatchCvarChanged(ConVar cvar, const char[] oldValue, const char[] newValue) {
	for (int item = 0; item < NUM_ITEMS; item++) {
		if (cvar == items[item].cvar) {
			ToggleMemoryPatchReverts(ItemIsEnabled(item), item);
			return;
		}
	}
}

void ToggleMemoryPatchReverts(bool enable, int wep_enum) {
	switch (wep_enum) {
		case Wep_DragonFury: {
			if (enable && GetItemVariant(Wep_DragonFury) == 0) {
				patch_RevertDragonsFury_CenterHitForBonusDmg.Enable();
			} else {
				patch_RevertDragonsFury_CenterHitForBonusDmg.Disable();
			}
		}
		case Feat_Flamethrower: {
			if (enable) {
				patch_RevertFlamethrowers_Density_DmgScale.Enable();
				patch_RevertFlamethrowers_Density_OnCollide.Enable();
			} else {
				patch_RevertFlamethrowers_Density_DmgScale.Disable();
				patch_RevertFlamethrowers_Density_OnCollide.Disable();
			}
		}
		case Wep_MadMilk: {
			if (enable) {
				if (patch_RevertMadMilk_ChgFloatAddr.Enable()) {
					StoreToAddress(patch_RevertMadMilk_ChgFloatAddr.Address + MadMilk_PatchOffset, GetAddressOfCell(g_flMadMilkHealTarget), NumberType_Int32);
				}
			} else {
				patch_RevertMadMilk_ChgFloatAddr.Disable();
			}
		}
		case Wep_IronBomber: {
			if (enable) {
				patch_RevertIronBomber_PipeHitbox.Enable();
			} else {
				patch_RevertIronBomber_PipeHitbox.Disable();
			}
		}
		case Wep_Wrangler: {
			if (enable && GetItemVariant(Wep_Wrangler) == 2) {
				if (operatingSystem == WINDOWS) {
					if (patch_RevertWranglerSpreadCone_X.Enable()) {
						StoreToAddress(patch_RevertWranglerSpreadCone_X.Address + Wrangler_PatchOffset_X, g_flWranglerSpreadTarget, NumberType_Int32);
					}
					if (patch_RevertWranglerSpreadCone_Y.Enable()) {
						StoreToAddress(patch_RevertWranglerSpreadCone_Y.Address + Wrangler_PatchOffset_Y, g_flWranglerSpreadTarget, NumberType_Int32);
					}
					if (patch_RevertWranglerSpreadCone_Z.Enable()) {
						StoreToAddress(patch_RevertWranglerSpreadCone_Z.Address + Wrangler_PatchOffset_Z, g_flWranglerSpreadTarget, NumberType_Int32);
					}
				} else {
					if (patch_RevertWranglerSpreadCone_SSE.Enable()) {
						StoreToAddress(patch_RevertWranglerSpreadCone_SSE.Address + Wrangler_PatchOffset_SSE, GetAddressOfCell(g_flWranglerSpreadTarget), NumberType_Int32);
					}
				}
			} else {
				if (operatingSystem == WINDOWS) {
					patch_RevertWranglerSpreadCone_X.Disable();
					patch_RevertWranglerSpreadCone_Y.Disable();
					patch_RevertWranglerSpreadCone_Z.Disable();
				} else {
					patch_RevertWranglerSpreadCone_SSE.Disable();
				}
			}
		}
		case Wep_BuffaloSteak: {
			if (enable) {
				if (patch_RevertSteakBoostValue.Enable()) {
					StoreToAddress(patch_RevertSteakBoostValue.Address + SteakBoost_PatchOffset, GetAddressOfCell(g_flSteakBoostTarget), NumberType_Int32);
				}
				if (GetItemVariant(Wep_BuffaloSteak) == 1) {
					if (patch_RevertSteakCapValue.Enable()) {
						StoreToAddress(patch_RevertSteakCapValue.Address + SteakCap_PatchOffset, GetAddressOfCell(g_flSteakCapTarget), NumberType_Int32);
					}
				} else {
					patch_RevertSteakCapValue.Disable();
				}
			} else {
				patch_RevertSteakCapValue.Disable();
				patch_RevertSteakBoostValue.Disable();
			}
		}
	}
}
#endif

public void OnMapStart() {
	PrecacheSound("misc/banana_slip.wav");
	PrecacheScriptSound("BaseCombatCharacter.AmmoPickup");
	PrecacheScriptSound("Jar.Explode");
	PrecacheScriptSound("Player.ResistanceLight");
	PrecacheScriptSound("Weapon_BarretsArm.Shot");
	PrecacheParticleSystem("doublejump_puff_alt");
	PrecacheParticleSystem("dxhr_arm_muzzleflash");
	PrecacheParticleSystem("peejar_impact_small");

	playing_mvm = GameRules_GetProp("m_bPlayingMannVsMachine", 1) != 0;

	dhook_CTFGameRules_PlayerMayCapturePoint.HookGamerules(Hook_Pre, DHookCallback_CTFGameRules_PlayerMayCapturePoint_Pre);
	dhook_CTFGameRules_PlayerMayCapturePoint.HookGamerules(Hook_Post, DHookCallback_CTFGameRules_PlayerMayCapturePoint_Post);
}

public void OnGameFrame() {
	int idx;
	char class[64];
	//float cloak;
	int weapon;
	int ammo;
	int clip;
	//int ent;
	float timer;
	float pos1[3];
	//float pos2[3];
	//float maxs[3];
	//float mins[3];
	float hype;
	int airdash_value;
	int airdash_limit_old;
	int airdash_limit_new;
	int effects;

	frame++;

	// run every frame
	if (frame % 1 == 0) {
		for (idx = 1; idx <= MaxClients; idx++) {
			if (
				IsClientInGame(idx) &&
				IsPlayerAlive(idx)
			) {
				{
					// respawn to apply attribs

					// if (players[idx].respawn > 0) {
					// 	if ((players[idx].respawn + 2) == GetGameTickCount()) {
					// 		TF2_RespawnPlayer(idx);
					// 		players[idx].respawn = 0;

					// 		PrintToChat(idx, "[SM] Revert changes have been applied");
					// 	}

					// 	continue;
					// }
				}

				if (TF2_GetPlayerClass(idx) == TFClass_Scout) {
					{
						// extra jump stuff (atomizer/sodapop)
						// truly a work of art

						airdash_limit_old = cvar_ref_tf_scout_air_dash_count.IntValue; // multijumps allowed by game
						airdash_limit_new = airdash_limit_old; // multijumps we want to allow

						airdash_value = GetEntProp(idx, Prop_Send, "m_iAirDash");

						weapon = GetEntPropEnt(idx, Prop_Send, "m_hActiveWeapon");
						if (weapon > 0) {
							airdash_limit_old = TF2Attrib_HookValueInt(airdash_limit_old, "air_dash_count", weapon);
							airdash_limit_new = airdash_limit_old;

							if (
								airdash_limit_old >= 2 &&
								airdash_value == 1 && // only blocks the 3rd jump, not the 1st or 2nd
								(GetGameTime() - players[idx].weapon_switch_time) < 0.7
							) {
								airdash_limit_old = 1;

								if (!ItemIsEnabled(Wep_Atomizer)) {
									airdash_limit_new = 1;
								}
							}
						}

						if (
							GetItemVariant(Wep_Atomizer) == 0 &&
							player_weapons[idx][Wep_Atomizer]
						) {
							airdash_limit_new++;
						}

						if (TF2_IsPlayerInCondition(idx, TFCond_CritHype)) {
							airdash_limit_old = 5;

							if (GetItemVariant(Wep_SodaPopper) != 1) {
								airdash_limit_new = 5;
							}
						}

						if (TF2_IsPlayerInCondition(idx, TFCond_HalloweenSpeedBoost)) {
							airdash_limit_old = 999;
							airdash_limit_new = 999;
						}

						if (airdash_value > players[idx].scout_airdash_value) {
							// airdash happened this frame
							players[idx].scout_airdash_count++;

							bool show_smoke = false;
							if (
								GetItemVariant(Wep_Atomizer) == 0 &&
								airdash_limit_new == 2
							) {
								// show smoke on double jumps too
								show_smoke = true;

								// self-damage
								if (players[idx].scout_airdash_count == 2) {
									SDKHooks_TakeDamage(idx, idx, idx, 10.0, (DMG_BULLET|DMG_PREVENT_PHYSICS_FORCE), -1, NULL_VECTOR, NULL_VECTOR);
								}
							}

							if (
								players[idx].scout_airdash_count >= 2 &&
								airdash_limit_new >= 2 &&
								airdash_limit_new > airdash_limit_old
							) {
								// play effects if the game doesn't do it
								show_smoke = true;
								EmitSoundToAll("misc/banana_slip.wav", idx, SNDCHAN_AUTO, 30, (SND_CHANGEVOL|SND_CHANGEPITCH), 1.0, 100);
							}

							if (show_smoke) {
								// emit purple smoke (still shows white smoke too but good enough for now)
								GetEntPropVector(idx, Prop_Send, "m_vecOrigin", pos1);
								ParticleShowSimple("doublejump_puff_alt", pos1);
							}
						}
						else if (GetEntityFlags(idx) & FL_ONGROUND) {
							players[idx].scout_airdash_count = 0;
							players[idx].fan_jump_used = false;
						}

						if (players[idx].scout_airdash_count >= 1) {
							if (
								airdash_value >= airdash_limit_old &&
								players[idx].scout_airdash_count < airdash_limit_new
							) {
								airdash_value = airdash_limit_old - 1;
							}

							if (
								airdash_value < airdash_limit_old &&
								players[idx].scout_airdash_count >= airdash_limit_new
							) {
								airdash_value = airdash_limit_old;
							}
						}

						players[idx].scout_airdash_value = airdash_value;

						if (airdash_value != GetEntProp(idx, Prop_Send, "m_iAirDash")) {
							SetEntProp(idx, Prop_Send, "m_iAirDash", airdash_value);
						}
					}

					{
						// guillotine recharge

						if (ItemIsEnabled(Wep_Cleaver)) {
							weapon = GetPlayerWeaponSlot(idx, TFWeaponSlot_Secondary);

							if (weapon > 0) {
								GetEntityClassname(weapon, class, sizeof(class));

								if (StrEqual(class, "tf_weapon_cleaver")) {
									timer = GetEntPropFloat(weapon, Prop_Send, "m_flEffectBarRegenTime");

									if (
										timer > 0.0 &&
										players[idx].cleaver_regen_time > 0.0 &&
										(players[idx].cleaver_regen_time - timer) > 1.49 &&
										(players[idx].cleaver_regen_time - timer) < 1.51
									) {
										timer = players[idx].cleaver_regen_time;
										SetEntPropFloat(weapon, Prop_Send, "m_flEffectBarRegenTime", timer);
									}

									players[idx].cleaver_regen_time = timer;
								}
							}
						}
					}

					{
						// sandman recharge

						if (ItemIsEnabled(Wep_Sandman)) {
							weapon = GetPlayerWeaponSlot(idx, TFWeaponSlot_Melee);

							if (weapon > 0) {
								GetEntityClassname(weapon, class, sizeof(class));

								if (StrEqual(class, "tf_weapon_bat_wood")) {
									timer = GetEntPropFloat(weapon, Prop_Send, "m_flEffectBarRegenTime");

									if (timer > 0.0) {
										// m_flEffectBarRegenTime is the timestamp whenever the recharge is complete
										// nudge the timestamp to get our desired recharge time using the following formula:
										// new time = old time / ( 1 - nudge constant )
										// here the desired recharge time is 15 seconds, old time 10 seconds and constant is 1/3
										// the nudge constant is the division by 3.0 below
										// => 10 / ( 1 - 1/3 ) = 15
										SetEntPropFloat(weapon, Prop_Send, "m_flEffectBarRegenTime", timer + GetGameFrameTime() / 3.0);
									}
								}
							}
						}
					}

					{
						// crit-a-cola damage taken minicrits

						if (
							GetItemVariant(Wep_CritCola) >= 2 &&
							player_weapons[idx][Wep_CritCola] &&
							TF2_IsPlayerInCondition(idx, TFCond_CritCola)
						) {
							TF2_AddCondition(idx, TFCond_MarkedForDeathSilent, 0.100, 0);
						}
					}

					{
						// sodapopper hype handling

						if (ItemIsEnabled(Wep_SodaPopper)) {
							weapon = GetEntPropEnt(idx, Prop_Send, "m_hActiveWeapon");

							if (weapon > 0) {
								GetEntityClassname(weapon, class, sizeof(class));

								if (StrEqual(class, "tf_weapon_soda_popper")) {
									if (
										GetItemVariant(Wep_SodaPopper) == 1 &&
										GetEntPropFloat(idx, Prop_Send, "m_flHypeMeter") >= 99.5
									) {
										players[idx].is_under_hype = true;
									}

									if (
										players[idx].is_under_hype == false &&
										TF2_IsPlayerInCondition(idx, TFCond_CritHype) == false &&
										GetEntProp(idx, Prop_Data, "m_nWaterLevel") <= 1 &&
										GetEntityMoveType(idx) == MOVETYPE_WALK
									) {
										// add hype according to speed
										hype = GetEntPropFloat(idx, Prop_Send, "m_flHypeMeter");

										GetEntPropVector(idx, Prop_Data, "m_vecVelocity", pos1);
										hype += GetVectorLength(pos1) * GetGameFrameTime() / cvar_ref_tf_scout_hype_mod.FloatValue;

										SetEntPropFloat(idx, Prop_Send, "m_flHypeMeter", clamp(hype, 0.0, 100.0));
									}
								}
							}

							// hype meter drain
							if (
								GetItemVariant(Wep_SodaPopper) == 1 &&
								players[idx].is_under_hype
							) {
								hype = GetEntPropFloat(idx, Prop_Send, "m_flHypeMeter");

								if (hype <= 0.0) {
									players[idx].is_under_hype = false;
								}
								else {
									// Apply minicrit condition
									bool has_lunchbox = player_weapons[idx][Wep_Bonk] || player_weapons[idx][Wep_CritCola];
									TF2_AddCondition(idx, has_lunchbox ? TFCond_CritHype : TFCond_CritCola, 0.100, 0);

									if (
										TF2_IsPlayerInCondition(idx, TFCond_CritCola) &&
										!has_lunchbox
									) {
										// allow mini-crit buff to last indefinitely
										SetEntPropFloat(idx, Prop_Send, "m_flEnergyDrinkMeter", 100.0);
									}

									if (TF2_IsPlayerInCondition(idx, TFCond_CritHype) == false) {
										hype -= GetGameFrameTime() * 0.75 * GetEntDataFloat(idx, CTFPlayerShared_m_fEnergyDrinkConsumeRate);
										SetEntPropFloat(idx, Prop_Send, "m_flHypeMeter", floatMax(hype, 0.0));
									}
								}
							}
						}
					}
				} else {
					// reset if player isn't scout
					players[idx].is_under_hype = false;
					players[idx].fan_jump_used = false;
				}

				if (TF2_GetPlayerClass(idx) == TFClass_Soldier) {
					{
						// beggars overload

						// overload is detected via rocket entity spawn/despawn and ammo change
						// pretty hacky but it works I guess

						weapon = GetPlayerWeaponSlot(idx, TFWeaponSlot_Primary);

						if (weapon > 0) {
							GetEntityClassname(weapon, class, sizeof(class));

							if (
								StrEqual(class, "tf_weapon_rocketlauncher") &&
								GetEntProp(weapon, Prop_Send, "m_iItemDefinitionIndex") == 730
							) {
								clip = GetEntProp(weapon, Prop_Send, "m_iClip1");
								ammo = GetEntProp(idx, Prop_Send, "m_iAmmo", 4, TF_AMMO_PRIMARY);

								if (
									GetItemVariant(Wep_Beggars) == 0 &&
									players[idx].beggars_ammo >= 3 &&
									clip == (players[idx].beggars_ammo - 1) &&
									rocket_create_entity == -1 &&
									(rocket_create_frame + 1) == GetGameTickCount() &&
									ammo > 0
								) {
									clip = (clip + 1);
									SetEntProp(weapon, Prop_Send, "m_iClip1", clip);
									SetEntProp(idx, Prop_Send, "m_iAmmo", (ammo - 1), 4, TF_AMMO_PRIMARY);
								}

								players[idx].beggars_ammo = clip;
							}
						}
					}
				}

				if (TF2_GetPlayerClass(idx) == TFClass_Pyro) {
					// release phlog has no rage earn cooldown
					if (
						GetItemVariant(Wep_Phlogistinator) == 1 &&
						TF2_IsPlayerInCondition(idx, TFCond_CritMmmph) &&
						GetEntPropFloat(idx, Prop_Send, "m_flRageMeter") <= 0.0
					) {
						SetEntPropFloat(idx, Prop_Send, "m_flNextRageEarnTime", GetGameTime());
					}
				}

				if (TF2_GetPlayerClass(idx) == TFClass_Heavy) {
					{
						// buffalo steak damage taken minicrits

						if (
							GetItemVariant(Wep_BuffaloSteak) >= 1 &&
							player_weapons[idx][Wep_BuffaloSteak] &&
							TF2_IsPlayerInCondition(idx, TFCond_CritCola)
						) {
							TF2_AddCondition(idx, TFCond_MarkedForDeathSilent, 0.100, 0);
						}
					}
				}

				if (TF2_GetPlayerClass(idx) == TFClass_Medic) {
					{
						weapon = GetPlayerWeaponSlot(idx, TFWeaponSlot_Secondary);

						if (weapon > 0) {
							GetEntityClassname(weapon, class, sizeof(class));

							if (StrEqual(class, "tf_weapon_medigun")) {

								// amputator prevent uber on taunt
								if (
									GetItemVariant(Wep_Amputator) == 1 &&
									players[idx].medic_amputator_current_uber >= 0.0
								) {
									SetEntPropFloat(weapon, Prop_Send, "m_flChargeLevel", players[idx].medic_amputator_current_uber);
								}

								// pre-GM vaccinator: the bubble follows the heal target and dies with the charge release
								if (
									GetItemVariant(Wep_Vaccinator) == 1 &&
									TF2Attrib_HookValueInt(MEDIGUN_STANDARD, "set_weapon_mode", weapon) == MEDIGUN_RESIST
								) {
									TFCond resistance = TFCond_UberBulletResist + view_as<TFCond>(GetEntProp(weapon, Prop_Send, "m_nChargeResistType"));

									int patient = GetEntPropEnt(weapon, Prop_Send, "m_hHealingTarget");
									if (patient < 1 || patient > MaxClients) {
										patient = 0;
									}

									if (GetEntProp(weapon, Prop_Send, "m_bChargeRelease")) {
										// move the bubble when the heal target changes
										if (patient != entities[weapon].patient) {
											int patient_prev = entities[weapon].patient;
											if (
												patient_prev >= 1 && patient_prev <= MaxClients &&
												IsClientInGame(patient_prev) &&
												TF2_IsPlayerInCondition(patient_prev, resistance) &&
												TF2Util_GetPlayerConditionProvider(patient_prev, resistance) == idx
											) {
												TF2_RemoveCondition(patient_prev, resistance);
											}
											if (
												patient > 0 &&
												patient != idx &&
												!TF2_IsPlayerInCondition(patient, resistance)
											) {
												int chunks = cvar_ref_weapon_medigun_resist_num_chunks.IntValue;
												timer = chunks > 0 ? UberchargeReleaseRate(idx) / float(chunks) : 2.0;
												TF2_AddCondition(patient, resistance, timer, idx);
											}
											entities[weapon].patient = patient;
										}
									}
									else if (entities[weapon].patient != -1) {
										// release over: drop the resist from everyone we handed it to
										EndVaccinatorBubble(weapon, idx);
									}
								}
							}
						}
					}
				} else {
					// reset if not medic
					players[idx].medic_amputator_current_uber = -1.0;
				}

				if (TF2_GetPlayerClass(idx) == TFClass_Sniper) {
					{
						// release cleaner's carbine use crikey meter to indicate remaining buff duration
						// this is purely a custom visual thing
						if (GetItemVariant(Wep_CleanerCarbine) == 0) {
							weapon = GetPlayerWeaponSlot(idx, TFWeaponSlot_Secondary);

							if (weapon > 0) {

								if (HasEntProp(weapon, Prop_Send, "m_flMinicritCharge")) {
									hype = GetEntPropFloat(weapon, Prop_Send, "m_flMinicritCharge");
									timer = TF2Attrib_HookValueFloat(0.0, "add_onkill_critboost_time", weapon);

									if (timer != 0.0) timer += 1.0;

									if (hype > 0.0 && timer > 0.0) {
										hype -= 100.0 / timer * GetTickInterval();
										SetEntPropFloat(weapon, Prop_Send, "m_flMinicritCharge", floatMax(hype, 0.0));
									}
								}
							}
						}
					}

					{
						// razorback remove nodraw when resupplied
						// the game checks for nodraw if it should block a backstab
						if (
							ItemIsEnabled(Wep_Razorback) &&
							player_weapons[idx][Wep_Razorback]
						) {
							for (int i = 0; i < TF2Util_GetPlayerWearableCount(idx); i++)
							{
								weapon = TF2Util_GetPlayerWearable(idx, i);

								if (weapon > 0) {

									effects = GetEntProp(weapon, Prop_Send, "m_fEffects");
									if (
										effects & EF_NODRAW &&
										TF2Attrib_HookValueInt(0, "set_blockbackstab_once", weapon) &&
										GetEntPropFloat(idx, Prop_Send, "m_flItemChargeMeter", LOADOUT_POSITION_SECONDARY) >= 100.0
									) {
										SetEntProp(weapon, Prop_Send, "m_fEffects", effects & ~EF_NODRAW);
										break;
									}
								}
							}
						}
					}

					{
						// Update Bazaar Bargain head count (imported from NotnHeavy)
						if (
							ItemIsEnabled(Wep_BazaarBargain) &&
							players[idx].bazaar_shot != BAZAAR_IDLE
						) {
							int heads = GetEntProp(idx, Prop_Send, "m_iDecapitations");
							SetEntProp(idx, Prop_Send, "m_iDecapitations", intMax(0, heads + players[idx].bazaar_shot));
							players[idx].bazaar_shot = BAZAAR_IDLE;
						}
					}
				} else {
					// reset if not sniper
					players[idx].bazaar_shot = BAZAAR_IDLE;
				}

				if (TF2_GetPlayerClass(idx) == TFClass_Spy) {
					{
						// no reduced debuff timer for old-style deadringer
						if (
							TF2_IsPlayerInCondition(idx, TFCond_Cloaked) &&
							player_weapons[idx][Wep_DeadRinger] &&
							(
								GetItemVariant(Wep_DeadRinger) == 0 ||
								GetItemVariant(Wep_DeadRinger) == 2
							)
						) {
							for (int i = 0; i < sizeof(debuffs); ++i) {
								TFCond cond = debuffs[i];

								if (TF2_IsPlayerInCondition(idx, cond)) {
									// float flReduction = gpGlobals->frametime * 0.75f;
									float addition = GetGameFrameTime() * 0.75;
									float dur = TF2Util_GetPlayerConditionDuration(idx, cond);

									// jarate, milk and gas
									if (dur > 0.0) {
										TF2Util_SetPlayerConditionDuration(idx, cond, dur + addition);
									}

									// burning and bleed handle expire time separately
									if (cond == TFCond_OnFire) {
										dur = TF2Util_GetPlayerBurnDuration(idx);
										if (dur > 0.0) {
											TF2Util_SetPlayerBurnDuration(idx, dur + addition);
										}
									}
									else if (cond == TFCond_Bleeding) {
										int bleeds = TF2Util_GetPlayerActiveBleedCount(idx);
										for (int j = 0; j < bleeds; ++j) {

											int attacker = TF2Util_GetPlayerBleedAttacker(idx, j);
											weapon = TF2Util_GetPlayerBleedWeapon(idx, j);
											dur = TF2Util_GetPlayerBleedDuration(idx, j);
											if (
												dur > 0.0 &&
												attacker > 0 && IsClientInGame(attacker) &&
												weapon > 0
											) {
												TF2Util_MakePlayerBleed(
													idx,
													attacker,
													dur + addition,
													weapon,
													TF2Util_GetPlayerBleedDamage(idx, j),
													TF2Util_GetPlayerBleedCustomDamageType(idx, j)
												);
											}
										}
									}
								}
							}
						}
					}

					{
						// release spycicle prevent melting when hit by fire while taunting
						if (GetItemVariant(Wep_Spycicle) == 1) {
							weapon = GetEntPropEnt(idx, Prop_Send, "m_hActiveWeapon");

							if (weapon > 0) {
								if (
									GetEntProp(weapon, Prop_Send, "m_iItemDefinitionIndex") == 649 &&
									TF2_IsPlayerInCondition(idx, TFCond_Taunting) &&
									(TF2_IsPlayerInCondition(idx, TFCond_FireImmune) || TF2_IsPlayerInCondition(idx, TFCond_OnFire))
								) {
									SetEntPropFloat(weapon, Prop_Send, "m_flKnifeRegenerateDuration", 0.0);
									// PrintToChatAll("Hit by fire, regenerated Spycicle while taunting");
								}
							}
						}
					}
				}

				if (
					TF2_GetPlayerClass(idx) == TFClass_Soldier ||
					TF2_GetPlayerClass(idx) == TFClass_DemoMan
				) {
					// zatoichi honorbound

					if (ItemIsEnabled(Wep_Zatoichi)) {
						weapon = GetEntPropEnt(idx, Prop_Send, "m_hActiveWeapon");

						if (weapon > 0 && CheckHonorbound(idx, weapon)) {
							// this cond is very convenient
							TF2_AddCondition(idx, TFCond_RestrictToMelee, 0.100, 0);
						}
					}
				}
			} else {
				// reset if player is dead
				players[idx].scout_airdash_value = 0;
				players[idx].scout_airdash_count = 0;
				players[idx].old_health = -1;
				players[idx].is_under_hype = false;
				players[idx].holding_jump = false;
				players[idx].deny_metal_collection = false;
				players[idx].medic_amputator_current_uber = -1.0;
				players[idx].fan_jump_used = false;
			}
		}
	}

	// run every 66 frames (~1s)
	if (frame % 66 == 0) {
		// set all the convars needed

		// these cvars are changed just-in-time, reset them
		cvar_ref_tf_airblast_cray.RestoreDefault();
		cvar_ref_tf_damage_range.RestoreDefault();
		cvar_ref_tf_damageforcescale_other.RestoreDefault();
		cvar_ref_tf_double_donk_window.RestoreDefault();
		cvar_ref_tf_feign_death_duration.RestoreDefault();
		cvar_ref_tf_feign_death_speed_duration.RestoreDefault();
		cvar_ref_tf_feign_death_activate_damage_scale.RestoreDefault();
		cvar_ref_tf_feign_death_damage_scale.RestoreDefault();
		cvar_ref_tf_stealth_damage_reduction.RestoreDefault();
		cvar_ref_weapon_medigun_charge_rate.RestoreDefault();
		cvar_ref_weapon_vaccinator_resist_duration.RestoreDefault();

		// these cvars are global, set them to the desired value
		SetConVarMaybe(cvar_ref_tf_fireball_radius, "30.0", ItemIsEnabled(Wep_DragonFury));
		SetConVarMaybe(cvar_ref_tf_parachute_maxspeed_xy, "400.0", ItemIsEnabled(Wep_BaseJumper));
		SetConVarMaybe(cvar_ref_tf_parachute_maxspeed_onfire_z, "10.0", ItemIsEnabled(Wep_BaseJumper));
		SetConVarMaybe(cvar_ref_tf_parachute_deploy_toggle_allowed, "1", ItemIsEnabled(Wep_BaseJumper));
		SetConVarMaybe(cvar_ref_tf_sticky_airdet_radius, "1.0", ItemIsEnabled(Feat_Stickybomb));
	}
}

public void OnClientConnected(int client) {
	// reset these per player
	//players[client].respawn = 0;
	players[client].received_help_notice = false;
	players[client].medic_amputator_current_uber = -1.0;

	for (int i = 0; i < NUM_ITEMS; i++) {
		prev_player_weapons[client][i] = false;
	}
}

public void OnClientPutInServer(int client) {
	SDKHook(client, SDKHook_TraceAttack, SDKHookCB_TraceAttack);
	SDKHook(client, SDKHook_OnTakeDamage, SDKHookCB_OnTakeDamage);
	SDKHook(client, SDKHook_OnTakeDamageAlive, SDKHookCB_OnTakeDamageAlive);
	SDKHook(client, SDKHook_OnTakeDamageAlivePost, SDKHookCB_OnTakeDamageAlivePost);
	SDKHook(client, SDKHook_OnTakeDamagePost, SDKHookCB_OnTakeDamagePost);
	SDKHook(client, SDKHook_WeaponSwitch, SDKHookCB_WeaponSwitch);
	SDKHook(client, SDKHook_WeaponSwitchPost, SDKHookCB_WeaponSwitchPost);
	dhook_CTFPlayer_Event_KilledOther.HookEntity(Hook_Pre, client, DHookCallback_CTFPlayer_Event_KilledOther_Pre);
	dhook_CTFPlayer_Event_KilledOther.HookEntity(Hook_Post, client, DHookCallback_CTFPlayer_Event_KilledOther_Post);
	dhook_CTFPlayer_TakeHealth.HookEntity(Hook_Pre, client, DHookCallback_CTFPlayer_TakeHealth_Pre);
}

public void OnClientDisconnect(int client) {
	if (GetItemVariant(Wep_Vaccinator) == 1) {
		// vanilla grants the deployed resist for a fixed duration and never removes it when the release ends,
		// so a medic leaving mid-bubble would leave the patient with a resist whose provider is gone.
		int weapon = GetPlayerWeaponSlot(client, TFWeaponSlot_Secondary);
		if (
			weapon > 0 &&
			HasEntProp(weapon, Prop_Send, "m_nChargeResistType")
		) {
			EndVaccinatorBubble(weapon, client);
		}
	}
}

public void OnEntityCreated(int entity, const char[] class) {
	if (entity < 0 || entity >= MAX_NETWORKED_ENTITIES) {
		// sourcemod calls this with entrefs for non-networked ents ??
		return;
	}

	entities[entity].spawn_time = 0.0;
	entities[entity].old_shield = 0;
	entities[entity].minisentry_health = 0.0;
	entities[entity].patient = -1;
	entities[entity].has_run_post = false;
	entities[entity].prev_charge = 0.0;
	entities[entity].bolt_heal = false;

	if (
		(
			StrStartsWith(class, "tf_weapon") ||
			StrEqual(class, "saxxy") ||
			StrStartsWith(class, "tf_wearable") && !StrEqual(class, "tf_wearable_vm")
		)
		&& HasEntProp(entity, Prop_Send, "m_iItemDefinitionIndex")
	) {
		SDKHook(entity, SDKHook_SpawnPost, SDKHookCB_SpawnPostWeapon);
	}

	if (StrEqual(class, "tf_projectile_rocket")) {
		rocket_create_entity = entity;
		rocket_create_frame = GetGameTickCount();

		dhook_CTFBaseRocket_GetRadius.HookEntity(Hook_Post, entity, DHookCallback_CTFBaseRocket_GetRadius_Post);
	}
	else if (
		StrEqual(class, "tf_projectile_pipe") ||
		StrEqual(class, "tf_projectile_pipe_remote")
	) {
		SDKHook(entity, SDKHook_Spawn, SDKHookCB_Spawn);
		dhook_CTFWeaponBaseGrenadeProj_InitGrenade.HookEntity(Hook_Post, entity, DHookCallback_CTFWeaponBaseGrenadeProj_InitGrenade_Post);
	}
	else if (StrEqual(class, "tf_projectile_healing_bolt")) {
		dhook_CTFProjectile_HealingBolt_ImpactTeamPlayer.HookEntity(Hook_Pre, entity, DHookCallback_CTFProjectile_HealingBolt_ImpactTeamPlayer_Pre);
		dhook_CTFProjectile_HealingBolt_ImpactTeamPlayer.HookEntity(Hook_Post, entity, DHookCallback_CTFProjectile_HealingBolt_ImpactTeamPlayer_Post);
	}
	else if (
		StrEqual(class, "tf_projectile_energy_ring") ||
		StrEqual(class, "tf_projectile_cleaver")
	) {
		SDKHook(entity, SDKHook_Spawn, SDKHookCB_Spawn);
		SDKHook(entity, SDKHook_SpawnPost, SDKHookCB_SpawnPost);
		SDKHook(entity, SDKHook_Touch, SDKHookCB_ProjectileTouch);
	}
	else if (StrEqual(class, "tf_projectile_stun_ball")) {
		SDKHook(entity, SDKHook_Spawn, SDKHookCB_Spawn);
		dhook_CTFStunBall_ApplyBallImpactEffectOnVictim.HookEntity(Hook_Pre, entity, DHookCallback_CTFStunBall_ApplyBallImpactEffectOnVictim_Pre);
	}
	else if (StrStartsWith(class, "obj_")) {
		SDKHook(entity, SDKHook_OnTakeDamage, SDKHookCB_OnTakeDamage_Building);
		dhook_CBaseObject_Command_Repair.HookEntity(Hook_Pre, entity, DHookCallback_CBaseObject_Command_Repair_Pre);

		if (StrEqual(class, "obj_sentrygun")) {
			dhook_CBaseObject_OnWrenchHit.HookEntity(Hook_Pre, entity, DHookCallback_CObjectSentrygun_OnWrenchHit_Pre);
			dhook_CBaseObject_OnWrenchHit.HookEntity(Hook_Post, entity, DHookCallback_CObjectSentrygun_OnWrenchHit_Post);
			dhook_CBaseObject_StartBuilding.HookEntity(Hook_Post, entity, DHookCallback_CObjectSentrygun_StartBuilding_Post);
			dhook_CBaseObject_Construct.HookEntity(Hook_Pre, entity, DHookCallback_CObjectSentrygun_Construct_Pre);
			dhook_CBaseObject_Construct.HookEntity(Hook_Post, entity, DHookCallback_CObjectSentrygun_Construct_Post);
		}
	}
	else if (StrEqual(class, "instanced_scripted_scene")) {
		SDKHook(entity, SDKHook_SpawnPost, SDKHookCB_SpawnPost);
	}
	else if (StrEqual(class, "tf_weapon_scattergun")) {
		dhook_CTFWeaponBase_ApplyPostHitEffects.HookEntity(Hook_Pre, entity, DHookCallback_CTFScatterGun_ApplyPostHitEffects_Pre);
		dhook_CTFWeaponBase_FireBullet.HookEntity(Hook_Pre, entity, DHookCallback_CTFScatterGun_FireBullet_Pre);
	}
	else if (StrEqual(class, "tf_weapon_pipebomblauncher")) {
		dhook_CTFWeaponBase_CanAttack.HookEntity(Hook_Pre, entity, DHookCallback_CTFPipebombLauncher_CanAttack_Pre);
	}
	else if (
		StrEqual(class, "tf_weapon_handgun_scout_primary") ||
		StrEqual(class, "tf_weapon_flamethrower") ||
		StrEqual(class, "tf_weapon_rocketlauncher_fireball")
	) {
		dhook_CTFWeaponBase_SecondaryAttack.HookEntity(Hook_Pre, entity, DHookCallback_CTFWeaponBase_SecondaryAttack_Pre);
	}
	else if (StrEqual(class, "tf_weapon_shovel")) {
		dhook_CTFWeaponBaseMelee_GetMeleeDamage.HookEntity(Hook_Post, entity, DHookCallback_CTFWeaponBaseMelee_GetMeleeDamage_Post);
		dhook_CTFWeaponBase_GetSpeedMod.HookEntity(Hook_Pre, entity, DHookCallback_CTFShovel_GetSpeedMod_Pre);
		dhook_CTFWeaponBase_GetSpeedMod.HookEntity(Hook_Post, entity, DHookCallback_CTFShovel_GetSpeedMod_Post);
	}
	else if (StrEqual(class, "tf_weapon_stickbomb")) {
		dhook_CTFWeaponBaseMelee_GetMeleeDamage.HookEntity(Hook_Post, entity, DHookCallback_CTFWeaponBaseMelee_GetMeleeDamage_Post);
	}
	else if (StrEqual(class, "tf_weapon_minigun")) {
		dhook_CTFMinigun_GetProjectileDamage.HookEntity(Hook_Pre, entity, DHookCallback_CTFMinigun_GetProjectileDamage_Pre);
		dhook_CTFMinigun_GetWeaponSpread.HookEntity(Hook_Pre, entity, DHookCallback_CTFMinigun_GetWeaponSpread_Pre);
	}
	else if (StrEqual(class, "tf_weapon_lunchbox")) {
		dhook_CTFWeaponBase_SecondaryAttack.HookEntity(Hook_Post, entity, DHookCallback_CTFWeaponBase_SecondaryAttack_Post);
	}
	else if (StrEqual(class, "tf_weapon_mechanical_arm")) {
		dhook_CTFWeaponBase_PrimaryAttack.HookEntity(Hook_Pre, entity, DHookCallback_CTFWeaponBase_PrimaryAttack_Pre);
		dhook_CTFWeaponBase_SecondaryAttack.HookEntity(Hook_Pre, entity, DHookCallback_CTFWeaponBase_SecondaryAttack_Pre);
	}
	else if (StrEqual(class, "tf_weapon_medigun")) {
		dhook_CTFWeaponBase_SecondaryAttack.HookEntity(Hook_Pre, entity, DHookCallback_CWeaponMedigun_SecondaryAttack_Pre);
		dhook_CTFWeaponBase_SecondaryAttack.HookEntity(Hook_Post, entity, DHookCallback_CWeaponMedigun_SecondaryAttack_Post);
		dhook_CTFWeaponBase_WeaponReset.HookEntity(Hook_Pre, entity, DHookCallback_CWeaponMedigun_WeaponReset_Pre);
		dhook_CTFWeaponBase_WeaponReset.HookEntity(Hook_Post, entity, DHookCallback_CWeaponMedigun_WeaponReset_Post);
	}
	else if (StrStartsWith(class, "tf_weapon_sniperrifle")) {
		dhook_CBaseCombatWeapon_ItemPostFrame.HookEntity(Hook_Post, entity, DHookCallback_CBaseCombatWeapon_ItemPostFrame_Post);
		dhook_CTFSniperRifle_CanFireCriticalShot.HookEntity(Hook_Pre, entity, DHookCallback_CTFSniperRifle_CanFireCriticalShot_Pre);
		dhook_CTFSniperRifle_CanFireCriticalShot.HookEntity(Hook_Post, entity, DHookCallback_CTFSniperRifle_CanFireCriticalShot_Post);

		if (StrEqual(class, "tf_weapon_sniperrifle_decap")) {
			dhook_CTFWeaponBase_PrimaryAttack.HookEntity(Hook_Pre, entity, DHookCallback_CTFWeaponBase_PrimaryAttack_Pre);
			dhook_CTFSniperRifle_SniperRifleChargeRateMod.HookEntity(Hook_Pre, entity, DHookCallback_CTFSniperRifleDecap_SniperRifleChargeRateMod_Pre);
		}
	}
	else if (StrEqual(class, "tf_weapon_revolver")) {
		dhook_CTFRevolver_CanFireCriticalShot.HookEntity(Hook_Pre, entity, DHookCallback_CTFRevolver_CanFireCriticalShot_Pre);
	}
	else if (StrStartsWith(class, "item_ammopack")) {
		dhook_CTFPowerup_MyTouch.HookEntity(Hook_Pre, entity, DHookCallback_CAmmoPack_MyTouch_Pre);
	}
}

public void OnEntityDestroyed(int entity) {
	if (entity < 0 || entity >= MAX_NETWORKED_ENTITIES) {
		return;
	}

	if (
		rocket_create_entity == entity &&
		rocket_create_frame == GetGameTickCount()
	) {
		// this rocket was created and destroyed on the same frame
		// this likely means a beggars overload happened

		rocket_create_entity = -1;
	}
}

public void TF2_OnConditionAdded(int client, TFCond condition) {
	// this function is called on a per-frame basis
	// if two conds are added within the same game frame,
	// they will both be present when this is called for each
}

public void TF2_OnConditionRemoved(int client, TFCond condition) {
	if (
		ItemIsEnabled(Wep_Sandman) &&
		condition == TFCond_Dazed
	) {
		// fix weapons being invisible after sandman stun

		int weapon = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
		if (weapon > 0) {
			int effects = GetEntProp(weapon, Prop_Send, "m_fEffects");
			if (effects & EF_NODRAW) {
				SetEntProp(weapon, Prop_Send, "m_fEffects", effects & ~EF_NODRAW);
			}
		}
	}

	switch (TF2_GetPlayerClass(client)) {
		case TFClass_Scout: {
			if (
				GetItemVariant(Wep_CritCola) == 1 &&
				player_weapons[client][Wep_CritCola] &&
				condition == TFCond_CritCola
			) {
				// mark-for-death when buff expires
				TF2_AddCondition(client, TFCond_MarkedForDeathSilent, 2.0, 0);
			}
		}
		case TFClass_Engineer: {
			if (
				ItemIsEnabled(Wep_EurekaEffect) &&
				condition == TFCond_Taunting &&
				IsPlayerAlive(client) &&
				GetEntData(client, CTFPlayer_m_bIsTeleportingUsingEurekaEffect, 1)
			) {
				int teleport_target = GetEntData(client, CTFPlayer_m_eEurekaTeleportTarget, 4);

				if (teleport_target != EUREKA_TELEPORT_TELEPORTER_EXIT) {
					teleport_target = EUREKA_TELEPORT_HOME;
				}

				if (
					teleport_target == EUREKA_TELEPORT_HOME ||
					teleport_target == EUREKA_TELEPORT_TELEPORTER_EXIT &&
					FindBuiltTeleporterExitOwnedByClient(client) == -1
				) {
					// Refill player health and ammo
					TF2_RegeneratePlayer(client);
				}
			}
		}
		case TFClass_Medic: {
			if (
				condition == TFCond_Taunting &&
				players[client].medic_amputator_current_uber >= 0.0
			) {
				players[client].medic_amputator_current_uber = -1.0;
			}
		}
		case TFClass_Spy: {
			if (
				ItemIsEnabled(Wep_DeadRinger) &&
				player_weapons[client][Wep_DeadRinger] &&
				condition == TFCond_Cloaked
			) {
				float cloak = -1.0;

				switch (GetItemVariant(Wep_DeadRinger)) {
					case 0, 2: { // pre-GM
						// when uncloaking, cloak is drained to 40%
						cloak = 40.0;
					}
				}

				if (
					cloak != -1.0 &&
					GetEntPropFloat(client, Prop_Send, "m_flCloakMeter") > cloak
				) {
					SetEntPropFloat(client, Prop_Send, "m_flCloakMeter", cloak);
				}
			}
		}
	}
}

Action OnAddCondition(int client, TFCond &condition, float &time, int &provider) {
	{
		// Old Dead Ringer feign
		if (
			player_weapons[client][Wep_DeadRinger] &&
			(
				GetItemVariant(Wep_DeadRinger) == 0 ||
				GetItemVariant(Wep_DeadRinger) == 2
			)
		) {
			if (condition == TFCond_DeadRingered) {
				players[client].feign_frame = GetGameTickCount();

				// undo 50% drain on activated
				SetEntPropFloat(client, Prop_Send, "m_flCloakMeter", 100.0);
			}
			else if (
				players[client].feign_frame == GetGameTickCount() &&
				(
					condition == TFCond_SpeedBuffAlly ||
					condition == TFCond_AfterburnImmune
				)
			) {
				return Plugin_Handled;
			}
		}
	}
	{
		// save charge tick (for preventing debuff removal)
		if (condition == TFCond_Charging) {
			players[client].charge_tick = GetGameTickCount();
			return Plugin_Continue;
		}
	}
	{
		// phlog stuff
		if (
			ItemIsEnabled(Wep_Phlogistinator) &&
			TF2_GetPlayerClass(client) == TFClass_Pyro &&
			TF2_IsPlayerInCondition(client, TFCond_Taunting)
		) {
			if (
				condition == TFCond_CritMmmph &&
				GetEntPropFloat(client, Prop_Send, "m_flRageMeter") == 100.0
			) {
				players[client].mmmph_use_frame = GetGameTickCount();

				// Refill health on mmmph activation
				int health_max = SDKCall(sdkcall_GetMaxHealth, client);
				if (GetClientHealth(client) < health_max) {
					SetEntProp(client, Prop_Send, "m_iHealth", health_max);
				}
			}

			if (
				GetItemVariant(Wep_Phlogistinator) < 3 &&
				TF2_IsPlayerInCondition(client, TFCond_CritMmmph) &&
				players[client].mmmph_use_frame == GetGameTickCount() &&
				FloatAbs(2.6 - time) < 0.01
			) {
				// replace invuln with old defense buff
				if (condition == TFCond_UberchargedCanteen) {
					condition = TFCond_DefenseBuffMmmph;

					// increase condition time to 3s, TF2 normally applies 2.6s
					time = 3.0;
					return Plugin_Changed;
				}
				// remove knockback immunity
				if (condition == TFCond_MegaHeal) {
					players[client].mmmph_use_frame = 0;
					return Plugin_Handled;
				}
			}
		}
	}
	{
		// use crikey meter to indicate remaining buff duration for release cleaner's carbine
		if (
			GetItemVariant(Wep_CleanerCarbine) == 0 &&
			TF2_GetPlayerClass(client) == TFClass_Sniper &&
			condition == TFCond_CritOnKill
		) {
			int weapon = GetPlayerWeaponSlot(client, TFWeaponSlot_Secondary);

			if (weapon > 0) {
				if (HasEntProp(weapon, Prop_Send, "m_flMinicritCharge")) {
					SetEntPropFloat(weapon, Prop_Send, "m_flMinicritCharge", 99.5);
				}
			}
		}
	}
	{
		// spycicle fire immune
		if (
			ItemIsEnabled(Wep_Spycicle) &&
			TF2_GetPlayerClass(client) == TFClass_Spy
		) {
			if (
				condition == TFCond_FireImmune &&
				time == 1.0
			) {
				players[client].fireproof_frame = GetGameTickCount();
			}

			if (
				condition == TFCond_AfterburnImmune &&
				players[client].fireproof_frame == GetGameTickCount() &&
				time > 0.0 && time < 10.0
			) {
				players[client].fireproof_frame = 0;

				condition = TFCond_FireImmune;
				return Plugin_Changed;
			}
		}
	}
	return Plugin_Continue;
}

Action OnRemoveCondition(int client, TFCond &condition, float &timeleft, int &provider) {
	{
		// prevent debuff removal for shields
		if (
			players[client].charge_tick == GetGameTickCount() &&
			(
				ItemIsEnabled(Wep_CharginTarge) && player_weapons[client][Wep_CharginTarge] ||
				ItemIsEnabled(Wep_SplendidScreen) && player_weapons[client][Wep_SplendidScreen] ||
				ItemIsEnabled(Wep_TideTurner) && player_weapons[client][Wep_TideTurner]
			)
		) {
			for (int i = 0; i < sizeof(debuffs); ++i)
			{
				if (condition == debuffs[i])
					return Plugin_Handled;
			}
		}
	}
	{
		// bonk slowdown tracking
		if (
			ItemIsEnabled(Wep_Bonk) &&
			condition == TFCond_Bonked
		) {
			players[client].stun_frame = GetGameTickCount();
			players[client].stun_inflictor = client;
		}
	}
	return Plugin_Continue;
}

void SDKHookCB_SpawnPostWeapon(int entity) {
	if (entities[entity].has_run_post) {
		entities[entity].has_run_post = false;
		return;
	}
	entities[entity].has_run_post = true;

	ApplyRevertsToItem(entity);
}


public void ApplyRevertsToItem(int entity) {
	int index = GetEntProp(entity, Prop_Send, "m_iItemDefinitionIndex");
	char class[64];
	GetEntityClassname(entity, class, sizeof(class));

	// part 1
	switch (index) {
		case 61, 1006: { if (ItemIsEnabled(Wep_Ambassador)) {
			TF2Attrib_SetByDefIndex(entity, 868, 0.0); // crit dmg falloff
		}}
		case 450: { if (GetItemVariant(Wep_Atomizer) == 0) {
			TF2Attrib_SetByDefIndex(entity, 5, 1.30); // fire rate penalty
			TF2Attrib_SetByDefIndex(entity, 138, 0.80); // dmg penalty vs players
			TF2Attrib_SetByDefIndex(entity, 250, 0.0); // air dash count
			TF2Attrib_SetByDefIndex(entity, 773, 1.0); // single wep deploy time increased
		}}
		case 38, 457, 1000: {
			// common
			if (ItemIsEnabled(Wep_Axtinguisher)) {
				TF2Attrib_SetByDefIndex(entity, 1, 1.00); // damage penalty
				TF2Attrib_SetByDefIndex(entity, 21, 0.50); // dmg penalty vs nonburning
				TF2Attrib_SetByDefIndex(entity, 772, 1.00); // single wep holster time increased
				TF2Attrib_SetByDefIndex(entity, 2067, 0.0); // attack minicrits and consumes burning
			}
			// specific
			switch (GetItemVariant(Wep_Axtinguisher)) {
				case 0: {
					TF2Attrib_SetByDefIndex(entity, 15, 1.0); // crit mod disabled
					TF2Attrib_SetByDefIndex(entity, 20, 1.0); // crit vs burning players
					TF2Attrib_SetByDefIndex(entity, 22, 1.0); // no crit vs nonburning
				}
				case 1: {
					TF2Attrib_SetByDefIndex(entity, 638, 1.0); // axtinguisher properties
				}
			}
		}
		case 772: { switch (GetItemVariant(Wep_BabyFace)) {
			case 0: {
				TF2Attrib_SetByDefIndex(entity, 419, 25.0); // hype resets on jump
				TF2Attrib_SetByDefIndex(entity, 733, 0.0); // lose hype on take damage
			}
			case 1: { //release
				TF2Attrib_SetByDefIndex(entity, 1, 0.70); // damage penalty
				TF2Attrib_SetByDefIndex(entity, 3, 1.00); // clip size penalty
				TF2Attrib_SetByDefIndex(entity, 54, 0.65); // move speed penalty
				TF2Attrib_SetByDefIndex(entity, 106, 0.60); // weapon spread bonus
				TF2Attrib_SetByDefIndex(entity, 419, 100.0); // hype resets on jump
				TF2Attrib_SetByDefIndex(entity, 733, 0.0); // lose hype on take damage
			}
		}}
		case 40, 1146: {
			// common for non-airblast
			if (GetItemVariant(Wep_Backburner) >= 1) {
				TF2Attrib_SetByDefIndex(entity, 170, 1.0); // +0% airblast cost
				TF2Attrib_SetByDefIndex(entity, 356, 1.0); // No airblast
				TF2Attrib_SetByDefIndex(entity, 783, 0.0); // Extinguishing teammates restores 0 health
			}
			switch (GetItemVariant(Wep_Backburner)) {
				case 0: {
					TF2Attrib_SetByDefIndex(entity, 2, 1.1); // +10% damage bonus
				}
				case 1: {
					TF2Attrib_SetByDefIndex(entity, 2, 1.2); // +20% damage bonus
				}
				case 2: {
					TF2Attrib_SetByDefIndex(entity, 26, 50.0); // +50 max health on wearer
				}
			}
		}
		case 226: { if (ItemIsEnabled(Wep_Battalions)) {
			TF2Attrib_SetByDefIndex(entity, 26, 0.0); // +0 max health on wearer
		}}
		case 402: { switch (GetItemVariant(Wep_BazaarBargain)) {
			case 0: {
				TF2Attrib_SetByDefIndex(entity, 268, 1.20); // Base charge rate decreased by 20%
			}
			case 1: {
				TF2Attrib_SetByDefIndex(entity, 268, 1.40); // Base charge rate decreased by 40%
			}
		}}
		case 237: { if (GetItemVariant(Wep_RocketJumper) == 1) {
			TF2Attrib_SetByDefIndex(entity, 15, 1.0); // crit mod disabled
			TF2Attrib_SetByDefIndex(entity, 400, 0.0); // cannot_pick_up_intelligence
		}}
		case 730: { if (ItemIsEnabled(Wep_Beggars)) {
			TF2Attrib_SetByDefIndex(entity, 100, 1.0); // blast radius decreased
		}}
		case 228, 1085: { if (ItemIsEnabled(Wep_BlackBox)) {
			TF2Attrib_SetByDefIndex(entity, 110, 15.0); // On Hit: +15 health
			TF2Attrib_SetByDefIndex(entity, 741, 0.0); // On Hit: Gain up to +0 health per attack
		}}
		case 36: { if (ItemIsEnabled(Wep_Blutsauger)) {
			TF2Attrib_SetByDefIndex(entity, 15, 0.0); // No random critical hits
			TF2Attrib_SetByDefIndex(entity, 881, 0.0); // -0 health regenerated per second on wearer
		}}
		case 405, 608: { if (ItemIsEnabled(Wep_Booties)) {
			TF2Attrib_SetByDefIndex(entity, 107, 1.10); // move speed bonus
			TF2Attrib_SetByDefIndex(entity, 788, 1.00); // move speed bonus shield required
		}}
		case 311: { if (ItemIsEnabled(Wep_BuffaloSteak)) {
			TF2Attrib_SetByDefIndex(entity, 798, GetItemVariant(Wep_BuffaloSteak) >= 1 ? 1.00 : 1.10);
		}}
		case 129, 1001: { if (ItemIsEnabled(Wep_BuffBanner)) {
			TF2Attrib_SetByDefIndex(entity, 357, 1.40); // +40% buff duration (hidden)
		}}
		case 232: {
			// common
			if (ItemIsEnabled(Wep_Bushwacka)) {
				TF2Attrib_SetByDefIndex(entity, 61, 1.20); // 20% fire damage vulnerability on wearer
				TF2Attrib_SetByDefIndex(entity, 128, 0.0); // When weapon is active:
				TF2Attrib_SetByDefIndex(entity, 412, 1.00); // 0% damage vulnerability on wearer
			}
			// specific
			if (GetItemVariant(Wep_Bushwacka) == 0) {
				TF2Attrib_SetByDefIndex(entity, 15, 1.0); // random crits enabled
			}
		}
		case 307: { if (ItemIsEnabled(Wep_Caber)) {
			TF2Attrib_SetByDefIndex(entity, 5, 1.00); // fire rate penalty
			TF2Attrib_SetByDefIndex(entity, 773, 1.00); // single wep deploy time increased
			TF2Attrib_SetByDefIndex(entity, 476, 100.0 / 75.0); // +33% damage bonus (for explosion, is canceled out for melee)
		}}
		case 996: {
			// common
			if (ItemIsEnabled(Wep_LooseCannon)) {
				TF2Attrib_SetByDefIndex(entity, 103, 1.50); // +50% projectile speed
			}
			// specific
			if (GetItemVariant(Wep_LooseCannon) == 1) {
				TF2Attrib_SetByDefIndex(entity, 466, 2.0); // Cannonballs have a fuse time of 2 seconds
				TF2Attrib_SetByDefIndex(entity, 470, 0.50); // -50% damage on contact with surfaces
				TF2Attrib_SetByDefIndex(entity, 476, 1.50); // +50% damage bonus (hidden)
			}
		}
		case 751: {
			// common
			if (ItemIsEnabled(Wep_CleanerCarbine)) {
				TF2Attrib_SetByDefIndex(entity, 5, 1.35); // 35% slower firing speed
				TF2Attrib_SetByDefIndex(entity, 779, 0.0); // minicrit boost when charged
				TF2Attrib_SetByDefIndex(entity, 780, 0.0); // minicrit boost charge rate
			}
			// specific
			switch (GetItemVariant(Wep_CleanerCarbine)) {
				case 0: {
					TF2Attrib_SetByDefIndex(entity, 31, 3.0); // On Kill: 3 seconds of 100% critical chance
				}
				case 1: {
					TF2Attrib_SetByDefIndex(entity, 613, 8.0); // On Kill: Gain Mini-crits for 8 seconds
				}
			}
		}
		case 327: { if (ItemIsEnabled(Wep_Claidheamh)) {
			TF2Attrib_SetByDefIndex(entity, 125, -15.0); // -15 max health on wearer
			TF2Attrib_SetByDefIndex(entity, 128, 0.0); // When weapon is active:
			TF2Attrib_SetByDefIndex(entity, 412, 1.00); // 0% damage vulnerability on wearer
		}}
		case 354: { if (ItemIsEnabled(Wep_Concheror)) {
			TF2Attrib_SetByDefIndex(entity, 57, 2.0); // +2 health regenerated per second on wearer
		}}
		case 441: { if (ItemIsEnabled(Wep_CowMangler)) {
			TF2Attrib_SetByDefIndex(entity, 1, 0.90); // -10% damage penalty
			TF2Attrib_SetByDefIndex(entity, 96, 1.05); // 5% slower reload time
			TF2Attrib_SetByDefIndex(entity, 288, 1.0); // Cannot be crit boosted (does nothing, handled elsewhere)
			TF2Attrib_SetByDefIndex(entity, 335, 1.25); // +25% clip size
			TF2Attrib_SetByDefIndex(entity, 869, 0.0); // Minicrits whenever it would normally crit
		}}
		case 163: { switch (GetItemVariant(Wep_CritCola)) {
			case 0, 1: {
				TF2Attrib_SetByDefIndex(entity, 798, 1.10); // +10% damage vulnerability while under the effect
				TF2Attrib_SetByDefIndex(entity, 814, 0.0); // no mark-for-death on attack
			}
			case 2: {
				TF2Attrib_SetByDefIndex(entity, 814, 0.0); // no mark-for-death on attack
				// Mini-crit vulnerability handled elsewhere
			}
		}}
		case 231: {
			// common
			if (ItemIsEnabled(Wep_Darwin)) {
				TF2Attrib_SetByDefIndex(entity, 26, 25.0); // +25 max health on wearer
				TF2Attrib_SetByDefIndex(entity, 60, 1.0); // +0% fire damage resistance on wearer
				TF2Attrib_SetByDefIndex(entity, 527, 0.0); // Immune to the effects of afterburn (not)
			}
			// specific
			if (GetItemVariant(Wep_Darwin) == 0) {
				TF2Attrib_SetByDefIndex(entity, 65, 1.20); // 20% explosive damage vulnerability on wearer
				TF2Attrib_SetByDefIndex(entity, 66, 0.85); // +15% bullet damage resistance on wearer
			}
		}
		case 215: { if (ItemIsEnabled(Wep_Degreaser)) {
			TF2Attrib_SetByDefIndex(entity, 1, 0.90); // damage penalty
			TF2Attrib_SetByDefIndex(entity, 72, 0.75); // weapon burn dmg reduced
			TF2Attrib_SetByDefIndex(entity, 170, 1.00); // airblast cost increased
			TF2Attrib_SetByDefIndex(entity, 178, 0.35); // deploy time decreased
			TF2Attrib_SetByDefIndex(entity, 199, 1.00); // switch from wep deploy time decreased
			TF2Attrib_SetByDefIndex(entity, 547, 1.00); // single wep deploy time decreased
		}}
		case 460: {
			// common
			if (ItemIsEnabled(Wep_Enforcer)) {
				TF2Attrib_SetByDefIndex(entity, 2, 1.20); // +20% damage bonus
				TF2Attrib_SetByDefIndex(entity, 797, 0.0); // Attacks pierce damage resistance effects and bonuses (not)
			}
			// specific
			switch (GetItemVariant(Wep_Enforcer)) {
				case 0: {
					TF2Attrib_SetByDefIndex(entity, 410, 1.0 / 1.2); // -16.667% damage bonus while disguised; cancels out the 20% dmg bonus
				}
				case 1: {
					TF2Attrib_SetByDefIndex(entity, 5, 1.00); // 0% slower firing speed
					TF2Attrib_SetByDefIndex(entity, 15, 1.0); // enable random critical hits
					TF2Attrib_SetByDefIndex(entity, 253, 0.5); // 0.5 sec increase in time taken to cloak
					TF2Attrib_SetByDefIndex(entity, 410, 1.0); // +0% damage bonus while disguised
				}
			}
		}
		case 128, 775: { if (ItemIsEnabled(Wep_Pickaxe)) {
			TF2Attrib_SetByDefIndex(entity, 115, 0.0); // Damage increases as user becomes injured (display only)
			TF2Attrib_SetByDefIndex(entity, 235, 2.0); // Move speed increases as user becomes injured
			TF2Attrib_SetByDefIndex(entity, 236, 1.0); // Blocks healing when in use
			TF2Attrib_SetByDefIndex(entity, 740, 1.0); // 0% less healing from Medic sources
			if (index == 775)
				TF2Attrib_SetByDefIndex(entity, 414, 0.0); // self mark for death
		}}
		case 225, 574: { if (ItemIsEnabled(Wep_EternalReward)) {
			TF2Attrib_SetByDefIndex(entity, 34, 1.00); // mult cloak meter consume rate
			TF2Attrib_SetByDefIndex(entity, 155, 1.00); // cannot disguise
		}}
		case 426: { switch (GetItemVariant(Wep_Eviction)) {
			case 0: {
				TF2Attrib_SetByDefIndex(entity, 852, 1.20); // mult_dmgtaken_active
				TF2Attrib_SetByDefIndex(entity, 855, 0.0); // mod maxhealth drain rate
			}
			case 1: {
				TF2Attrib_SetByDefIndex(entity, 6, 0.50); // +50% faster firing speed
				TF2Attrib_SetByDefIndex(entity, 851, 1.00); // +0% faster move speed on wearer
				TF2Attrib_SetByDefIndex(entity, 855, 0.0); // mod maxhealth drain rate
			}
		}}
		case 331: {
			// common (also pre-Jungle Inferno)
			if (ItemIsEnabled(Wep_FistsSteel)) {
				TF2Attrib_SetByDefIndex(entity, 853, 1.0); // mult patient overheal penalty active
				TF2Attrib_SetByDefIndex(entity, 854, 1.0); // mult health fromhealers penalty active
			}
			// specific
			switch (GetItemVariant(Wep_FistsSteel)) {
				case 1: { // Pre-Tough Break
					TF2Attrib_SetByDefIndex(entity, 177, 1.2); // 20% longer weapon switch
					TF2Attrib_SetByDefIndex(entity, 772, 1.0); // single wep holster time increased
				}
				case 2: { // Release
					TF2Attrib_SetByDefIndex(entity, 205, 0.4); // -60% damage from ranged sources while active
					TF2Attrib_SetByDefIndex(entity, 772, 1.0); // single wep holster time increased
				}
			}
		}
		case 45: { if (ItemIsEnabled(Wep_FaN)) {
			TF2Attrib_SetByDefIndex(entity, 44, -1.0); // scattergun has knockback
		}}
		case 416: { if (ItemIsEnabled(Wep_MarketGardener)) {
			TF2Attrib_SetByDefIndex(entity, 5, 1.0); // fire rate penalty
		}}
		case 239, 1084, 1100: {
			// common
			if (ItemIsEnabled(Wep_GRU)) {
				TF2Attrib_SetByDefIndex(entity, 772, 1.0); // single wep holster time increased
				TF2Attrib_SetByDefIndex(entity, 855, 0.0); // mod maxhealth drain rate
			}
			// specific
			switch (GetItemVariant(Wep_GRU)) {
				case 0: { // Pre-Tough Break
					TF2Attrib_SetByDefIndex(entity, 1, 0.75); // damage penalty
					TF2Attrib_SetByDefIndex(entity, 414, 3.0); // self mark for death
				}
				case 1: { // Pre-Pyromania
					TF2Attrib_SetByDefIndex(entity, 1, 0.50); // damage penalty
					TF2Attrib_SetByDefIndex(entity, 191, -6.0); // active health degen
				}
			}
		}
		case 133: { if (ItemIsEnabled(Wep_Gunboats)) {
			TF2Attrib_SetByDefIndex(entity, 135, 0.25); // -75% blast damage from rocket jumps
		}}
		case 142: { if (ItemIsEnabled(Wep_Gunslinger)) {
			TF2Attrib_SetByDefIndex(entity, 464, 4.0); // Sentry build speed increased by 300%
		}}
		case 812, 833: { if (ItemIsEnabled(Wep_Cleaver)) {
			TF2Attrib_SetByDefIndex(entity, 437, 65536.0); // 100% critical hit vs stunned players
		}}
		case 329: { switch (GetItemVariant(Wep_Jag)) {
			case 0: {
				TF2Attrib_SetByDefIndex(entity, 775, 1.00); // -0% damage penalty vs buildings
			}
			case 1: {
				TF2Attrib_SetByDefIndex(entity, 6, 1.00); // +0% faster firing speed
				TF2Attrib_SetByDefIndex(entity, 95, 1.00); // -0% slower repair rate
				TF2Attrib_SetByDefIndex(entity, 775, 1.00); // -0% damage penalty vs buildings
			}
		}}
		case 414: { if (ItemIsEnabled(Wep_LibertyLauncher)) {
			TF2Attrib_SetByDefIndex(entity, 1, 1.00); // damage penalty
			TF2Attrib_SetByDefIndex(entity, 3, 0.75); // clip size penalty
			TF2Attrib_SetByDefIndex(entity, 4, 1.00); // clip size bonus
			TF2Attrib_SetByDefIndex(entity, 135, 1.00); // rocket jump damage reduction
		}}
		case 308: {
			// common
			if (ItemIsEnabled(Wep_LochLoad)) {
				TF2Attrib_SetByDefIndex(entity, 2, 1.20); // +20% damage bonus
				TF2Attrib_SetByDefIndex(entity, 137, 1.00); // +0% damage vs buildings
			}
			// specific
			if (GetItemVariant(Wep_LochLoad) == 1) {
				TF2Attrib_SetByDefIndex(entity, 3, 0.50); // -50% clip size
				TF2Attrib_SetByDefIndex(entity, 100, 1.00); // -0% explosion radius
				TF2Attrib_SetByDefIndex(entity, 207, 1.25); // +25% damage to self
				TF2Attrib_SetByDefIndex(entity, 681, 0.00); // grenade no spin
			}
		}
#if defined MEMORY_PATCHES
		case 222, 1121: { if (ItemIsEnabled(Wep_MadMilk)) {
			TF2Attrib_SetByDefIndex(entity, 784, 1.0); // extinguish_reduces_cooldown
		}}
#endif
		case 41: { switch (GetItemVariant(Wep_Natascha)) {
			case 1: {
				TF2Attrib_SetByDefIndex(entity, 76, 1.50); // +50% max primary ammo on wearer
				TF2Attrib_SetByDefIndex(entity, 738, 1.0); // 0% damage resistance when below 50% health and spun up
			}
			case 2: {
				TF2Attrib_SetByDefIndex(entity, 86, 1.0); // 0% slower spin up time
				TF2Attrib_SetByDefIndex(entity, 738, 1.0); // 0% damage resistance when below 50% health and spun up
			}
			// no distance falloff for natascha slowdown handled elsewhere
		}}
		case 1153: { if (ItemIsEnabled(Wep_PanicAttack)) {
			TF2Attrib_SetByDefIndex(entity, 1, 1.00); // -0% damage penalty
			TF2Attrib_SetByDefIndex(entity, 45, 1.00); // +0% bullets per shot
			TF2Attrib_SetByDefIndex(entity, 97, 0.50); // 50% faster reload time
			TF2Attrib_SetByDefIndex(entity, 394, 0.70); // +30% faster firing speed (hidden)
			TF2Attrib_SetByDefIndex(entity, 424, 0.66); // -34% clip size (hidden)
			TF2Attrib_SetByDefIndex(entity, 651, 0.50); // Fire rate increases as health decreases.
			TF2Attrib_SetByDefIndex(entity, 708, 1.00); // Hold fire to load up to 4 shells
			TF2Attrib_SetByDefIndex(entity, 709, 2.5); // Weapon spread increases as health decreases.
			TF2Attrib_SetByDefIndex(entity, 710, 1.00); // Attrib_AutoFiresFullClipNegative
			TF2Attrib_SetByDefIndex(entity, 808, 0.00); // Successive shots become less accurate
			TF2Attrib_SetByDefIndex(entity, 809, 0.00); // Fires a wide, fixed shot pattern
		}}
		case 594: { switch (GetItemVariant(Wep_Phlogistinator)) {
			case 0, 2: {
				TF2Attrib_SetByDefIndex(entity, 1, 0.90); // -10% damage penalty
			}
			case 1: {
				TF2Attrib_SetByDefIndex(entity, 357, 1.20); // +20% buff duration (hidden)
			}
			// full health on taunt, MMMPH meter reduction, and defense buff handled elsewhere
		}}
		case 773: {
			// common for variants before Jungle Inferno
			if (
				ItemIsEnabled(Wep_PocketPistol) &&
				GetItemVariant(Wep_PocketPistol) != 1
			) {
				TF2Attrib_SetByDefIndex(entity, 3, 1.0); // -0% clip size
				TF2Attrib_SetByDefIndex(entity, 5, 1.25); // 25% slower firing speed
				TF2Attrib_SetByDefIndex(entity, 6, 1.0); // +0% faster firing speed
			}
			// specific
			switch (GetItemVariant(Wep_PocketPistol)) {
				case 0: { // Release Pocket Pistol
					TF2Attrib_SetByDefIndex(entity, 16, 0.0); // On Hit: Gain up to +0 health
					TF2Attrib_SetByDefIndex(entity, 26, 15.0); // +15 max health on wearer
					TF2Attrib_SetByDefIndex(entity, 61, 1.50); // 50% fire damage vulnerability on wearer
					TF2Attrib_SetByDefIndex(entity, 128, 0.0); // When weapon is active:
					TF2Attrib_SetByDefIndex(entity, 275, 1.0); // Wearer never takes falling damage
				}
				case 1: { // Pre-Blue Moon Pocket Pistol
					TF2Attrib_SetByDefIndex(entity, 16, 7.0); // On Hit: Gain up to +7 health
				}
				case 2: { // Pre-Jungle Inferno Pocket Pistol
					TF2Attrib_SetByDefIndex(entity, 16, 5.0); // On Hit: Gain up to +5 health
					TF2Attrib_SetByDefIndex(entity, 275, 1.0); // Wearer never takes falling damage
					TF2Attrib_SetByDefIndex(entity, 412, 1.20); // 20% damage vulnerability on wearer
				}
			}
		}
		case 588: { if (GetItemVariant(Wep_Pomson) == 1) {
			TF2Attrib_SetByDefIndex(entity, 283, 0.0); // Projectile penetrates enemy targets; make attrib visible but does nothing
		}}
		case 214: {
			// common (also pre-Gun Mettle)
			if (ItemIsEnabled(Wep_Powerjack)) {
				TF2Attrib_SetByDefIndex(entity, 180, 75.0); // +75 health restored on kill
			}
			// common for pre-2013
			if (GetItemVariant(Wep_Powerjack) >= 1) {
				TF2Attrib_SetByDefIndex(entity, 107, 1.0); // +0% faster move speed on wearer
				TF2Attrib_SetByDefIndex(entity, 128, 0.0); // When weapon is active:
				TF2Attrib_SetByDefIndex(entity, 412, 1.0); // 0% damage vulnerability on wearer
			}
			// specific
			switch (GetItemVariant(Wep_Powerjack)) {
				case 1: { // Release Powerjack (2010)
					TF2Attrib_SetByDefIndex(entity, 2, 1.25); // +25% damage bonus
					TF2Attrib_SetByDefIndex(entity, 15, 0.0); // No random critical hits
				}
				case 2: { // Pre-Summer 2013 Powerjack
					TF2Attrib_SetByDefIndex(entity, 206, 1.2); // +20% damage from melee sources while active
				}
			}
			// Overheal on kill handled elsewhere
		}
		case 404: { if (ItemIsEnabled(Wep_Persian)) {
			TF2Attrib_SetByDefIndex(entity, 77, 1.00); // -0% max primary ammo on wearer
			TF2Attrib_SetByDefIndex(entity, 79, 1.00); // -0% max secondary ammo on wearer
			TF2Attrib_SetByDefIndex(entity, 249, 2.00); // +100% increase in charge recharge rate
			TF2Attrib_SetByDefIndex(entity, 258, 1.0); // Ammo collected from ammo boxes becomes health (doesn't work, using a DHook instead)
			TF2Attrib_SetByDefIndex(entity, 778, 0.00); // Melee hits refill 0% of your charge meter
			TF2Attrib_SetByDefIndex(entity, 782, 0.0); // Ammo boxes collected also (don't) give Charge
		}}
		case 57: { if (ItemIsEnabled(Wep_Razorback)) {
			TF2Attrib_SetByDefIndex(entity, 800, 1.0); // -0% maximum overheal on wearer
			TF2Attrib_SetByDefIndex(entity, 801, 0.0); // item_meter_charge_rate: 0
			TF2Attrib_SetByDefIndex(entity, 856, 0.0); // item_meter_charge_type: ATTRIBUTE_METER_TYPE_NONE
		}}
		case 411: { if (ItemIsEnabled(Wep_QuickFix)) {
			TF2Attrib_SetByDefIndex(entity, 10, 1.25); // +25% ÜberCharge rate
		}}
		case 1150: { if (ItemIsEnabled(Wep_Quickiebomb)) {
			TF2Attrib_SetByDefIndex(entity, 3, 0.75); // -25% clip size
			TF2Attrib_SetByDefIndex(entity, 727, 1.25); // Up to +25% damage based on charge
			TF2Attrib_SetByDefIndex(entity, 669, 4.00); // Stickybombs fizzle 4 seconds after landing
			TF2Attrib_SetByDefIndex(entity, 670, 0.50); // Max charge time decreased by 50%
		}}
		case 810, 831: { if (ItemIsEnabled(Wep_RedTape)) {
			TF2Attrib_SetByDefIndex(entity, 433, 0.9); // sapper_degenerates_buildings
		}}
		case 997: {
			// common
			if (ItemIsEnabled(Wep_RescueRanger)) {
				TF2Attrib_SetByDefIndex(entity, 880, 0.0); // 0-to-1 health-to-metal ratio when repairing buildings
			}
			// specific
			switch (GetItemVariant(Wep_RescueRanger)) {
				case 0: {
					TF2Attrib_SetByDefIndex(entity, 469, 130.0); // ranged pickup metal cost
					TF2Attrib_SetByDefIndex(entity, 474, 75.0); // repair bolt healing amount
				}
				case 2: {
					TF2Attrib_SetByDefIndex(entity, 474, 75.0); // repair bolt healing amount
				}
			}
		}
		case 415: {
			// common for variants before Tough Break
			if (
				ItemIsEnabled(Wep_ReserveShooter) &&
				GetItemVariant(Wep_ReserveShooter) != 1
			) {
				TF2Attrib_SetByDefIndex(entity, 114, 0.0); // mod mini-crit airborne
				TF2Attrib_SetByDefIndex(entity, 178, 0.85); // 15% faster weapon switch
				TF2Attrib_SetByDefIndex(entity, 547, 1.0); // This weapon deploys 0% faster
			}
			// specific
			switch (GetItemVariant(Wep_ReserveShooter)) {
				case 0: {
					TF2Attrib_SetByDefIndex(entity, 265, 5.0); // mod mini-crit airborne deploy
				}
				case 2: {
					TF2Attrib_SetByDefIndex(entity, 3, 0.50); // -50% clip size
					TF2Attrib_SetByDefIndex(entity, 265, 3.0); // mod mini-crit airborne deploy
				}
			}
		}
		case 59: { switch (GetItemVariant(Wep_DeadRinger)) {
			case 0, 2: {
				TF2Attrib_SetByDefIndex(entity, 35, 1.8); // mult cloak meter regen rate
				TF2Attrib_SetByDefIndex(entity, 82, 1.6); // cloak consume rate increased
				TF2Attrib_SetByDefIndex(entity, 83, 1.0); // cloak consume rate decreased
				TF2Attrib_SetByDefIndex(entity, 726, 1.0); // cloak consume on feign death activate
				TF2Attrib_SetByDefIndex(entity, 810, 0.0); // mod cloak no regen from items
			}
			case 1: {
				TF2Attrib_SetByDefIndex(entity, 728, 1.0); // No cloak meter from ammo boxes when invisible
				TF2Attrib_SetByDefIndex(entity, 729, 0.65); // -35% cloak meter from ammo boxes
				TF2Attrib_SetByDefIndex(entity, 810, 0.0); // mod cloak no regen from items
			}
		}}
		case 44: { switch (GetItemVariant(Wep_Sandman)) {
			case 2: {
				TF2Attrib_SetByDefIndex(entity, 125, -30.0); // -30 max health on wearer
			}
			case 3: {
				TF2Attrib_SetByDefIndex(entity, 49, 1.0); // no double jump
				TF2Attrib_SetByDefIndex(entity, 125, 0.0); // -0 max health on wearer
			}
		}}
		case 42, 863, 1002: { if (GetItemVariant(Wep_Sandvich) == 0) {
			TF2Attrib_SetByDefIndex(entity, 801, 0.0); // item_meter_charge_rate: 0
			TF2Attrib_SetByDefIndex(entity, 856, 0.0); // item_meter_charge_type: ATTRIBUTE_METER_TYPE_NONE
		}}
		case 130: { if (ItemIsEnabled(Wep_Scottish)) {
			TF2Attrib_SetByDefIndex(entity, 6, 1.0); // fire rate bonus
			TF2Attrib_SetByDefIndex(entity, 120, 0.4); // sticky arm time penalty
		}}
		case 528: {
			// make the alt-fire kill vaporize the victim
			if (ItemIsEnabled(Wep_ShortCircuit)) {
				TF2Attrib_SetByDefIndex(entity, 436, 1.0); // ragdolls plasma effect
			}
			// pre-GM
			if (GetItemVariant(Wep_ShortCircuit) == 1) {
				TF2Attrib_SetByDefIndex(entity, 614, 1.0); // no metal from dispensers while active
			}
		}
		case 220: {
			// common (also pre-Manniversary Shortstop)
			if (ItemIsEnabled(Wep_Shortstop)) {
				TF2Attrib_SetByDefIndex(entity, 241, 1.0); // reload time increased hidden
				TF2Attrib_SetByDefIndex(entity, 534, 1.0); // airblast vulnerability multiplier hidden
				TF2Attrib_SetByDefIndex(entity, 535, 1.0); // damage force increase hidden
			}
			// Release Shortstop
			if (GetItemVariant(Wep_Shortstop) == 1) {
				TF2Attrib_SetByDefIndex(entity, 182, 0.5); // On Hit: Slow target movement by 40% for 0.5s
			}
		}
		case 230: { switch (GetItemVariant(Wep_SydneySleeper)) {
			// jarate application handled elsewhere for all variants
			case 0: {
				TF2Attrib_SetByDefIndex(entity, 175, 8.0); // jarate duration
			}
			case 1: {
				TF2Attrib_SetByDefIndex(entity, 175, 0.0); // jarate duration
			}
		}}
		case 448: { switch (GetItemVariant(Wep_SodaPopper)) {
			case 0: {
				TF2Attrib_SetByDefIndex(entity, 793, 0.0); // hype on damage
			}
			case 1: {
				TF2Attrib_SetByDefIndex(entity, 15, 0.0); // crit mod disabled
				TF2Attrib_SetByDefIndex(entity, 793, 0.0); // hype on damage
			}
		}}
		case 413: { if (ItemIsEnabled(Wep_Solemn)) {
			TF2Attrib_SetByDefIndex(entity, 5, 1.0); // fire rate penalty
		}}
		case 406: {
			// common
			if (ItemIsEnabled(Wep_SplendidScreen)) {
				TF2Attrib_SetByDefIndex(entity, 247, 1.0); // Can deal charge impact damage at any range
				TF2Attrib_SetByDefIndex(entity, 249, 1.0); // +0% increase in charge recharge rate
			}
			// specific
			switch (GetItemVariant(Wep_SplendidScreen)) {
				case 0: {
					TF2Attrib_SetByDefIndex(entity, 64, 0.85); // +15% explosive damage resistance on wearer
				}
				case 1: {
					TF2Attrib_SetByDefIndex(entity, 60, 0.75); // +25% fire damage resistance on wearer
				}
			}
		}
		case 649: {
			// common
			if (ItemIsEnabled(Wep_Spycicle)) {
				TF2Attrib_SetByDefIndex(entity, 156, 1.0); // silent killer
				TF2Attrib_SetByDefIndex(entity, 361, 2.0); // become fireproof on hit by fire
			}
			// specific
			if (GetItemVariant(Wep_Spycicle) == 1) {
				TF2Attrib_SetByDefIndex(entity, 551, 1.0); // special taunt
			}
		}
		case 265: {
			// common
			if (ItemIsEnabled(Wep_StickyJumper)) {
				TF2Attrib_SetByDefIndex(entity, 89, 0.0); // -0 max stickybombs out
			}
			// specific
			if (GetItemVariant(Wep_StickyJumper) >= 1) {
				TF2Attrib_SetByDefIndex(entity, 400, 0.0); // cannot_pick_up_intelligence
			}
			if (GetItemVariant(Wep_StickyJumper) == 2) {
				TF2Attrib_SetByDefIndex(entity, 15, 1.0); // crit mod disabled
				TF2Attrib_SetByDefIndex(entity, 61, 2.0); // 100% fire damage vulnerability on wearer
				TF2Attrib_SetByDefIndex(entity, 65, 2.0); // 100% explosive damage vulnerability on wearer
				TF2Attrib_SetByDefIndex(entity, 67, 2.0); // 100% bullet damage vulnerability on wearer
				TF2Attrib_SetByDefIndex(entity, 181, 2.0); // no self blast dmg (mode 2 to tank all self blast damage)
			}
		}
		case 131, 1144: { if (ItemIsEnabled(Wep_CharginTarge)) {
			TF2Attrib_SetByDefIndex(entity, 64, 0.6); // dmg taken from blast reduced
			TF2Attrib_SetByDefIndex(entity, 527, 1.0); // afterburn immunity
		}}
		case 424: {
			// common
			if (ItemIsEnabled(Wep_Tomislav)) {
				TF2Attrib_SetByDefIndex(entity, 128, 1.0); // When weapon is active: (necessary for attrib 549)
				TF2Attrib_SetByDefIndex(entity, 348, 1.0 / 1.2); // fire rate penalty HIDDEN; mult_postfiredelay; changes fire rate AND sound pitch
				TF2Attrib_SetByDefIndex(entity, 549, 1.2); // halloween fire rate bonus; hwn_mult_postfiredelay; changes ONLY fire rate;
				// NOTE: sound adjustment attributes might likely not work nicely with MvM; hwn_mult_postfiredelay is an unused attribute so there shouldn't be any issues
			}
			// specific
			switch (GetItemVariant(Wep_Tomislav)) {
				case 1: { // Pre-Pyromania
					TF2Attrib_SetByDefIndex(entity, 87, 0.60); // 40% faster spin up time
					TF2Attrib_SetByDefIndex(entity, 106, 1.0); // 0% more accurate
				}
				case 2: { // Release
					TF2Attrib_SetByDefIndex(entity, 87, 0.25); // 75% faster spin up time
					TF2Attrib_SetByDefIndex(entity, 106, 1.0); // 0% more accurate
				}
			}
		}
		case 1099: {
			// common
			if (ItemIsEnabled(Wep_TideTurner)) {
				TF2Attrib_SetByDefIndex(entity, 60, 0.75); // 25% fire damage resistance on wearer
				TF2Attrib_SetByDefIndex(entity, 64, 0.75); // 25% explosive damage resistance on wearer
				TF2Attrib_SetByDefIndex(entity, 676, 0.0); // Taking damage while shield charging reduces remaining charging time
			}
			// specific
			if (GetItemVariant(Wep_TideTurner) == 1) {
				TF2Attrib_SetByDefIndex(entity, 2034, 1.0); // Kills while charging refill 100% of your charge meter
			}
		}
		case 171: { if (ItemIsEnabled(Wep_TribalmansShiv)) {
			TF2Attrib_SetByDefIndex(entity, 1, 0.65); // -35% damage penalty
			TF2Attrib_SetByDefIndex(entity, 149, 8.0); // On Hit: Bleed for 8 seconds
		}}
		case 998: {
			// common
			if (ItemIsEnabled(Wep_Vaccinator)) {
				TF2Attrib_SetByDefIndex(entity, 10, 1.50); // +50% ÜberCharge rate
			}
			// specific
			switch (GetItemVariant(Wep_Vaccinator)) {
				case 0: { // Pre-Tough Break
					TF2Attrib_SetByDefIndex(entity, 739, 0.34); // -66% ÜberCharge rate on Overhealed patients
				}
				case 1: { // Pre-Gun Mettle
					TF2Attrib_SetByDefIndex(entity, 509, 0.03); // medigun crit bullet percent bar deplete
					TF2Attrib_SetByDefIndex(entity, 510, 0.75); // medigun crit blast percent bar deplete
					TF2Attrib_SetByDefIndex(entity, 511, 0.01); // medigun crit fire percent bar deplete
					TF2Attrib_SetByDefIndex(entity, 739, 1.00); // -0% ÜberCharge rate on Overhealed patients
				}
			}
		}
		case 173: { if (ItemIsEnabled(Wep_VitaSaw)) {
			TF2Attrib_SetByDefIndex(entity, 188, 20.0); // preserve ubercharge (doesn't work)
			TF2Attrib_SetByDefIndex(entity, 811, 0.0); // ubercharge preserved on spawn max
		}}
		case 310: { if (ItemIsEnabled(Wep_WarriorSpirit)) {
			TF2Attrib_SetByDefIndex(entity, 110, 10.0); // On Hit: Gain up to +10 health
			TF2Attrib_SetByDefIndex(entity, 125, -20.0); // -20 max health on wearer
			TF2Attrib_SetByDefIndex(entity, 128, 0.0); // When weapon is active:
			TF2Attrib_SetByDefIndex(entity, 180, 0.0); // +0 health restored on kill
			TF2Attrib_SetByDefIndex(entity, 412, 1.0); // 0% damage vulnerability on wearer
		}}
		case 357: { if (ItemIsEnabled(Wep_Zatoichi)) {
			TF2Attrib_SetByDefIndex(entity, 15, 1.0); // crit mod disabled
			TF2Attrib_SetByDefIndex(entity, 220, 100.0); // restore health on kill
			TF2Attrib_SetByDefIndex(entity, 226, -1.0); // honorbound
			TF2Attrib_SetByDefIndex(entity, 781, 0.0); // is a sword
		}}
	}

	// part 2
	if (
		ItemIsEnabled(Feat_Sword) &&
		TF2Attrib_HookValueInt(0, "is_a_sword", entity)
	) {
		TF2Attrib_SetByDefIndex(entity, 781, 0.0); // is a sword

		if (!StrEqual(class, "tf_weapon_sword"))
			TF2Attrib_SetByDefIndex(entity, 264, 1.50); // melee range multiplier
	}

	RequestFrame(ApplyRevertsToItem_PostFrame, EntIndexToEntRef(entity));
}

void ApplyRevertsToItem_PostFrame(int ref) {
	int entity = EntRefToEntIndex(ref);
	if (!IsValidEntity(entity))
		return;

	// int index = GetEntProp(entity, Prop_Send, "m_iItemDefinitionIndex");
	char class[64];
	GetEntityClassname(entity, class, sizeof(class));

	if (
		ItemIsEnabled(Wep_Shortstop) &&
		StrEqual(class, "tf_weapon_handgun_scout_primary")
	) {
		SetEntProp(entity, Prop_Send, "m_iPrimaryAmmoType", TF_AMMO_SECONDARY);
	}
}

// game events

public Action Event_OnPlayerSpawn(Event event, const char[] name, bool dontBroadcast) {
	int client = GetClientOfUserId(GetEventInt(event, "userid"));
	players[client].weapon_switch_time = GetGameTime();

	return Plugin_Continue;
}

public Action Event_OnPlayerDeath(Event event, const char[] name, bool dontBroadcast) {
	int client = GetClientOfUserId(GetEventInt(event, "userid"));

	// 1 second sentry disable if wrangler shield active and engineer dies.
	if (
		ItemIsEnabled(Wep_Wrangler) &&
		GetItemVariant(Wep_Wrangler) < 2 &&
		client >= 1 &&
		client <= MaxClients &&
		IsClientInGame(client) &&
		TF2_GetPlayerClass(client) == TFClass_Engineer
	) {
		int sentry = FindSentryGunOwnedByClient(client);
		if (
			sentry != -1 &&
			GetEntProp(sentry, Prop_Send, "m_bPlayerControlled") > 0
		) {
			// Offset to m_flShieldFadeTime and input our own value.
			SetEntDataFloat(sentry, CObjectSentrygun_m_flShieldFadeTime, GetGameTime() + 1.0);

			// Set m_bPlayerControlled to 0 such that the original code
			// wouldn't set the shield fade time to 3 seconds, thus undoing our revert.
			SetEntProp(sentry, Prop_Send, "m_bPlayerControlled", 0);
		}
	}
	return Plugin_Continue;
}

public Action Event_OnPostInventoryApplication(Event event, const char[] name, bool dontBroadcast) {
	int userid = GetEventInt(event, "userid");
	int client = GetClientOfUserId(userid);

	// apply pre-toughbreak weapon switch if cvar is enabled
	if (cvar_pre_toughbreak_switch.BoolValue) {
		TF2Attrib_SetByDefIndex(client, 177, 1.34); // 34% longer weapon switch
	}
	else {
		TF2Attrib_RemoveByDefIndex(client, 177);
	}

	float delay = cvar_weapon_cache_delay.FloatValue;
	if (delay > 0.0) {
		CreateTimer(delay, Timer_CacheWeapons, userid);
	}
	else {
		CacheWeapons(client, true);
	}

	return Plugin_Continue;
}

public Action Timer_CacheWeapons(Handle timer, any data) {
	int client = GetClientOfUserId(data);
	if (
		client >= 1 && client <= MaxClients &&
		IsClientInGame(client)
	) {
		CacheWeapons(client, true);
	}
	return Plugin_Stop;
}

void CacheWeapons(int client, bool spawn_event = false) {
	bool should_display_info_msg = false;

	//cache players weapons for later funcs
	{

		for (int i = 0; i < NUM_ITEMS; i++) {
			prev_player_weapons[client][i] = player_weapons[client][i];
			player_weapons[client][i] = false;
		}

		int length = GetEntPropArraySize(client, Prop_Send, "m_hMyWeapons");
		for (int i = 0; i < length; i++)
		{
			int weapon = GetEntPropEnt(client, Prop_Send, "m_hMyWeapons",i);
			if (weapon != -1)
			{
				char class[64];
				GetEntityClassname(weapon, class, sizeof(class));

				if (
					StrEqual(class, "tf_weapon_flamethrower")||
					StrEqual(class, "tf_weapon_rocketlauncher_fireball")
				) {
					if (!TF2Attrib_HookValueInt(0, "airblast_disabled", weapon)) {
						player_weapons[client][Feat_Airblast] = true;
					}

#if defined MEMORY_PATCHES
					if (StrEqual(class, "tf_weapon_flamethrower")) {
						player_weapons[client][Feat_Flamethrower] = true;
					}
#endif
				}
				else if (StrStartsWith(class, "tf_weapon_sniperrifle")) {
					player_weapons[client][Feat_SniperRifle] = true;
				}

				else if (StrEqual(class, "tf_weapon_lunchbox")) {
					player_weapons[client][Feat_Lunchbox] = true;
				}

				else if (
					StrEqual(class, "tf_weapon_medigun") &&
					cvar_ref_tf_dropped_weapon_lifetime.FloatValue > 0.0
				) {
					player_weapons[client][Feat_Medigun] = true;
				}

				if (StrEqual(class, "tf_weapon_minigun")) {
					player_weapons[client][Feat_Minigun] = true;
				}

				else if (
					StrEqual(class, "tf_weapon_grenadelauncher") ||
					StrEqual(class, "tf_weapon_cannon")
				) {
					player_weapons[client][Feat_Grenade] = true;
				}

				else if (StrEqual(class, "tf_weapon_pipebomblauncher")) {
					player_weapons[client][Feat_Stickybomb] = true;
				}

				else if (StrEqual(class, "tf_weapon_pda_engineer_build")) {
					player_weapons[client][Feat_Sentry] = true;
				}

				else if (
					StrEqual(class, "tf_weapon_sword") ||
					(!ItemIsEnabled(Wep_Zatoichi) && StrEqual(class, "tf_weapon_katana"))
				) {
					player_weapons[client][Feat_Sword] = true;
				}

				switch (GetEntProp(weapon, Prop_Send, "m_iItemDefinitionIndex")) {
					case 1104: player_weapons[client][Wep_Airstrike] = true;
					case 61, 1006: player_weapons[client][Wep_Ambassador] = true;
					case 304: player_weapons[client][Wep_Amputator] = true;
					case 450: player_weapons[client][Wep_Atomizer] = true;
					case 38, 457, 1000: player_weapons[client][Wep_Axtinguisher] = true;
					case 772: player_weapons[client][Wep_BabyFace] = true;
					case 40, 1146: player_weapons[client][Wep_Backburner] = true;
					case 1101: player_weapons[client][Wep_BaseJumper] = true;
					case 226: player_weapons[client][Wep_Battalions] = true;
					case 402: player_weapons[client][Wep_BazaarBargain] = true;
					case 237: player_weapons[client][Wep_RocketJumper] = true;
					case 730: player_weapons[client][Wep_Beggars] = true;
					case 442: player_weapons[client][Wep_Bison] = true;
					case 228, 1085: player_weapons[client][Wep_BlackBox] = true;
					case 36: player_weapons[client][Wep_Blutsauger] = true;
					case 46, 1145: player_weapons[client][Wep_Bonk] = true;
					case 312: player_weapons[client][Wep_BrassBeast] = true;
					case 311: player_weapons[client][Wep_BuffaloSteak] = true;
					case 129, 1001: player_weapons[client][Wep_BuffBanner] = true;
					case 232: player_weapons[client][Wep_Bushwacka] = true;
					case 307: player_weapons[client][Wep_Caber] = true;
					case 159, 433: player_weapons[client][Wep_Dalokohs] = true;
					case 447: player_weapons[client][Wep_Disciplinary] = true;
					case 1178: player_weapons[client][Wep_DragonFury] = true;
					case 996: player_weapons[client][Wep_LooseCannon] = true;
					case 751: player_weapons[client][Wep_CleanerCarbine] = true;
					case 327: player_weapons[client][Wep_Claidheamh] = true;
					case 354: player_weapons[client][Wep_Concheror] = true;
					case 441: player_weapons[client][Wep_CowMangler] = true;
					case 163: player_weapons[client][Wep_CritCola] = true;
					case 305, 1079: player_weapons[client][Wep_Crossbow] = true;
					case 215: player_weapons[client][Wep_Degreaser] = true;
					case 127: player_weapons[client][Wep_DirectHit] = true;
					case 460: player_weapons[client][Wep_Enforcer] = true;
					case 128, 775: player_weapons[client][Wep_Pickaxe] = true;
					case 225, 574: player_weapons[client][Wep_EternalReward] = true;
					case 589: player_weapons[client][Wep_EurekaEffect] = true;
					case 426: player_weapons[client][Wep_Eviction] = true;
					case 331: player_weapons[client][Wep_FistsSteel] = true;
					case 416: player_weapons[client][Wep_MarketGardener] = true;
					case 239, 1084, 1100: player_weapons[client][Wep_GRU] = true;
					case 812, 833: player_weapons[client][Wep_Cleaver] = true;
					case 45: player_weapons[client][Wep_FaN] = true;
					case 56, 1005, 1092: player_weapons[client][Wep_Huntsman] = true;
					case 142: player_weapons[client][Wep_Gunslinger] = true;
#if defined MEMORY_PATCHES
					case 1151: player_weapons[client][Wep_IronBomber] = true;
#endif
					case 329: player_weapons[client][Wep_Jag] = true;
					case 414: player_weapons[client][Wep_LibertyLauncher] = true;
					case 308: player_weapons[client][Wep_LochLoad] = true;
#if defined MEMORY_PATCHES
					case 222, 1121: player_weapons[client][Wep_MadMilk] = true;
#endif
					case 41: player_weapons[client][Wep_Natascha] = true;
					case 1153: player_weapons[client][Wep_PanicAttack] = true;
					case 594: player_weapons[client][Wep_Phlogistinator] = true;
					case 773: player_weapons[client][Wep_PocketPistol] = true;
					case 588: player_weapons[client][Wep_Pomson] = true;
					case 214: player_weapons[client][Wep_Powerjack] = true;
					case 404: player_weapons[client][Wep_Persian] = true;
					case 411: player_weapons[client][Wep_QuickFix] = true;
					case 1150: player_weapons[client][Wep_Quickiebomb] = true;
					case 810, 831: player_weapons[client][Wep_RedTape] = true;
					case 997: player_weapons[client][Wep_RescueRanger] = true;
					case 415: player_weapons[client][Wep_ReserveShooter] = true;
					case 59: player_weapons[client][Wep_DeadRinger] = true;
					case 44: player_weapons[client][Wep_Sandman] = true;
					case 42, 863, 1002: player_weapons[client][Wep_Sandvich] = true;
					case 130: player_weapons[client][Wep_Scottish] = true;
					case 230: player_weapons[client][Wep_SydneySleeper] = true;
					case 448: player_weapons[client][Wep_SodaPopper] = true;
					case 413: player_weapons[client][Wep_Solemn] = true;
					case 528: player_weapons[client][Wep_ShortCircuit] = true;
					case 220: player_weapons[client][Wep_Shortstop] = true;
					case 649: player_weapons[client][Wep_Spycicle] = true;
					case 265: player_weapons[client][Wep_StickyJumper] = true;
					case 424: player_weapons[client][Wep_Tomislav] = true;
					case 171: player_weapons[client][Wep_TribalmansShiv] = true;
					case 998: player_weapons[client][Wep_Vaccinator] = true;
					case 173: player_weapons[client][Wep_VitaSaw] = true;
					case 310: player_weapons[client][Wep_WarriorSpirit] = true;
					case 140, 1086, 30668: player_weapons[client][Wep_Wrangler] = true;
					case 357: player_weapons[client][Wep_Zatoichi] = true;
				}

				if (
					ItemIsEnabled(Wep_Sandvich) && player_weapons[client][Wep_Sandvich] ||
					GetItemVariant(Wep_BuffaloSteak) >= 1 && player_weapons[client][Wep_BuffaloSteak]
				) {
					player_weapons[client][Feat_Lunchbox] = false;
				}
			}
		}

		length = TF2Util_GetPlayerWearableCount(client);
		for (int i = 0; i < length; i++)
		{
			int weapon = TF2Util_GetPlayerWearable(client, i);

			if (weapon != -1) {
				switch (GetEntProp(weapon, Prop_Send, "m_iItemDefinitionIndex")) {
					case 405, 608: player_weapons[client][Wep_Booties] = true;
					case 642: player_weapons[client][Wep_CozyCamper] = true;
					case 231: player_weapons[client][Wep_Darwin] = true;
					case 57: player_weapons[client][Wep_Razorback] = true;
					case 133: player_weapons[client][Wep_Gunboats] = true;
					case 406: player_weapons[client][Wep_SplendidScreen] = true;
					case 131, 1144: player_weapons[client][Wep_CharginTarge] = true;
					case 1099: player_weapons[client][Wep_TideTurner] = true;
				}
			}
		}
	}

	{
		// handle item sets

		// reset set bonuses on loadout changes
		switch (TF2_GetPlayerClass(client))
		{
			case TFClass_Scout:
			{
				TF2Attrib_RemoveByDefIndex(client, 517); // SET BONUS: max health additive bonus
			}
			case TFClass_Soldier:
			{
				TF2Attrib_RemoveByDefIndex(client, 169); // SET BONUS: dmg from sentry reduced
			}
			case TFClass_Pyro:
			{
				TF2Attrib_RemoveByDefIndex(client, 489); // SET BONUS: move speed set bonus
				TF2Attrib_RemoveByDefIndex(client, 516); // SET BONUS: dmg taken from bullets increased
			}
			case TFClass_DemoMan:
			{
				TF2Attrib_RemoveByDefIndex(client, 492); // SET BONUS: dmg taken from fire reduced set bonus
			}
			case TFClass_Heavy:
			{
				TF2Attrib_RemoveByDefIndex(client, 491); // SET BONUS: dmg taken from crit reduced set bonus
			}
			case TFClass_Medic:
			{
				TF2Attrib_RemoveByDefIndex(client, 490); // SET BONUS: health regen set bonus
			}
			case TFClass_Sniper:
			{
				TF2Attrib_RemoveByDefIndex(client, 176); // SET BONUS: no death from headshots
			}
			case TFClass_Spy:
			{
				TF2Attrib_RemoveByDefIndex(client, 159); // SET BONUS: cloak blink time penalty
				TF2Attrib_RemoveByDefIndex(client, 160); // SET BONUS: quiet unstealth
			}
		}

		int wep_count = 0;
		int active_set = 0;
		int first_wep = -1;

		int length = GetEntPropArraySize(client, Prop_Send, "m_hMyWeapons");
		for (int i = 0; i < length; i++)
		{
			int weapon = GetEntPropEnt(client, Prop_Send, "m_hMyWeapons", i);
			if (weapon != -1)
			{
				char class[64];
				GetEntityClassname(weapon, class, sizeof(class));
				int index = GetEntProp(weapon, Prop_Send, "m_iItemDefinitionIndex");

				switch (TF2_GetPlayerClass(client))
				{
					case TFClass_Scout:
					{
						if (
							ItemIsEnabled(Set_SpDelivery) &&
							(
								StrEqual(class, "tf_weapon_handgun_scout_primary") ||
								StrEqual(class, "tf_weapon_jar_milk") ||
								StrEqual(class, "tf_weapon_bat_fish") ||
								(
									// variant that allows any stock melee/reskin
									GetItemVariant(Set_SpDelivery) == 1 &&
									StrEqual(class, "tf_weapon_bat") &&
									(
										// exclude following
										index != 317 && // candy cane
										index != 325 && // basher
										index != 349 && // sun stick
										index != 355 && // fan o'war
										index != 450 && // atomizer
										index != 452 // three rune blade
									)
									// somehow multiclass melees for scout are "tf_weapon_bat" now???
									// leaving the line below just in case
									|| StrEqual(class, "saxxy")
								)
							)
						) {
							wep_count++;
							if (wep_count == 3) {
								active_set = Set_SpDelivery;
								break;
							}
						}
					}
					case TFClass_Soldier:
					{
						if (
							ItemIsEnabled(Set_TankBuster) &&
							(
								index == 228 || // black box
								index == 1085 ||
								index == 226 // battalion's
							)
						) {
							wep_count++;
							if (wep_count == 2) {
								active_set = Set_TankBuster;
								break;
							}
						}
					}
					case TFClass_Pyro:
					{
						if (
							ItemIsEnabled(Set_GasJockey) &&
							(
								index == 215 || // degreaser
								index == 214 // powerjack
							)
						) {
							wep_count++;
							if (wep_count == 2) {
								active_set = Set_GasJockey;
								break;
							}
						}
					}
					case TFClass_DemoMan:
					{
						if (
							ItemIsEnabled(Set_Expert) &&
							(
								index == 308 || // loch-n-load
								StrEqual(class, "tf_weapon_stickbomb")
							)
						) {
							wep_count++;
							if (wep_count == 2) {
								active_set = Set_Expert;
								break;
							}
						}
					}
					case TFClass_Heavy:
					{
						if (
							ItemIsEnabled(Set_Hibernate) &&
							(
								index == 312 || // brass beast
								index == 311 || // steak
								index == 310 // warrior's spirit
							)
						) {
							wep_count++;
							if (wep_count == 3) {
								active_set = Set_Hibernate;
								break;
							}
						}
					}
					case TFClass_Medic:
					{
						if (
							ItemIsEnabled(Set_Medieval) &&
							(
								StrEqual(class, "tf_weapon_crossbow") ||
								index == 304 // amputator
							)
						) {
							wep_count++;
							if (wep_count == 2) {
								active_set = Set_Medieval;
								break;
							}
						}
					}
					case TFClass_Sniper:
					{
						if (
							ItemIsEnabled(Set_CrocoStyle) &&
							(
								index == 230 || // sleeper
								index == 232 // bushwacka
							)
						) {
							wep_count++;
							if (wep_count == 2) {
								active_set = Set_CrocoStyle;
								break;
							}
						}
					}
					case TFClass_Spy:
					{
						if (
							ItemIsEnabled(Set_Saharan) &&
							(
								index == 224 || // l'etranger
								index == 225 || // yer
								index == 574 && GetItemVariant(Set_Saharan) == 1 // wanga prick
							)
						) {
							if (
								GetItemVariant(Set_Saharan) == 0 &&
								index == 224 && first_wep == -1
							) {
								// reset L'Etranger cloak duration
								first_wep = weapon;
								TF2Attrib_RemoveByDefIndex(first_wep, 83);
							}

							wep_count++;
							if (wep_count == 2) {
								active_set = Set_Saharan;
								break;
							}
						}
					}
				}
			}
		}

		if (active_set)
		{
			bool valid = true;

			if (
				active_set == Set_CrocoStyle &&
				!player_weapons[client][Wep_Darwin]
			) {
				valid = false;
			}

			if (valid)
			{
				switch (active_set)
				{
					case Set_SpDelivery:
					{
						player_weapons[client][Set_SpDelivery] = true;
						TF2Attrib_SetByDefIndex(client, 517, 25.0); // SET BONUS: max health additive bonus
						if (spawn_event) {
							// Players don't get set to full health on spawn with this set due to the cache delay
							// so we give them the health back, but only on spawn, as pickups should not heal
							TF2Util_TakeHealth(client,25.0);
						}
					}
					case Set_TankBuster:
					{
						player_weapons[client][Set_TankBuster] = true;
						TF2Attrib_SetByDefIndex(client, 169, 0.80); // SET BONUS: dmg from sentry reduced
					}
					case Set_GasJockey:
					{
						player_weapons[client][Set_GasJockey] = true;
						TF2Attrib_SetByDefIndex(client, 489, 1.10); // SET BONUS: move speed set bonus
						TF2Attrib_SetByDefIndex(client, 516, 1.10); // SET BONUS: dmg taken from bullets increased
					}
					case Set_Expert:
					{
						player_weapons[client][Set_Expert] = true;
						TF2Attrib_SetByDefIndex(client, 492, 0.90); // SET BONUS: dmg taken from fire reduced set bonus
					}
					case Set_Hibernate:
					{
						player_weapons[client][Set_Hibernate] = true;
						TF2Attrib_SetByDefIndex(client, 491, 0.95); // SET BONUS: dmg taken from crit reduced set bonus
					}
					case Set_Medieval:
					{
						player_weapons[client][Set_Medieval] = true;
						TF2Attrib_SetByDefIndex(client, 490, 1.0); // SET BONUS: health regen set bonus
					}
					case Set_CrocoStyle:
					{
						player_weapons[client][Set_CrocoStyle] = true;
						TF2Attrib_SetByDefIndex(client, 176, 1.0); // SET BONUS: no death from headshots
					}
					case Set_Saharan:
					{
						player_weapons[client][Set_Saharan] = true;
						TF2Attrib_SetByDefIndex(client, 159, 0.5); // SET BONUS: cloak blink time penalty
						TF2Attrib_SetByDefIndex(client, 160, 1.0); // SET BONUS: quiet unstealth
						if (GetItemVariant(Set_Saharan) == 0 && first_wep != -1)
						{
							TF2Attrib_SetByDefIndex(first_wep, 83, 1.0); // +0% cloak duration
						}
					}
				}
			}
		}
	}

	{
		//honestly this is kind of a silly way of doing it
		//but it works!
		for (int i = 0; i < NUM_ITEMS; i++) {
			if(prev_player_weapons[client][i] != player_weapons[client][i]) {
				should_display_info_msg = true;
				break;
			}
		}

		//help message (on loadout change)
		if(
			should_display_info_msg &&
			cvar_enable.BoolValue &&
			!g_hClientMessageCookie.GetInt(client, cvar_no_reverts_info_by_default.BoolValue ? 1 : 0) //inverted because the default is zero
		) {
			char msg[6][256];
			int count = 0;
			int variant_idx;
			for (int i = 0; i < NUM_ITEMS; i++) {
				if(
					player_weapons[client][i] &&
					ItemIsEnabled(i)
				) {
					variant_idx = GetItemVariant(i);
					if (variant_idx > -1) {
						Format(msg[count], sizeof(msg[count]), "{gold}%T {lightgreen}- %T", items[i].key, client, items_desc[i][variant_idx], client);
						count++;
					}
				}
			}
			if (count) {
				CPrintToChat(client, "{gold}%t", "REVERT_LOADOUT_CHANGE_INIT");
				for(int i = 0; i < count; i++) {
					CPrintToChat(client, "%s", msg[i]);
				}
				//one time notice about disabling the help info
				if (!players[client].received_help_notice) {
					CPrintToChat(client,"{gold}%t", "REVERT_LOADOUT_CHANGE_DISABLE_HINT");
					players[client].received_help_notice = true;
				}
			}
		}
	}
}

public Action Event_OnObjectDestroyed(Event event, const char[] name, bool dontBroadcast) {
	if (
		ItemIsEnabled(Feat_Sentry) &&
		event.GetInt("objecttype") == view_as<int>(TFObject_Sapper)
	) {
		int sapper = event.GetInt("index");
		if (sapper > 0) {

			int building = GetEntPropEnt(sapper, Prop_Send, "m_hBuiltOnEntity");
			if (building > 0) {
				SetEntProp(building, Prop_Send, "m_bPlasmaDisable", 0);
			}
		}
	}
	return Plugin_Continue;
}

// game hooks

Action OnSoundNormal(
	int clients[MAXPLAYERS], int& clients_num, char sample[PLATFORM_MAX_PATH], int& entity, int& channel,
	float& volume, int& level, int& pitch, int& flags, char soundentry[PLATFORM_MAX_PATH], int& seed
) {
	char path[64];
	if (
		entity >= 1 && entity <= MaxClients &&
		IsClientInGame(entity)
	) {
		if (
			ItemIsEnabled(Wep_Huntsman) &&
			StrStartsWith(sample, "player/pl_impact_stun") &&
			players[entity].no_effect_stun_frame == GetGameTickCount()
		) {
			players[entity].no_effect_stun_frame = 0;

			// cancel stun sound from no-effect stun, usually from taunt kills
			return Plugin_Stop;
		}

		if (
			cvar_old_falldmg_sfx.BoolValue &&
			players[entity].fall_damage_frame == GetGameTickCount()
		) {
			if (StrContains(sample, "PainSevere") != -1) {
				// cancel hurt sound by fall dmg
				return Plugin_Stop;
			}
			else if (StrEqual(sample, "player/pl_fallpain.wav")) {
				players[entity].fall_damage_frame = 0;

				// play old bone crunch
				strcopy(sample, PLATFORM_MAX_PATH, "player/pl_fleshbreak.wav");
				pitch = 92;
				return Plugin_Changed;
			}
		}

		// override shield bash sound for short charges
		if (
			StrStartsWith(sample, "weapons/demo_charge_hit_flesh_range") &&
			(
				ItemIsEnabled(Wep_CharginTarge) && player_weapons[entity][Wep_CharginTarge] ||
				ItemIsEnabled(Wep_TideTurner) && player_weapons[entity][Wep_TideTurner]
			) &&
			TF2_IsPlayerInCondition(entity, TFCond_Charging) &&
			GetEntPropFloat(entity, Prop_Send, "m_flChargeMeter") > 40.0
		) {
			Format(path, sizeof(path), "weapons/demo_charge_hit_flesh%d.wav", GetRandomInt(1, 3));
			strcopy(sample, PLATFORM_MAX_PATH, path);
			return Plugin_Changed;
		}

		// play the ding sound when hitting minisentries
		if (
			ItemIsEnabled(Wep_Gunslinger) &&
			StrStartsWith(sample, "weapons/wrench_hit_build_success") &&
			players[entity].minisentry_hit_frame == GetGameTickCount()
		) {
			players[entity].minisentry_hit_frame = 0;

			Format(path, sizeof(path), "weapons/wrench_hit_build_fail.wav");
			strcopy(sample, PLATFORM_MAX_PATH, path);
			return Plugin_Changed;
		}
	}
	return Plugin_Continue;
}

Action SDKHookCB_Spawn(int entity) {
	entities[entity].spawn_time = GetGameTime();
	return Plugin_Continue;
}

void SDKHookCB_SpawnPost(int entity) {
	char class[64];
	char scene[128];
	float maxs[3];
	float mins[3];
	int owner;
	int weapon;

	// for some reason this is called twice
	// on the first call m_hLauncher is empty??

	GetEntityClassname(entity, class, sizeof(class));

	// bison/pomson hitboxes
	if (StrEqual(class, "tf_projectile_energy_ring")) {
		owner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
		weapon = GetEntPropEnt(entity, Prop_Send, "m_hLauncher");

		if (
			owner > 0 &&
			weapon > 0
		) {
			GetEntityClassname(weapon, class, sizeof(class));

			if (
				ItemIsEnabled(Wep_Bison) && StrEqual(class, "tf_weapon_raygun") ||
				ItemIsEnabled(Wep_Pomson) && StrEqual(class, "tf_weapon_drg_pomson")
			) {	// old pomson/bison projectile hitbox was a cube that was about 48 HU on all sides and only around its center would it collide with world
				// 2.0 equals to ~48.0 HU in the X axis with m_triggerBloat set to 26
				maxs[0] = 2.0;
				maxs[1] = 2.0;
				// 8.0 equals to ~48.0 HU in the Z axis with m_triggerBloat set to 26 & with m_bUniformTriggerBloat set to true
				maxs[2] = 8.0;

				mins[0] = -maxs[0];
				mins[1] = -maxs[1];
				mins[2] = -maxs[2];

				// m_vecMaxs and m_vecMins is the actual size of the projectile hitbox which can collide with world geometry (bounding box)
				SetEntPropVector(entity, Prop_Send, "m_vecMaxs", maxs);
				SetEntPropVector(entity, Prop_Send, "m_vecMins", mins);

				SetEntProp(entity, Prop_Send, "m_usSolidFlags", (GetEntProp(entity, Prop_Send, "m_usSolidFlags") | FSOLID_USE_TRIGGER_BOUNDS));

				// m_triggerBloat increases the size of the projectile's trigger hitbox but not the bounding box size. This means that the trigger hitbox does not collide with world geometry.
				SetEntProp(entity, Prop_Send, "m_triggerBloat", 26);
				// m_triggerBloat only increases the trigger hitbox in X and Y axes; this is necessary to resize the Z axis
				SetEntProp(entity, Prop_Send, "m_bUniformTriggerBloat", true);
				// setting the maxs values to 2.0 and m_triggerBloat to 26 ensures that the projectile hitbox is a 48 HU cube, just like the old projectile hitbox
				// as for why its 26, its to account for the default hitbox being a 2 HU cube, and through experimental testing via puppet bots, cl_showpos, getpos, and setpos
			}
		}
	}
	else if (StrEqual(class, "instanced_scripted_scene")) {
		owner = GetEntPropEnt(entity, Prop_Data, "m_hOwner");

		if (owner >= 1 && owner <= MaxClients) {
			GetEntPropString(entity, Prop_Data, "m_iszSceneFile", scene, sizeof(scene));

			if (
				GetItemVariant(Wep_Amputator) == 1 &&
				StrEqual(scene, "scenes/player/medic/low/taunt03.vcd")
			) {
				weapon = GetPlayerWeaponSlot(owner, TFWeaponSlot_Secondary);

				if (weapon > 0) {
					GetEntityClassname(weapon, class, sizeof(class));

					if (StrEqual(class, "tf_weapon_medigun")) {
						players[owner].medic_amputator_current_uber = GetEntPropFloat(weapon, Prop_Send, "m_flChargeLevel");
					}
				}
			}
			else if (
				ItemIsEnabled(Wep_Huntsman) &&
				StrEqual(scene, "scenes/player/sniper/low/taunt04.vcd")
			) {
				DataPack pack = new DataPack();
				pack.WriteCell(GetClientUserId(owner));
				pack.WriteFloat(GetGameTime());
				RequestFrame(SetNextTauntStartTime, pack);
			}
		}
	}
}

Action SDKHookCB_ProjectileTouch(int entity, int other) {
	char class[64];
	int owner;
	int weapon;

	GetEntityClassname(entity, class, sizeof(class));

	// projectile touch tracking
	if (other >= 1 && other <= MaxClients) {
		players[other].projectile_touch_frame = GetGameTickCount();
		players[other].projectile_touch_entity = entity;
	}

	// energy ring stuff
	if (StrEqual(class, "tf_projectile_energy_ring")) {
		owner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
		weapon = GetEntPropEnt(entity, Prop_Send, "m_hLauncher");

		if (owner > 0 && weapon > 0) {
			GetEntityClassname(weapon, class, sizeof(class));

			if (
				ItemIsEnabled(Wep_Bison) && StrEqual(class, "tf_weapon_raygun") ||
				ItemIsEnabled(Wep_Pomson) && StrEqual(class, "tf_weapon_drg_pomson")
			) {
				if (
					other >= 1 && other <= MaxClients &&
					AreEntitiesOnSameTeam(entity, other)
				) {
					// Ignite friendly Huntsman arrows
					weapon = GetEntPropEnt(other, Prop_Send, "m_hActiveWeapon");
					if (
						weapon > 0 &&
						HasEntProp(weapon, Prop_Send, "m_bArrowAlight")
					) {
						SetEntProp(weapon, Prop_Send, "m_bArrowAlight", true);
					}

					// Pass through teammates
					return Plugin_Handled;
				}
				else if (other > MaxClients) {

					GetEntityClassname(other, class, sizeof(class));

					// Pass through friendly buildings
					if (
						StrStartsWith(class, "obj_") &&
						AreEntitiesOnSameTeam(entity, other)
					) {
						return Plugin_Handled;
					}

					// Don't collide with projectiles
					if (StrStartsWith(class, "tf_projectile_")) {
						return Plugin_Handled;
					}
				}
			}
		}
	}

	return Plugin_Continue;
}

Action SDKHookCB_TraceAttack(
	int victim, int& attacker, int& inflictor, float& damage,
	int& damage_type, int& ammo_type, int hitbox, int hitgroup
) {
	if (
		victim >= 1 && victim <= MaxClients &&
		attacker >= 1 && attacker <= MaxClients
	) {
		if (
			hitgroup == 1 &&
			(
				damage_type & DMG_USE_HITLOCATIONS != 0 ||
				TF2_GetPlayerClass(attacker) == TFClass_Sniper
			)
		) {
			players[attacker].headshot_frame = GetGameTickCount();
		}

		// This runs after the game has applied its own speed boost
		// Doesn't matter here as we apply a longer buff and condition timers don't stack
		if (
			ItemIsEnabled(Wep_Disciplinary) &&
			(
				AreEntitiesOnSameTeam(attacker, victim) ||
				IsSpyDisguisedAsFriendly(attacker, victim)
			)
		) {
			int weapon = GetEntPropEnt(attacker, Prop_Send, "m_hActiveWeapon");
			if (
				weapon > 0 &&
				weapon == GetPlayerWeaponSlot(attacker, TFWeaponSlot_Melee) &&
				TF2Attrib_HookValueInt(0, "speed_buff_ally", weapon) > 0
			) {
				// Only apply to target as the attacker already has the boost
				TF2_AddCondition(victim, TFCond_SpeedBuffAlly, 3.0);
			}
		}
	}

	return Plugin_Continue;
}

Action SDKHookCB_OnTakeDamage(
	int victim, int& attacker, int& inflictor, float& damage, int& damage_type,
	int& weapon, float damage_force[3], float damage_position[3], int damage_custom
) {
	char class[64];
	//float pos1[3];
	//float pos2[3];
	float charge;
	//float damage1;
	//int weapon1;

	// bool resist_damage = weapon <= 0 || TF2Attrib_HookValueInt(0, "mod_pierce_resists_absorbs", weapon) == 0;

	if (victim >= 1 && victim <= MaxClients) {
		// damage from any source

		{
			// save fall dmg tick for overriding with old fall dmg sound
			if (damage_type & DMG_FALL) players[victim].fall_damage_frame = GetGameTickCount();

			// save victim's rage meter for modifications
			players[victim].rage_meter = GetEntPropFloat(victim, Prop_Send, "m_flRageMeter");
		}

		{
			if (TF2_GetPlayerClass(victim) == TFClass_Spy) {

				if (TF2_IsPlayerInCondition(victim, TFCond_Cloaked)) {
					cvar_ref_tf_stealth_damage_reduction.RestoreDefault();
				}

				// dead ringer cvars set
				if (player_weapons[victim][Wep_DeadRinger]) {
					switch (GetItemVariant(Wep_DeadRinger)) {
						case -1, 1: {
							// "New-Style" Dead Ringer
							cvar_ref_tf_feign_death_duration.RestoreDefault();
							cvar_ref_tf_feign_death_speed_duration.RestoreDefault();
							cvar_ref_tf_feign_death_activate_damage_scale.RestoreDefault();
							cvar_ref_tf_feign_death_damage_scale.RestoreDefault();
						}
						case 0, 2: {
							// "Old-Style" Dead Ringer
							cvar_ref_tf_feign_death_duration.FloatValue = -1.0;
							cvar_ref_tf_feign_death_speed_duration.FloatValue = 6.0;
							cvar_ref_tf_feign_death_activate_damage_scale.FloatValue = 0.10;
							cvar_ref_tf_feign_death_damage_scale.FloatValue = 0.10;

							if (TF2_IsPlayerInCondition(victim, TFCond_DeadRingered)) {
								cvar_ref_tf_stealth_damage_reduction.FloatValue = 0.10;
							} else {
								cvar_ref_tf_stealth_damage_reduction.FloatValue = 1.00;
							}
						}
					}
				}
			}
		}

		{
			// wrangler variant no falloff
			if (
				GetItemVariant(Wep_Wrangler) >= 1 &&
				damage_custom == TF_CUSTOM_PLAYER_SENTRY
			) {
				damage_type &= ~DMG_USEDISTANCEMOD;
				return Plugin_Changed;
			}
		}

		{
			// cancel zatoichi honorbound self-damage (in case of a forced weapon switch)
			if (
				ItemIsEnabled(Wep_Zatoichi) &&
				victim == attacker &&
				damage == 50.0 &&
				damage_type == (DMG_CLUB | DMG_PREVENT_PHYSICS_FORCE) &&
				CheckHonorbound(victim)
			) {
				return Plugin_Handled;
			}
		}
	}

	if (
		victim >= 1 && victim <= MaxClients &&
		attacker >= 1 && attacker <= MaxClients
	) {
		// damage from players only

		// tf_damage_range handles both distance ramp-up/fall-off and random spread
		cvar_ref_tf_damage_range.RestoreDefault();

		{
			// save attacker's rage meter for modifications
			players[attacker].rage_meter = GetEntPropFloat(attacker, Prop_Send, "m_flRageMeter");
		}

		if (weapon > MaxClients) {
			GetEntityClassname(weapon, class, sizeof(class));

			{
				// caber damage

				if (
					ItemIsEnabled(Wep_Caber) &&
					StrEqual(class, "tf_weapon_stickbomb")
				) {
					if (damage_type & DMG_NOCLOSEDISTANCEMOD == 0) {
						// bump this to 5x to counter the 0.2x multiplier for demo explosives
						// this gives +50% close-range bonus instead of +10%
						cvar_ref_tf_damage_range.FloatValue *= 5.0;
					}

					// undo self-damage reduction
					if (
						victim == attacker &&
						damage_custom == TF_CUSTOM_STICKBOMB_EXPLOSION
					) {
						damage /= 0.75;
						return Plugin_Changed;
					}
				}
			}

			{
				// grenade variance revert

				if (
					ItemIsEnabled(Feat_Grenade) &&
					damage_type & DMG_NOCLOSEDISTANCEMOD == 0 &&
					(
						StrEqual(class, "tf_weapon_grenadelauncher") ||
						StrEqual(class, "tf_weapon_cannon")
					)
				) {
					// bump this to 5x to counter the 0.2x multiplier for demo explosives
					// this gives +/- 15% random variance for grenades
					cvar_ref_tf_damage_range.FloatValue *= 5.0;
				}
			}

			{
				// stickybomb close-range damage bonus revert
				if (
					GetItemVariant(Feat_Stickybomb) == 1 &&
					StrEqual(class, "tf_weapon_pipebomblauncher")
				) {
					// bump this to 5x to counter the 0.2x multiplier for demo explosives
					cvar_ref_tf_damage_range.FloatValue *= 5.0;

					damage_type &= ~DMG_NOCLOSEDISTANCEMOD;
					return Plugin_Changed;
				}
			}

			{
				// cannon damage

				if (
					ItemIsEnabled(Wep_LooseCannon) &&
					damage_custom == TF_CUSTOM_CANNONBALL_PUSH
				) {
					cvar_ref_tf_double_donk_window.RestoreDefault();

					if (TF2_IsPlayerInCondition(victim, TFCond_KnockedIntoAir) == false) {
						players[victim].stun_frame = GetGameTickCount();
						players[victim].stun_inflictor = weapon;
					}

					if (inflictor > MaxClients) {
						damage = GetEntPropFloat(inflictor, Prop_Send, "m_flDamage");

						if (GetItemVariant(Wep_LooseCannon) == 1) {
							cvar_ref_tf_double_donk_window.FloatValue = 0.0;

							// damage ramps 50% -> 100% between 0.1s and 0.8s after launch
							damage *= ValveRemapVal(GetGameTime() - entities[inflictor].spawn_time, 0.1, 0.8, 0.5, 1.0);
						}
						return Plugin_Changed;
					}
				}
				else if (
					GetItemVariant(Wep_LooseCannon) == 1 &&
					victim == attacker &&
					StrEqual(class, "tf_weapon_cannon")
				) {
					// undo self-damage reduction
					damage /= 0.75;
					return Plugin_Changed;
				}
			}

			{
				// reserve airborne minicrits

				if (
					ItemIsEnabled(Wep_ReserveShooter) &&
					StrStartsWith(class, "tf_weapon_shotgun") &&
					GetEntProp(weapon, Prop_Send, "m_iItemDefinitionIndex") == 415 &&
					GetEntityFlags(victim) & FL_ONGROUND == 0 &&
					GetEntProp(victim, Prop_Data, "m_nWaterLevel") == 0
				) {
					float time_to_minicrit = TF2Attrib_HookValueFloat(0.0, "mini_crit_airborne_deploy", weapon);
					if (
						(GetGameTime() - players[attacker].weapon_switch_time) < time_to_minicrit ||
						(
							TF2Attrib_HookValueInt(0, "mini_crit_airborne", weapon) == 1 &&
							TF2_IsPlayerInCondition(victim, TFCond_KnockedIntoAir)
						)
					) {
						// seems to be the best way to force a minicrit
						TF2_AddCondition(victim, TFCond_MarkedForDeathSilent, 0.001, 0);
					}
				}
			}

			{
				// soda popper minicrits

				if (
					GetItemVariant(Wep_SodaPopper) == 1 &&
					TF2_IsPlayerInCondition(attacker, TFCond_CritHype)
				) {
					TF2_AddCondition(victim, TFCond_MarkedForDeathSilent, 0.001, 0);
				}
			}

			{
				// sandman damage

				if (
					ItemIsEnabled(Wep_Sandman) &&
					damage_custom == TF_CUSTOM_BASEBALL &&
					FloatAbs(damage - cvar_ref_sv_proj_stunball_damage.FloatValue * 1.5) < 0.01
				) {
					// always deal 15 impact damage at any range
					// stun handled elsewhere
					damage = cvar_ref_sv_proj_stunball_damage.FloatValue;
					return Plugin_Changed;
				}
			}

			{
				// sleeper jarate mechanics

				if (
					ItemIsEnabled(Wep_SydneySleeper) &&
					StrEqual(class, "tf_weapon_sniperrifle") &&
					GetEntProp(weapon, Prop_Send, "m_iItemDefinitionIndex") == 230 &&
					!PlayerIsInvulnerable(victim)
				) {
					charge = GetEntPropFloat(weapon, Prop_Send, "m_flChargedDamage");

					if (charge > 0.0) {
						players[attacker].sleeper_piss_frame = GetGameTickCount();
						players[attacker].sleeper_piss_duration = 0.0;
						players[attacker].sleeper_piss_explode = false;

						// this should cause a jarate application
						switch (GetItemVariant(Wep_SydneySleeper)) {
							case 0: {
								players[attacker].sleeper_piss_duration = ValveRemapVal(charge, 50.0, 150.0, 2.0, 8.0);
								if (
									charge >= TF_WEAPON_SNIPERRIFLE_DAMAGE_MAX ||
									players[attacker].headshot_frame == GetGameTickCount()
								) {
									// this should also cause a jarate explosion
									players[attacker].sleeper_piss_explode = true;
								}

								// Remove sleeper attrib for now to prevent vanilla headshot bonuses
								// Attrib will get restored in OnTakeDamagePost
								TF2Attrib_SetByDefIndex(weapon, 175, 0.0);
							}
							case 1: if (charge > 40.0) {
								players[attacker].sleeper_piss_duration = 8.0;
							}
						}
					}
				}
			}

			{
				// guillotine minicrits

				if (
					ItemIsEnabled(Wep_Cleaver) &&
					damage > 20.0 && // don't count bleed damage
					StrEqual(class, "tf_weapon_cleaver") &&
					players[victim].projectile_touch_frame == GetGameTickCount() &&
					(GetGameTime() - entities[players[victim].projectile_touch_entity].spawn_time) >= 1.0
				) {
					TF2_AddCondition(victim, TFCond_MarkedForDeathSilent, 0.001, 0);
				}
			}

			{
				// backstab detection for eternal reward fix

				if (
					damage_custom == TF_CUSTOM_BACKSTAB &&
					StrEqual(class, "tf_weapon_knife")
				) {
					players[attacker].backstab_time = GetGameTime();
				}
			}

			{
				// full attrib heal on hit
				if (
					attacker != victim &&
					!AreEntitiesOnSameTeam(attacker, victim) &&
					!PlayerIsUbered(victim) &&
					(
						ItemIsEnabled(Wep_Blutsauger) && StrEqual(class, "tf_weapon_syringegun_medic") ||
						!TF2_IsPlayerInCondition(victim, TFCond_Disguised) &&
						(
							ItemIsEnabled(Wep_BlackBox) && StrEqual(class, "tf_weapon_rocketlauncher") ||
							GetItemVariant(Wep_PocketPistol) == 2 && StrEqual(class, "tf_weapon_handgun_scout_secondary")
						)
					)
				) {
					int heal = TF2Attrib_HookValueInt(0, "add_onhit_addhealth", weapon);
					if (heal) {
						// "selfdmg on hit for rapidfire", unused attribute, is removed in OnTakeDamagePost
						TF2Attrib_SetByDefIndex(weapon, 98, -float(heal));

						// Show that attacker got healed.
						Event event = CreateEvent("player_healonhit", true);
						event.SetInt("amount", heal);
						event.SetInt("entindex", attacker);
						event.Fire();

						// Add health.
						TF2Util_TakeHealth(attacker, float(heal));
					}
				}
			}

			{
				// shield bash
				if (
					damage_custom == TF_CUSTOM_CHARGE_IMPACT &&
					StrEqual(class, "tf_wearable_demoshield") &&
					(
						ItemIsEnabled(Wep_CharginTarge) && player_weapons[attacker][Wep_CharginTarge] ||
						ItemIsEnabled(Wep_SplendidScreen) && player_weapons[attacker][Wep_SplendidScreen] ||
						ItemIsEnabled(Wep_TideTurner) && player_weapons[attacker][Wep_TideTurner]
					)
				) {
					// shield bash always guarantees crits
					RequestFrame(SetMeleeCrit, GetClientUserId(attacker));

					// if using splendid screen, bash damage at any range
					// other shields can only bash at the end of a charge
					if (
						player_weapons[attacker][Wep_SplendidScreen] == false &&
						GetEntPropFloat(attacker, Prop_Send, "m_flChargeMeter") > 40.0
					) {
						return Plugin_Handled;
					}

					// set bash damage with base of 50 and add 10 damage per head, up to 5 heads
					// bash damage had no rampup based on charge depleted
					damage = 50.0 + 10.0 * intMin(GetEntProp(attacker, Prop_Send, "m_iDecapitations"), 5);

					// increase damage from splendid screen attribute
					damage = TF2Attrib_HookValueFloat(damage, "charge_impact_damage", attacker);

					return Plugin_Changed;
				}
			}

			{
				// natascha slowdown tracking
				if (
					GetItemVariant(Wep_Natascha) >= 1 &&
					StrEqual(class, "tf_weapon_minigun") &&
					GetEntProp(weapon, Prop_Send, "m_iItemDefinitionIndex") == 41 &&
					!TF2_IsPlayerInCondition(victim, TFCond_Disguised) &&
					!PlayerIsUbered(victim)
				) {
					if (
						GetItemVariant(Wep_Natascha) == 2 &&
						TF2_IsPlayerInCondition(victim, TFCond_Healing)
					) {
						// slow players being healed regardless
						TF2_StunPlayer(victim, 0.20, 0.75, TF_STUNFLAG_SLOWDOWN, attacker);
					}
					else if (!TF2_IsPlayerInCondition(victim, TFCond_Healing)) {
						players[victim].stun_frame = GetGameTickCount();
						players[victim].stun_inflictor = weapon;
					}
				}
			}

			{
				// direct hit minicrits
				if (
					ItemIsEnabled(Wep_DirectHit) &&
					StrEqual(class, "tf_weapon_rocketlauncher_directhit") &&
					GetEntityFlags(victim) & FL_ONGROUND == 0 &&
					GetEntProp(victim, Prop_Data, "m_nWaterLevel") == 0 &&
					TF2_IsPlayerInCondition(victim, TFCond_KnockedIntoAir) == true
				) {
					TF2_AddCondition(victim, TFCond_MarkedForDeathSilent, 0.001, 0);
				}
			}

			{
				// Bazaar Bargain head gain
				if (
					ItemIsEnabled(Wep_BazaarBargain) &&
					damage_custom == TF_CUSTOM_HEADSHOT &&
					players[attacker].bazaar_shot == BAZAAR_LOSE
				) {
					players[attacker].bazaar_shot = BAZAAR_GAIN;
				}
			}

			if (inflictor > MaxClients) {
				GetEntityClassname(inflictor, class, sizeof(class));

				if (StrEqual(class, "tf_projectile_energy_ring")) {
					// bison/pomson damage
					GetEntityClassname(weapon, class, sizeof(class));

					if (
						ItemIsEnabled(Wep_Bison) && StrEqual(class, "tf_weapon_raygun") ||
						ItemIsEnabled(Wep_Pomson) && StrEqual(class, "tf_weapon_drg_pomson")
					) {
						// charge drains in OnTakeDamagePost

						// old damage formula
						if (
							cvar_bison_damage_formula.BoolValue && StrEqual(class, "tf_weapon_raygun") ||
							cvar_pomson_damage_formula.BoolValue && StrEqual(class, "tf_weapon_drg_pomson")
						) {
							float falloff = (
								cvar_bison_damage_formula.IntValue == 2 && StrEqual(class, "tf_weapon_raygun") ||
								cvar_pomson_damage_formula.IntValue == 2 && StrEqual(class, "tf_weapon_drg_pomson")
							) ? 0.60 : 0.70;

							damage_type &= ~(DMG_NOCLOSEDISTANCEMOD | DMG_USEDISTANCEMOD);
							damage *= ValveRemapVal(GetGameTime() - entities[players[victim].projectile_touch_entity].spawn_time, 0.35 / 2, 0.35, 1.0, falloff);
						}

						// Remove bullet damage type (untyped damage) and restore knockback
						damage_type &= ~(DMG_BULLET | DMG_PREVENT_PHYSICS_FORCE);
						// Enable sonic damage type so Fists of Steel ranged resist still works
						damage_type |= DMG_SONIC;
						return Plugin_Changed;
					}
				} else if (
					ItemIsEnabled(Wep_CowMangler) &&
					StrEqual(class, "tf_projectile_energy_ball")
				) {
					// no crits for reverted mangler
					damage_type &= ~DMG_CRIT;
					return Plugin_Changed;
				}
			}
		}
	}

	return Plugin_Continue;
}

Action SDKHookCB_OnTakeDamage_Building(
	int victim, int& attacker, int& inflictor, float& damage, int& damage_type,
	int& weapon, float damage_force[3], float damage_position[3], int damage_custom
) {
	//char class[64];

	if (
		victim > MaxClients &&
		attacker >= 1 && attacker <= MaxClients
		//&& weapon > MaxClients
	) {
		//GetEntityClassname(weapon, class, sizeof(class));

		{
			// cannon impact damage

			if (
				ItemIsEnabled(Wep_LooseCannon) &&
				inflictor > MaxClients &&
				damage_custom == TF_CUSTOM_CANNONBALL_PUSH
			) {
				damage = GetEntPropFloat(inflictor, Prop_Send, "m_flDamage");

				if (GetItemVariant(Wep_LooseCannon) == 1) {
					damage *= ValveRemapVal(GetGameTime() - entities[inflictor].spawn_time, 0.1, 0.8, 0.5, 1.0);
				}
				return Plugin_Changed;
			}
		}
	}

	return Plugin_Continue;
}

Action SDKHookCB_OnTakeDamageAlive(
	int victim, int& attacker, int& inflictor, float& damage, int& damage_type,
	int& weapon, float damage_force[3], float damage_position[3], int damage_custom
) {
	Action returnValue = Plugin_Continue;
	char class[64];
	int weapon1;
	int health_cur;
	int health_max;
	float rage;

	bool resist_damage = weapon <= 0 || TF2Attrib_HookValueInt(0, "mod_pierce_resists_absorbs", weapon) == 0;

	if (
		victim >= 1 &&
		victim <= MaxClients
	) {
		if (
			GetItemVariant(Wep_DeadRinger) == 0 &&
			TF2_IsPlayerInCondition(victim, TFCond_DeadRingered)
		) {
			// dead ringer buff reduction (formula reverse-engineered from decompiled build)
			float m_flFeignDeathEnd = GetEntDataFloat(victim, CTFPlayerShared_m_flFeignDeathEnd);
			SetEntDataFloat(victim, CTFPlayerShared_m_flFeignDeathEnd, m_flFeignDeathEnd - ValveRemapVal(damage, 1.0, 250.0, 0.1, 2.5));
		}

		if (resist_damage) {
			// pre-WAR! sandman victims receive a portion of damage dealt

			if (
				GetItemVariant(Wep_Sandman) >= 2 &&
				TF2_IsPlayerInCondition(victim, TFCond_Dazed) &&
				GetEntProp(victim, Prop_Send, "m_iStunFlags") & STUNFLAG_RESIST_DAMAGE
			) {
				damage *= GetItemVariant(Wep_Sandman) == 3 ? 0.50 : 0.75;
				returnValue = Plugin_Changed;
			}

			// spunup resistance regardless of health

			if (
				TF2_GetPlayerClass(victim) == TFClass_Heavy &&
				TF2_IsPlayerInCondition(victim, TFCond_Slowed)
			) {
				weapon1 = GetPlayerWeaponSlot(victim, TFWeaponSlot_Primary);

				if (weapon1 > 0) {
					GetEntityClassname(weapon1, class, sizeof(class));

					if (
						StrEqual(class, "tf_weapon_minigun") &&
						(
							ItemIsEnabled(Wep_BrassBeast) &&
							GetEntProp(weapon1, Prop_Send, "m_iItemDefinitionIndex") == 312 ||
							ItemIsEnabled(Wep_Natascha) &&
							GetEntProp(weapon1, Prop_Send, "m_iItemDefinitionIndex") == 41
						)
					) {
						health_cur = GetClientHealth(victim);
						health_max = SDKCall(sdkcall_GetMaxHealth, victim);
						float spunup_resist = TF2Attrib_HookValueFloat(1.0, "spunup_damage_resistance", victim);

						// apply resistance only when above 50% of max health
						if (
							(float(health_cur) - damage) / float(health_max) > 0.5 &&
							spunup_resist > 0.0 &&
							spunup_resist != 1.0
						) {
							// play damage resist sound
							EmitGameSoundToAll("Player.ResistanceLight", victim);

							// apply resistance
							TF2Attrib_AddCustomPlayerAttribute(victim, "dmg taken increased", spunup_resist, 0.001);
							if (damage_type & DMG_CRIT) {
								// increase crit vuln here for proper resist on crits and minicrits
								// (multiplicative inverse of spunup resist value)
								TF2Attrib_AddCustomPlayerAttribute(victim, "dmg taken from crit increased", 1.0 / spunup_resist, 0.001);
							}
						}
					}
				}
			}

			if (ItemIsEnabled(Wep_Vaccinator)) {
				if (damage_type & resistance_mapping[0]) {
					VaccinatorHealOnMatchedDamage(victim, TFCond_UberBulletResist, TFCond_SmallBulletResist, damage);
				}
				if (damage_type & resistance_mapping[1]) {
					VaccinatorHealOnMatchedDamage(victim, TFCond_UberBlastResist, TFCond_SmallBlastResist, damage);
				}
				if (damage_type & resistance_mapping[2]) {
					VaccinatorHealOnMatchedDamage(victim, TFCond_UberFireResist, TFCond_SmallFireResist, damage);
				}

				if (
					GetItemVariant(Wep_Vaccinator) == 1 &&
					damage_type & DMG_CRIT
				) {
					if (damage_type & resistance_mapping[0]) {
						VaccinatorHandleCrits(
							victim, TFCond_UberBulletResist, TFCond_SmallBulletResist,
							"medigun_crit_bullet_percent_bar_deplete"
						);
					}
					if (damage_type & resistance_mapping[1]) {
						VaccinatorHandleCrits(
							victim, TFCond_UberBlastResist, TFCond_SmallBlastResist,
							"medigun_crit_blast_percent_bar_deplete"
						);
					}
					if (damage_type & resistance_mapping[2]) {
						VaccinatorHandleCrits(
							victim, TFCond_UberFireResist, TFCond_SmallFireResist,
							"medigun_crit_fire_percent_bar_deplete"
						);
					}
				}
			}

			// 90% damage resistance for pre-Pyromania Phlog
			if (
				GetItemVariant(Wep_Phlogistinator) >= 1 &&
				TF2_IsPlayerInCondition(victim, TFCond_DefenseBuffMmmph) &&
				damage_custom != TF_CUSTOM_BACKSTAB
			) {
				// TFCond_DefenseBuffMmmph applies 75% resistance normally, buff it here by 60% for 90% resistance
				damage *= 0.40;
				returnValue = Plugin_Changed;
			}
		}

		// battalion's rage gain from damage taken
		if (
			ItemIsEnabled(Wep_Battalions) &&
			player_weapons[victim][Wep_Battalions] &&
			victim != attacker &&
			damage_type & DMG_FALL == 0 &&
			!GetEntProp(victim, Prop_Send, "m_bRageDraining") &&
			!PlayerIsUbered(victim)
		) {
			rage = players[victim].rage_meter;
			rage += damage * 4.0 / 7.0; // 175 damage total
			SetEntPropFloat(victim, Prop_Send, "m_flRageMeter", floatMin(rage, 100.0));
		}

		if (inflictor > MaxClients) {
			GetEntityClassname(inflictor, class, sizeof(class));

			// 35% sentry resistance for battalion's
			if (
				ItemIsEnabled(Wep_Battalions) &&
				TF2_IsPlayerInCondition(victim, TFCond_DefenseBuffed) &&
				StrEqual(class, "obj_sentrygun") &&
				damage_type & DMG_BULLET
			) {
				damage *= 0.65 / 0.50;
				returnValue = Plugin_Changed;
			}
		}
	}

	if (
		victim >= 1 && victim <= MaxClients &&
		attacker >= 1 && attacker <= MaxClients
	) {
		{
			// sleeper jarate application

			if (
				ItemIsEnabled(Wep_SydneySleeper) &&
				players[attacker].sleeper_piss_frame == GetGameTickCount() &&
				players[attacker].sleeper_piss_duration > 0.0
			) {
				// condition must be added in OnTakeDamageAlive, otherwise initial shot will crit
				TF2_AddCondition(victim, TFCond_Jarated, players[attacker].sleeper_piss_duration, attacker);

				if (players[attacker].sleeper_piss_explode) {
					// call into game code to cause a jarate explosion on the target
					SDKCall(
						sdkcall_JarExplode, victim, attacker, inflictor, inflictor, damage_position, GetClientTeam(attacker),
						100.0, TFCond_Jarated, players[attacker].sleeper_piss_duration, "peejar_impact", "Jar.Explode"
					);
				} else {
					ParticleShowSimple("peejar_impact_small", damage_position);
				}
			}
		}
		{
			if (
				victim == attacker &&
				damage > 0.0 &&
				damage_type & DMG_BLAST != 0
			) {
				if (
					ItemIsEnabled(Wep_RocketJumper) && player_weapons[victim][Wep_RocketJumper] ||
					ItemIsEnabled(Wep_StickyJumper) && player_weapons[victim][Wep_StickyJumper]
				) {
					int no_self_blast_dmg = TF2Attrib_HookValueInt(0, "no_self_blast_dmg", victim);
					if (
						no_self_blast_dmg == 1 && damage_custom == TF_CUSTOM_PRACTICE_STICKY ||
						no_self_blast_dmg == 2
					) {
						// prevent self blast damage for jumpers (modifying health also restores hurt sounds/effects)
						players[victim].old_health = GetClientHealth(victim);
						SetEntityHealth(victim, players[victim].old_health + 2 * RoundFloat(damage));
					}
				}

				if (damage_custom == TF_CUSTOM_TAUNT_GRENADE) {
					if (GetItemVariant(Wep_Pickaxe) >= 1) {
						// Grenade Kamikaze taunt self-damage reduction from modern 320 self-damage to historical 256 self-damage
						// The Soldier does not always survive this due to explosive damage jankiness
						// Historically, this was also the case, this old bug in particular did not work 100% of the time.
						// This is because this bug relies on the old taunt-switch bug (get healed by a Medic, taunt with pickaxe, then quickswitch to get healed)
						damage *= 0.80;
						returnValue = Plugin_Changed;
					}
					if (ItemIsEnabled(Wep_Gunboats)) {
						// Kamikaze taunt tanking when release Gunboats are enabled
						damage = TF2Attrib_HookValueFloat(damage, "rocket_jump_dmg_reduction", victim);
						returnValue = Plugin_Changed;
					}
				}
			}
		}
	}

	return returnValue;
}

void SDKHookCB_OnTakeDamageAlivePost(
	int victim, int attacker, int inflictor, float damage, int damage_type,
	int weapon, float damage_force[3], float damage_position[3], int damage_custom
) {
	float charge;

	if (IsClientInGame(victim)) {
		// turner charge loss on damage taken
		// i ought to rework this later by leaving the vanilla attribute alone and forcing melee crits ourselves
		if (
			GetItemVariant(Wep_TideTurner) == 0 &&
			player_weapons[victim][Wep_TideTurner] &&
			victim != attacker &&
			(damage_type & DMG_FALL) == 0 &&
			TF2_IsPlayerInCondition(victim, TFCond_Charging) &&
			!PlayerIsUbered(victim)
		) {
			charge = GetEntPropFloat(victim, Prop_Send, "m_flChargeMeter") - damage;
			SetEntPropFloat(victim, Prop_Send, "m_flChargeMeter", floatMax(charge, 0.0));
		}
	}
}

void SDKHookCB_OnTakeDamagePost(
	int victim, int attacker, int inflictor, float damage, int damage_type,
	int weapon, float damage_force[3], float damage_position[3], int damage_custom
) {
	char class[64];
	float pos1[3];
	float pos2[3];
	float charge;
	float damage1;
	int weapon1;
	float rage;
	float delta;

	if (
		victim >= 1 && victim <= MaxClients &&
		attacker >= 1 && attacker <= MaxClients
	) {

		{
			// rage meter modifications
			rage = GetEntPropFloat(attacker, Prop_Send, "m_flRageMeter");
			delta = rage - players[attacker].rage_meter;

			if (delta > 0.0) {
				if (
					ItemIsEnabled(Wep_BuffBanner) &&
					player_weapons[attacker][Wep_BuffBanner] &&
					rage < 100.0
				) {
					delta *= 0.6; // 600.0 / 1000.0
				}

				if (
					ItemIsEnabled(Wep_Battalions) &&
					player_weapons[attacker][Wep_Battalions]
				) {
					delta *= 0.0; // no rage gain from damage dealt
				}

				if (
					ItemIsEnabled(Wep_Phlogistinator) &&
					player_weapons[attacker][Wep_Phlogistinator]
				) {
					delta *= 1.33333333; // 300.0 / 225.0
				}

				rage = floatMin(players[attacker].rage_meter + delta, 100.0);
				SetEntPropFloat(attacker, Prop_Send, "m_flRageMeter", rage);
			}
		}

		if (
			victim == attacker &&
			damage > 0.0 &&
			damage_type & DMG_BLAST != 0 &&
			players[victim].old_health > 0
		) {
			// Restore health after tanking self blast damage
			SetEntityHealth(victim, players[victim].old_health);
			players[victim].old_health = -1;
		}

		if (weapon > MaxClients) {
			// GetEntityClassname(weapon, class, sizeof(class));

			if (
				GetItemVariant(Wep_SydneySleeper) == 0 &&
				players[attacker].sleeper_piss_frame == GetGameTickCount() &&
				GetEntProp(weapon, Prop_Send, "m_iItemDefinitionIndex") == 230
			) {
				// Restore sleeper attrib
				TF2Attrib_SetByDefIndex(weapon, 175, 8.0);
			}

			// remove "selfdmg on hit for rapidfire"
			if (
				TF2Attrib_GetByDefIndex(weapon, 98) != Address_Null &&
				TF2Attrib_HookValueInt(0, "add_onhit_addhealth", weapon) == 0
			) {
				TF2Attrib_RemoveByDefIndex(weapon, 98);
			}
		}

		if (inflictor > MaxClients) {
			GetEntityClassname(inflictor, class, sizeof(class));

			// pomson charge drains
			if (StrEqual(class, "tf_projectile_energy_ring")) {
				GetEntityClassname(weapon, class, sizeof(class));

				if (
					ItemIsEnabled(Wep_Pomson) &&
					GetItemVariant(Wep_Pomson) != 2 &&
					StrEqual(class, "tf_weapon_drg_pomson") &&
					PlayerIsInvulnerable(victim) == false &&
					(
						players[attacker].drain_victim != victim ||
						GetGameTime() - players[attacker].drain_time > 0.3
					)
				) {
					GetEntPropVector(attacker, Prop_Send, "m_vecOrigin", pos1);
					GetEntPropVector(victim, Prop_Send, "m_vecOrigin", pos2);

					damage1 = ValveRemapVal(GetVectorDistance(pos1, pos2, true), SQUARED(512.0), SQUARED(1536.0), 1.0, 0.0);

					if (TF2_GetPlayerClass(victim) == TFClass_Medic) {
						weapon1 = GetPlayerWeaponSlot(victim, TFWeaponSlot_Secondary);

						if (weapon1 > 0) {
							GetEntityClassname(weapon1, class, sizeof(class));

							if (StrEqual(class, "tf_weapon_medigun")) {
								if (
									GetEntProp(weapon1, Prop_Send, "m_bChargeRelease") == 0 ||
									GetEntProp(weapon1, Prop_Send, "m_bHolstered") == 1
								) {
									damage1 = (10.0 * (1.0 - damage1));
									damage1 = float(RoundToCeil(damage1));

									charge = GetEntPropFloat(weapon1, Prop_Send, "m_flChargeLevel");

									charge = (charge - (damage1 / 100.0));
									charge = (charge < 0.0 ? 0.0 : charge);

									if (charge > 0.1) {
										// fix 0.89999999 values
										charge += 0.001;
									}

									SetEntPropFloat(weapon1, Prop_Send, "m_flChargeLevel", charge);
								}
							}
						}
					}

					if (TF2_GetPlayerClass(victim) == TFClass_Spy) {
						damage1 = (20.0 * (1.0 - damage1));
						damage1 = float(RoundToCeil(damage1));

						charge = GetEntPropFloat(victim, Prop_Send, "m_flCloakMeter");

						charge = (charge - damage1);
						charge = (charge < 0.0 ? 0.0 : charge);

						SetEntPropFloat(victim, Prop_Send, "m_flCloakMeter", charge);
					}

					if (
						!TF2_IsPlayerInCondition(victim, TFCond_Disguised) &&
						!TF2_IsPlayerInCondition(victim, TFCond_Cloaked)
					) {
						players[attacker].drain_victim = victim;
						players[attacker].drain_time = GetGameTime();
					}
				}
			}
		}
	}
}

Action SDKHookCB_WeaponSwitch(int client, int weapon) {
	char class[64];

	int weapon_cur = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	if (
		weapon_cur > MaxClients &&
		weapon_cur != weapon
	) {
		GetEntityClassname(weapon_cur, class, sizeof(class));
		if (
			ItemIsEnabled(Wep_Pickaxe) &&
			StrEqual(class, "tf_weapon_shovel") &&
			TF2Attrib_HookValueInt(SHOVEL_STANDARD, "set_weapon_mode", weapon_cur) == SHOVEL_DAMAGE_BOOST
		) {
			// Set speed boost when holstering. This should help with client prediction when deploying.
			SetShovelSpeedBoost(weapon_cur);
		}
	}
	return Plugin_Continue;
}

void SDKHookCB_WeaponSwitchPost(int client, int weapon) {
	players[client].weapon_switch_time = GetGameTime();

	char class[64];
	if (IsValidEntity(weapon)) {
		GetEntityClassname(weapon, class, sizeof(class));

		if (
			ItemIsEnabled(Wep_Pickaxe) &&
			StrEqual(class, "tf_weapon_shovel") &&
			TF2Attrib_HookValueInt(SHOVEL_STANDARD, "set_weapon_mode", weapon) == SHOVEL_SPEED_BOOST
		) {
			// Set damage boost after deploying
			SetShovelDamageBoost(weapon);
		}
		else if (
			GetItemVariant(Wep_Vaccinator) == 1 &&
			StrEqual(class, "tf_weapon_medigun") &&
			TF2Attrib_HookValueInt(MEDIGUN_STANDARD, "set_weapon_mode", weapon) == MEDIGUN_RESIST &&
			GetEntProp(weapon, Prop_Send, "m_bChargeRelease")
		) {
			// redeploying mid-release: the chunk tail can't run again until this chunk drains, so restore
			// the resist for the time this chunk has left, otherwise the medic sits unprotected until the
			// next chunk deploys (and the patient only gets the 9s fallback from heal ticks)
			float remaining = (
				GetEntPropFloat(weapon, Prop_Send, "m_flChargeLevel") -
				GetEntDataFloat(weapon, CWeaponMedigun_m_flEndResistCharge)
			) * UberchargeReleaseRate(client);

			if (remaining > 0.0) {
				TFCond resistance = TFCond_UberBulletResist + view_as<TFCond>(GetEntProp(weapon, Prop_Send, "m_nChargeResistType"));

				if (!TF2_IsPlayerInCondition(client, resistance)) {
					TF2_AddCondition(client, resistance, remaining, client);
				}

				int patient = entities[weapon].patient;
				if (
					patient > 0 &&
					patient != client &&
					IsClientInGame(patient) &&
					!TF2_IsPlayerInCondition(patient, resistance)
				) {
					TF2_AddCondition(patient, resistance, remaining, client);
				}
			}
		}
	}
}

public Action OnPlayerRunCmd(
	int client, int& buttons, int& impulse, float vel[3], float angles[3],
	int& weapon, int& subtype, int& cmdnum, int& tickcount, int& seed, int mouse[2]
) {
	Action returnValue = Plugin_Continue;
	int weapon1;
	char class[64];

	switch (TF2_GetPlayerClass(client))
	{
		case TFClass_Scout:
		{
			if (
				GetItemVariant(Wep_BabyFace) == 1 &&
				player_weapons[client][Wep_BabyFace]
			) {
				// Release Baby Face's Blaster boost reset on jump
				if (
					buttons & IN_JUMP &&
					!players[client].holding_jump &&
					GetEntPropFloat(client, Prop_Send, "m_flHypeMeter") > 0.0 &&
					GetEntProp(client, Prop_Data, "m_nWaterLevel") <= 1 && // don't reset if swimming
					buttons & IN_DUCK == 0 && // don't reset if crouching
					(GetEntityFlags(client) & FL_ONGROUND) != 0 // don't reset if airborne, the attribute will handle air jumps
				) {
					SetEntPropFloat(client, Prop_Send, "m_flHypeMeter", 0.0);
					TF2Util_UpdatePlayerSpeed(client);
				}
			}

			if (
				ItemIsEnabled(Wep_Shortstop) &&
				player_weapons[client][Wep_Shortstop] &&
				cvar_enable_shortstop_shove.BoolValue == false &&
				IsPlayerAlive(client)
			) {
				// additional code for shortstop shove removal

				weapon1 = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
				if (weapon1 > 0) {
					GetEntityClassname(weapon1, class, sizeof(class));

					if (
						StrEqual(class, "tf_weapon_handgun_scout_primary") &&
						players[client].holding_attack2
					) {
						// mostly prevent animation glitch when holding down mouse2 at lower pings
						SetEntPropFloat(weapon1, Prop_Send, "m_flNextSecondaryAttack", GetGameTime() + 0.3);

						if (
							GetEntProp(weapon1, Prop_Send, "m_iClip1") <= 0 &&
							buttons & IN_ATTACK != 0
						) {
							// force a reload when clip is empty
							buttons |= IN_RELOAD;
							returnValue = Plugin_Changed;
						}
					}
				}
			}
		}

		case TFClass_Heavy:
		{
			if (
				GetItemVariant(Wep_Sandman) == 3 &&
				TF2_IsPlayerInCondition(client, TFCond_Dazed)
			) {
				int stun_fls = GetEntProp(client, Prop_Send, "m_iStunFlags");

				if (
					stun_fls & TF_STUNFLAG_BONKSTUCK != 0 &&
					stun_fls & TF_STUNFLAG_NOSOUNDOREFFECT == 0
				) {
					// Pre-Classless Sandman un-revs Heavies
					buttons &= ~(IN_ATTACK | IN_ATTACK2);
					returnValue = Plugin_Changed;
				}
			}
		}
	}

	if (buttons & IN_JUMP) {
		if (!players[client].holding_jump) {
			players[client].holding_jump = true;
		}
	} else {
		players[client].holding_jump = false;
	}
	if (buttons & IN_ATTACK2) {
		if (!players[client].holding_attack2) {
			players[client].holding_attack2 = true;
		}
	} else {
		players[client].holding_attack2 = false;
	}

	return returnValue;
}

// core plugin logic and functions

Action Command_DisableAll(int args) {
	for (int i = 0; i < NUM_ITEMS; i++) {
		items[i].cvar.IntValue = 0;
	}
	return Plugin_Continue;
}

Action Command_Menu(int client, int args) {
	if (client <= 0) {
		return Plugin_Handled;
	}

	if (cvar_enable.BoolValue) {
		Menu menu_main = new Menu(MenuHandler_Main, MenuAction_Select);
		menu_main.Pagination = MENU_NO_PAGINATION;
		menu_main.ExitButton = true;
		menu_main.SetTitle("%T", "REVERT_MENU_TITLE", client);

		char localizedClassInfo[64], localizedInfo[64], localizedInfoToggle[64];
		Format(localizedClassInfo, sizeof(localizedClassInfo), "%T", "REVERT_MENU_SHOW_CLASSINFO", client);
		Format(localizedInfo, sizeof(localizedInfo), "%T", "REVERT_MENU_SHOW_ALL", client);
		Format(localizedInfoToggle, sizeof(localizedInfoToggle), "%T", "REVERT_MENU_TOGGLE_LOADOUT_CHANGE", client);

		menu_main.AddItem("classinfo", localizedClassInfo);
		menu_main.AddItem("info", localizedInfo);
		menu_main.AddItem("infotoggle", localizedInfoToggle);

		if (cvar_show_moonshot.BoolValue) {
			char localizedMoonshotToggle[64];
			Format(localizedMoonshotToggle, sizeof(localizedMoonshotToggle), "%T", "REVERT_MENU_TOGGLE_MOONSHOT", client);
			menu_main.AddItem("moonshottoggle", localizedMoonshotToggle);
		}

		menu_main.Display(client, MENU_TIME_FOREVER);
	} else {
		ReplyToCommand(client, "[SM] %t", "REVERT_REVERTS_DISABLED");
	}

	return Plugin_Handled;
}

Action Command_Info(int client, int args) {
	if (client > 0) {
		ShowItemsDetails(client);
	}

	return Plugin_Handled;
}

Action Command_ClassInfo(int client, int args) {
	if (client > 0) {
		ShowClassReverts(client);
	}

	return Plugin_Handled;
}

Action Command_ToggleInfo(int client, int args) {
	if (client > 0) {
		ToggleLoadoutInfo(client);
	}

	return Plugin_Handled;
}

public Action Command_DetonateStickies(int client, int args) {
	if (CanDetonateStickiesNow(client)) {
		forcing_sticky_detonate = TF2_IsPlayerInCondition(client, TFCond_Taunting);

		char class[64];
		int weapon = GetPlayerWeaponSlot(client, TFWeaponSlot_Secondary);
		if (weapon > 0) {
			GetEntityClassname(weapon, class, sizeof(class));
			if (StrEqual(class, "tf_weapon_pipebomblauncher")) {
				SDKCall(sdkcall_CTFWeaponBase_SecondaryAttack, weapon);
			}
		}

		forcing_sticky_detonate = false;
	}
	return Plugin_Handled;
}

void SetConVarMaybe(ConVar cvar, const char[] value, bool maybe) {
	maybe ? cvar.SetString(value) : cvar.RestoreDefault();
}

/**
 * Define an item used for reverts.
 *
 * @param key				Key for item used for the cvar and as the item name key in
 * 							the translation file.
 * @param desc				Key for description of the item in the translation file.
 * @param flags				Class flags.
 * @param wep_enum			Weapon enum, this identifies a weapon.
 */
void ItemDefine(const char[] key, const char[] desc, int flags, int wep_enum) {
	strcopy(items[wep_enum].key, sizeof(items[].key), key);
	strcopy(items_desc[wep_enum][0], sizeof(items_desc[][]), desc);
	items[wep_enum].flags = flags;
	items[wep_enum].num_variants = 0;
}

/**
 * Define an item variant.
 *
 * @param wep_enum		Weapon enum.
 * @param desc			Key for description of the item variant in the translation file.
 */
void ItemVariant(int wep_enum, const char[] desc) {
	int variant_idx = ++items[wep_enum].num_variants;

	if (items[wep_enum].num_variants > MAX_VARIANTS) {
		items[wep_enum].num_variants = MAX_VARIANTS;
		LogError("Tried to define more than %d variants for %s. Try increasing MAX_VARIANTS define in the source code", MAX_VARIANTS, items[wep_enum].key);
		return;
	}

	strcopy(items_desc[wep_enum][variant_idx], sizeof(items_desc[][]), desc);
}

void ItemFinalize() {
	int idx;
	char cvar_name[64];
	char cvar_desc[2048];

	for (idx = 0; idx < NUM_ITEMS; idx++) {
		if (items[idx].cvar != null) {
			SetFailState("Tried to initialize items more than once");
		}

		// Skip undefined items, otherwise an exception is thrown
		if (strlen(items[idx].key) == 0)
			continue;

		Format(cvar_name, sizeof(cvar_name), "sm_reverts__item_%s", items[idx].key);
		Format(cvar_desc, sizeof(cvar_desc), (PLUGIN_NAME ... " - Revert nerfs to %T\n\n"), items[idx].key, LANG_SERVER);
		StrCat(cvar_desc, sizeof(cvar_desc), "0: Disable\n");
		char item_desc[256];
		Format(item_desc, sizeof(item_desc), "1: %T\n", items_desc[idx][0], LANG_SERVER);
		StrCat(cvar_desc, sizeof(cvar_desc), item_desc);
		for (int i = 1; i <= items[idx].num_variants; i++) {
			Format(item_desc, sizeof(item_desc), "%d: %T\n", i + 1, items_desc[idx][i], LANG_SERVER);
			StrCat(cvar_desc, sizeof(cvar_desc), item_desc);
		}

		items[idx].cvar = CreateConVar(cvar_name, items[idx].flags & ITEMFLAG_DISABLED == 0 ? "1" : "0", cvar_desc, FCVAR_NOTIFY, true, 0.0, true, float(items[idx].num_variants + 1));
#if defined MEMORY_PATCHES
		if (
			g_bPatchesAvailable &&
			items[idx].flags & ITEMFLAG_MEMPATCH
		) {
			items[idx].cvar.AddChangeHook(OnMemPatchCvarChanged);
		}
#endif
	}
}

/**
 * Check if an item is enabled.
 *
 * @param wep_enum		Weapon enum.
 * @return				True if an item revert is enabled on the server, false otherwise.
 */
bool ItemIsEnabled(int wep_enum) {
	return cvar_enable.BoolValue && items[wep_enum].cvar.IntValue >= 1;
}

/**
 * Get the item variant enabled on a server.
 *
 * @param wep_enum		Weapon enum.
 * @return				The weapon variant.
 */
int GetItemVariant(int wep_enum) {
	return cvar_enable.BoolValue ? items[wep_enum].cvar.IntValue - 1 : -1;
}

int MenuHandler_Main(Menu menu, MenuAction action, int param1, int param2) {
	switch (action) {
		case MenuAction_Select: {
			char info[64];
			GetMenuItem(menu, param2, info, sizeof(info));

			if (StrEqual(info, "info")) {
				RevertInfoMenu(param1);
			}
			else if (StrEqual(info, "classinfo")) {
				ShowClassReverts(param1);
			}
			else if (StrEqual(info, "infotoggle")) {
				ToggleLoadoutInfo(param1);
			}
			else if (StrEqual(info, "moonshottoggle")) {
				ToggleMoonshotMessage(param1);
			}
		}
		case MenuAction_End: {
			delete menu;
		}
	}

	return 0;
}

int MenuHandler_Info(Menu menu, MenuAction action, int param1, int param2) {
	switch (action) {
		case MenuAction_Select: {
			char info[64];
			GetMenuItem(menu, param2, info, sizeof(info));
			char msg[256];
			int variant_idx;

			for (int idx = 0; idx < NUM_ITEMS; idx++) {
				if (ItemIsEnabled(idx)) {
					if (StrEqual(info,items[idx].key)) {
						variant_idx = GetItemVariant(idx);
						if (variant_idx > -1) {
							Format(msg, sizeof(msg), "{gold}%T {lightgreen}- %T", items[idx].key, param1, items_desc[idx][variant_idx], param1);
							CPrintToChat(param1, "%s", msg);
							break;
						}
					}
				}
			}
			RevertInfoMenu(param1,menu.Selection);
		}
		case MenuAction_End: {
			delete menu;
		}
	}

	return 0;
}

void RevertInfoMenu(int client, int selection = 0){
	if (!cvar_enable.BoolValue) return;

	Menu menu_info = new Menu(MenuHandler_Info, MenuAction_Select);
	menu_info.SetTitle("%T", "REVERT_MENU_TITLE", client);

	int count;
	char item_name[64];
	for (int idx = 0; idx < NUM_ITEMS; idx++) {
		if (ItemIsEnabled(idx)) {
			Format(item_name,sizeof(item_name),"%T",items[idx].key,client);
			menu_info.AddItem(items[idx].key,item_name);
			count++;
		}
	}

	if (count) menu_info.DisplayAt(client, selection, MENU_TIME_FOREVER);
}

void ShowItemsDetails(int client) {
	int idx;
	int count;
	char msg[NUM_ITEMS][256];
	int variant_idx;

	count = 0;

	if (cvar_enable.BoolValue) {
		for (idx = 0; idx < NUM_ITEMS; idx++) {
			if (ItemIsEnabled(idx)) {
				variant_idx = GetItemVariant(idx);
				if (variant_idx > -1) {
					Format(msg[count], sizeof(msg[]), "%T - %T", items[idx].key, client, items_desc[idx][variant_idx], client);
					count++;
				}
			}
		}
	}

	ReplyToCommand(client, "[SM] %t", "REVERT_PRINT_TO_CONSOLE_HINT");

	PrintToConsole(client, "\n");
	PrintToConsole(client, "%t", "REVERT_ENABLED_REVERTS_HINT");

	if (count > 0) {
		for (idx = 0; idx < sizeof(msg); idx++) {
			if (strlen(msg[idx]) > 0) {
				PrintToConsole(client, "  %s", msg[idx]);
			}
		}
	} else {
		PrintToConsole(client, "%t :\\", "REVERT_EMPTY_REVERTS");
	}

	PrintToConsole(client, "");
}

void ShowClassReverts(int client) {
	int idx;
	int count;
	char msg[NUM_ITEMS][256];
	int class_idx;
	TFTeam team;
	int variant_idx;

	count = 0;
	class_idx = view_as<int>(TF2_GetPlayerClass(client)) - 1;
	team = TF2_GetClientTeam(client);

	// Return if unknown class or in spectator/unassigned team
	if (
		(team == TFTeam_Unassigned) ||
		(team == TFTeam_Spectator)
	) {
		ReplyToCommand(client, "You need to be in a team to use this command");
		return;
	} else if (class_idx == -1) {
		ReplyToCommand(client, "Your class needs to be valid to use this command");
		return;
	}

	if (cvar_enable.BoolValue) {
		for (idx = 0; idx < NUM_ITEMS; idx++) {
			if (ItemIsEnabled(idx)) {
				variant_idx = GetItemVariant(idx);
				if (variant_idx > -1) {
					if (items[idx].flags & (1 << class_idx) == 0)
						continue;
					Format(msg[count], sizeof(msg[]), "{gold}%T {lightgreen}- %T", items[idx].key, client, items_desc[idx][variant_idx], client);
					count++;
				}
			}
		}
	}

	ReplyToCommand(client, "%t", "REVERT_ENABLED_CLASS_REVERTS_HINT", class_names[class_idx]);

	if (count > 0) {
		for (idx = 0; idx < sizeof(msg); idx++) {
			if (strlen(msg[idx]) > 0) {
				CReplyToCommand(client, "%s", msg[idx]);
			}
		}
	} else {
		CReplyToCommand(client, "{lightgreen}%t :\\", "REVERT_EMPTY_CLASS_REVERTS", class_names[class_idx]);
	}
}

void ToggleLoadoutInfo(int client) {
	if (AreClientCookiesCached(client))
	{
		int config_value = g_hClientMessageCookie.GetInt(client, cvar_no_reverts_info_by_default.BoolValue ? 1 : 0);
		ReplyToCommand(client, "%t", config_value ? "REVERT_LOADOUT_CHANGE_ENABLED" : "REVERT_LOADOUT_CHANGE_DISABLED");
		g_hClientMessageCookie.SetInt(client, config_value ? 0 : 1);
	}
}

void ToggleMoonshotMessage(int client) {
	if (AreClientCookiesCached(client)) {
		int configValue = g_hClientShowMoonshot.GetInt(client, 1);
		ReplyToCommand(client, "%t", configValue ? "REVERT_MOONSHOT_DISABLED" : "REVERT_MOONSHOT_ENABLED");
		g_hClientShowMoonshot.SetInt(client, configValue ? 0 : 1);
	}
}

// miscellaneous functions

/**
 * Removes projectiles and optionally damages players in front of the Short Circuit user.
 *
 * @param owner					Client index of the player using the Short Circuit.
 * @param weapon				Entity index of the Short Circuit weapon being used.
 * @param base_amount			Amount of metal to consume on use (default 0 for none).
 * @param amount_per_destroyed	Additional metal to consume per destroyed projectile (default 0 for none).
 * @param damage				Damage to apply to players hit (default 0.0 for none).
 */
void ShortCircuitShockAttack(int owner, int weapon, int base_amount = 0, int amount_per_destroyed = 0, float damage = 0.0) {
	// Old Short Circuit logic, derived from the pre-JI leak

	players[owner].circuit_collected_entcount = 0;

	// Always consume base amount
	if (base_amount) {
		int ammo_type = GetEntProp(weapon, Prop_Send, "m_iPrimaryAmmoType");
		int ammo = GetEntProp(owner, Prop_Data, "m_iAmmo", 4, ammo_type);
		SetEntProp(owner, Prop_Data, "m_iAmmo", intMax(ammo - base_amount, 0), 4, ammo_type);
	}

	TF2Util_StartLagCompensation(owner);

	// Setup box
	float angles[3], fwd[3];
	GetClientEyeAngles(owner, angles);
	GetAngleVectors(angles, fwd, NULL_VECTOR, NULL_VECTOR);

	float size[3] = {128.0, 128.0, 64.0};
	ScaleVector(fwd, 128.0); // Valve's code chose the largest dimension to determine the effect area size

	float eyepos[3], center[3];
	GetClientEyePosition(owner, eyepos);
	AddVectors(eyepos, fwd, center);

	float mins[3], maxs[3];
	SubtractVectors(center, size, mins);
	AddVectors(center, size, maxs);

	// Enumerate entities within the box. Rest of the logic is handled in the callback.
	DataPack pack = new DataPack();
	pack.Reset();
	pack.WriteFloat(damage);
	pack.WriteCell(owner);
	pack.WriteCell(weapon);
	pack.WriteCell(amount_per_destroyed);
	TR_EnumerateEntitiesBox(mins, maxs, PARTITION_NON_STATIC_EDICTS, TraceEnumerator_ShortCircuit, pack);
	delete pack;

	TF2Util_FinishLagCompensation(owner);
}

bool TraceEnumerator_ShortCircuit(int entity, any data) {
	char class[64];
	if (
		!IsValidEntity(entity) ||
		!(GetEntityFlags(entity) & (FL_CLIENT|FL_FAKECLIENT|FL_GRENADE))
		// ^ Valve passed these entity flags for the UTIL_EntitiesInBox call
	) {
		return true; // skip
	}

	DataPack pack = data;
	pack.Reset();
	float damage = pack.ReadFloat();

	// Only consider players if damage should be dealt to them
	bool is_player = (
		entity >= 1 && entity <= MaxClients &&
		damage > 0.0 && IsPlayerAlive(entity)
	);

	if (!is_player) {
		GetEntityClassname(entity, class, sizeof(class));
	}

	// Skip entities that are neither valid players nor relevant projectiles.
	if (
		!is_player &&
		(
			!StrStartsWith(class, "tf_projectile_") ||
			StrStartsWith(class, "tf_projectile_spell") ||
			StrEqual(class, "tf_projectile_energy_ring") ||
			StrEqual(class, "tf_projectile_grapplinghook") ||
			StrEqual(class, "tf_projectile_syringe") ||
			// Don't target arrows that have hit something
			(
				GetEntityMoveType(entity) == MOVETYPE_NONE &&
				(
					StrEqual(class, "tf_projectile_arrow") ||
					StrEqual(class, "tf_projectile_healing_bolt")
				)
			)
		)
	) {
		return true;
	}

	int owner = pack.ReadCell();
	if (
		owner == entity ||
		AreEntitiesOnSameTeam(owner, entity) ||
		is_player && GetClientTeam(entity) == view_as<int>(TFTeam_Spectator)
	) {
		return true;
	}

	// Require a clear line of sight to the target
	float eyepos[3], los_target[3];
	GetClientEyePosition(owner, eyepos);
	if (is_player) {
		GetClientEyePosition(entity, los_target); // eye to eye
	} else {
		GetEntPropVector(entity, Prop_Send, "m_vecOrigin", los_target);
	}
	TR_TraceRayFilter(eyepos, los_target, MASK_SOLID_BRUSHONLY, RayType_EndPoint, TraceFilter_ShortCircuitLOS, entity);
	if (TR_DidHit()) {
		return true; // no line of sight
	}

	players[owner].circuit_collected_entcount++;
	if (players[owner].circuit_collected_entcount > 64) {
		return false; // stop enumerating, we're done
	}

	int weapon = pack.ReadCell();
	int amount_per_destroyed = pack.ReadCell();

	int ammo_type = GetEntProp(weapon, Prop_Send, "m_iPrimaryAmmoType");
	int ammo = GetEntProp(owner, Prop_Data, "m_iAmmo", 4, ammo_type);
	if (
		amount_per_destroyed > 0 &&
		ammo < amount_per_destroyed
	) {
		return false; // Not enough ammo, stop here
	}

	// for damage position and particle effect
	float offset[3];
	WorldSpaceCenter(entity, offset);

	bool hit = false;
	if (is_player) {
		hit = true;

		// damage players
		SDKHooks_TakeDamage(entity, weapon, owner, damage, DMG_SHOCK, weapon, NULL_VECTOR, offset, false);
	}
	else if (entity > MaxClients) {
		hit = true;

		// destroy projectiles
		if (
			StrEqual(class, "tf_projectile_pipe_remote") &&
			GetEntProp(entity, Prop_Send, "m_bTouched")
		) {
			// deal damage to stickies to award achievement progress
			SDKHooks_TakeDamage(entity, weapon, owner, 1.0, DMG_BULLET, weapon, NULL_VECTOR, offset);
		} else {
			RemoveEntity(entity);
		}
	}

	if (hit) {
		// remove ammo per hit
		if (amount_per_destroyed > 0) {
			SetEntProp(owner, Prop_Data, "m_iAmmo", intMax(ammo - amount_per_destroyed, 0), 4, ammo_type);
		}

		// play sound where the target is
		EmitGameSoundToAll("Weapon_BarretsArm.Shot", entity);

		// "Horribly hacked muzzle position" t. Valve
		float start[3], fwd[3], right[3], up[3];
		GetClientEyeAngles(owner, start);
		GetAngleVectors(start, fwd, right, up);

		ScaleVector(fwd, 40.0);
		ScaleVector(right, 15.0);
		ScaleVector(up, -10.0);

		GetClientEyePosition(owner, start);
		AddVectors(start, fwd, start);
		AddVectors(start, right, start);
		AddVectors(start, up, start);

		// show particle effect
		ParticleEffectComplex(
			"dxhr_arm_muzzleflash",
			start,
			.entity = entity,
			.attach_type = PATTACH_CUSTOMORIGIN,
			.control_point1_attach_type = PATTACH_WORLDORIGIN,
			.control_point1_offset = offset
		);
	}
	return true; // Continue enumerating
}

bool TraceFilter_ShortCircuitLOS(int entity, int contentsmask, any data) {
	// ignore target itself
	if (entity == data) {
		return false;
	}

	// ignore world
	if (entity == 0) {
		return true;
	}

	// ignore players
	if (entity >= 1 && entity <= MaxClients) {
		return false;
	}

	// MASK_SOLID_BRUSHONLY only tests solid brush models. This skips buildings,
	// projectiles, props and non-solid brushes.
	if (
		GetEntProp(entity, Prop_Send, "m_nSolidType") != SOLID_BSP ||
		(GetEntProp(entity, Prop_Send, "m_usSolidFlags") & FSOLID_NOT_SOLID)
	) {
		return false;
	}

	// Respawn room brushes only collide with players.
	if (GetEntProp(entity, Prop_Send, "m_CollisionGroup") == TFCOLLISION_GROUP_RESPAWNROOMS) {
		return false;
	}

	return true;
}

bool CanDetonateStickiesNow(int client) {
	if (client < 1 || client > MaxClients)
		return false;

	if (!IsClientInGame(client))
		return false;

	if (!IsPlayerAlive(client))
		return false;

	if (TF2_GetPlayerClass(client) != TFClass_DemoMan)
		return false;

	// Taunting is the only refusal this revert lifts, and only when enabled
	if (
		TF2_IsPlayerInCondition(client, TFCond_Taunting) &&
		!cvar_sticky_taunt_detonate.BoolValue
	) {
		return false;
	}

	if (GetEntProp(client, Prop_Send, "m_bViewingCYOAPDA") != 0)
		return false;

	// PASS Time: the ball carrier may always attack (vanilla returns true here)
	if (GetEntProp(client, Prop_Send, "m_bHasPasstimeBall") != 0)
		return true;

	if (TF2_IsPlayerInCondition(client, TFCond_Bonked))
		return false;

	if (TF2_IsPlayerInCondition(client, TFCond_HalloweenKart))
		return false;

	if (
		GameRules_GetProp("m_iRoundState") == GR_STATE_TEAM_WIN &&
		GetClientTeam(client) != GameRules_GetProp("m_iWinningTeam")
	) {
		return false;
	}

	if (TF2Attrib_HookValueInt(0, "no_attack", client) != 0)
		return false;

	return true;
}

void VaccinatorHealOnMatchedDamage(int victim, TFCond deployed, TFCond passive, float damage) {
	int provider;
	if (TF2_IsPlayerInCondition(victim, deployed)) {
		provider = TF2Util_GetPlayerConditionProvider(victim, deployed);
	} else if (TF2_IsPlayerInCondition(victim, passive)) {
		provider = TF2Util_GetPlayerConditionProvider(victim, passive);
	} else {
		return;
	}

	if (
		provider >= 1 && provider <= MaxClients &&
		provider != victim
	) {
		float heal_fraction = GetItemVariant(Wep_Vaccinator) == 0 ? 0.10 : 0.25;
		int heal = RoundToFloor(damage * heal_fraction);
		TF2Util_TakeHealth(provider, float(heal));

		Event event = CreateEvent("player_healonhit", true);
		if (event != null) {
			event.SetInt("amount", heal);
			event.SetInt("entindex", provider);
			event.Fire();
		}
	}
}

void VaccinatorHandleCrits(int victim, TFCond deployed, TFCond passive, const char[] drain_attrib) {
	bool deployed_active = TF2_IsPlayerInCondition(victim, deployed);
	if (
		deployed_active ||
		TF2_IsPlayerInCondition(victim, passive)
	) {
		TFCond resist = deployed_active ? deployed : passive;
		int provider = TF2Util_GetPlayerConditionProvider(victim, resist);

		if (provider >= 1 && provider <= MaxClients) {
			int medigun = GetPlayerWeaponSlot(provider, TFWeaponSlot_Secondary);
			if (
				medigun > 0 &&
				HasEntProp(medigun, Prop_Send, "m_flChargeLevel") &&
				TF2Attrib_HookValueInt(MEDIGUN_STANDARD, "set_weapon_mode", medigun) == MEDIGUN_RESIST
			) {
				if (deployed_active) {
					// crits drain charge by the resist-specific value (medigun_crit_*_percent_bar_deplete)
					float drain = TF2Attrib_HookValueFloat(0.0, drain_attrib, provider);
					float charge = GetEntPropFloat(medigun, Prop_Send, "m_flChargeLevel");
					SetEntPropFloat(medigun, Prop_Send, "m_flChargeLevel", floatMax(charge - drain, 0.0));
				}
				else if (GetEntPropFloat(medigun, Prop_Send, "m_flChargeLevel") > 0.0) {
					// 100% crit resistance on passive resist
					TF2Attrib_AddCustomPlayerAttribute(victim, "dmg taken from crit increased", 0.0, 0.001);
				}
			}
		}
	}
}

float UberchargeReleaseRate(int owner) {
	float rate = cvar_ref_weapon_medigun_chargerelease_rate.FloatValue;
	if (owner >= 1 && owner <= MaxClients) {
		rate = TF2Attrib_HookValueFloat(rate, "add_uber_time", owner);
	}
	return rate;
}

void EndVaccinatorBubble(int medigun, int medic) {
	// no early out on patient == -1: a bubble deployed and ended in the same frame (deploy then
	// death) is never seen by the per-frame pass, so the sweep must not depend on that tracking
	entities[medigun].patient = -1;

	// vanilla hands out the uber resist for chargerelease_rate + 1 seconds on every heal tick and
	// never removes it (the resist TestAndExpireChargeEffect calls are commented out), so the
	// reverted bubble has to drop it itself. only remove conds this medic provided.
	TFCond resistance = TFCond_UberBulletResist + view_as<TFCond>(GetEntProp(medigun, Prop_Send, "m_nChargeResistType"));
	for (int i = 1; i <= MaxClients; i++) {
		if (
			IsClientInGame(i) &&
			TF2_IsPlayerInCondition(i, resistance) &&
			TF2Util_GetPlayerConditionProvider(i, resistance) == medic
		) {
			TF2_RemoveCondition(i, resistance);
		}
	}
}

void SetShovelDamageBoost(int entity) {
	TF2Attrib_SetByDefIndex(entity, 115, 1.0); // mod shovel damage boost
	TF2Attrib_SetByDefIndex(entity, 235, 0.0); // mod shovel speed boost
}

void SetShovelSpeedBoost(int entity) {
	TF2Attrib_SetByDefIndex(entity, 115, 0.0); // mod shovel damage boost
	TF2Attrib_SetByDefIndex(entity, 235, 2.0); // mod shovel speed boost
}

bool CheckHonorbound(int client, int weapon = -1) {
	return (
		GetEntProp(client, Prop_Send, "m_iKillCountSinceLastDeploy") == 0 &&
		GetGameTime() >= GetEntPropFloat(client, Prop_Send, "m_flFirstPrimaryAttack") &&
		TF2Attrib_HookValueInt(0, "honorbound", (weapon > 0) ? weapon : client) == -1
	);
}

// next frame events

void SetMeleeCrit(int userid) {
	int client = GetClientOfUserId(userid);
	if (!IsClientInGame(client))
		return;

	SetEntProp(client, Prop_Send, "m_iNextMeleeCrit", MELEE_CRIT);
}

void SetDemoChargeMeter(DataPack pack) {
	pack.Reset();

	int client = GetClientOfUserId(pack.ReadCell());
	float charge = pack.ReadFloat();

	delete pack;

	if (!IsClientInGame(client))
		return;

	SetEntPropFloat(client, Prop_Send, "m_flChargeMeter", clamp(charge, 0.0, 100.0));
}

void SetNextTauntStartTime(DataPack pack) {
	pack.Reset();

	int client = GetClientOfUserId(pack.ReadCell());
	float time = pack.ReadFloat();

	delete pack;

	if (!IsClientInGame(client))
		return;

	SetEntDataFloat(client, CTFPlayer_m_flTauntNextStartTime, time, true);
}

// dynamic hooks and detours

MRESReturn DHookCallback_CTFWeaponBase_PrimaryAttack_Pre(int entity) {
	int owner;
	char class[64];

	owner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
	if (owner > 0) {
		GetEntityClassname(entity, class, sizeof(class));

		if (
			ItemIsEnabled(Wep_ShortCircuit) &&
			StrEqual(class, "tf_weapon_mechanical_arm")
		) {
			// short circuit primary fire
			// Base amount is 0 because we rely on the default primary fire metal consumption (5)
			switch (GetItemVariant(Wep_ShortCircuit)) {
				case 1, 2: {
					if (GetEntProp(owner, Prop_Data, "m_nWaterLevel") != 3) {
						ShortCircuitShockAttack(owner, entity, .amount_per_destroyed = 15);
					}
				}
				case 3: {
					// Smissmas 2013 allows firing underwater
					ShortCircuitShockAttack(owner, entity);
				}
			}
		}
		else if (
			ItemIsEnabled(Wep_BazaarBargain) &&
			StrEqual(class, "tf_weapon_sniperrifle_decap") &&
			TF2_IsPlayerInCondition(owner, TFCond_Slowed)
		) {
			// Bazaar Bargain: lose a head by default. This gets overridden if you hit a headshot
			players[owner].bazaar_shot = BAZAAR_LOSE;
		}
	}

	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFWeaponBase_SecondaryAttack_Pre(int entity) {
	int idx;
	int owner;
	char class[64];
	int ammo;

	GetEntityClassname(entity, class, sizeof(class));

	owner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");

	if (owner > 0) {
		int index = GetEntProp(entity, Prop_Send, "m_iItemDefinitionIndex");
		if (
			StrEqual(class, "tf_weapon_flamethrower") ||
			StrEqual(class, "tf_weapon_rocketlauncher_fireball")
		) {
			if (
				ItemIsEnabled(Wep_Backburner) &&
				TF2Attrib_HookValueInt(0, "airblast_disabled", entity) &&
				IsPlayerAlive(owner) &&
				(index == 40 || index == 1146) // backburner and festive backburner
			) {
				// fix airblast bug with no airblast backburner variants
				// (after respawn, press M1 then M2 quickly for phantom airblast that can only be seen by other players)
				return MRES_Supercede;
			}

			// airblast set type cvar
			SetConVarMaybe(cvar_ref_tf_airblast_cray, "0", ItemIsEnabled(Feat_Airblast));
		}
		else if (
			ItemIsEnabled(Wep_ShortCircuit) &&
			StrEqual(class, "tf_weapon_mechanical_arm")
		) {
			// short circuit secondary fire

			if (GetItemVariant(Wep_ShortCircuit) == 0) {

				SetEntPropFloat(entity, Prop_Send, "m_flNextPrimaryAttack", GetGameTime() + 0.67);
				SetEntPropFloat(entity, Prop_Send, "m_flNextSecondaryAttack", GetGameTime() + 0.67);

				int ammo_type = GetEntProp(entity, Prop_Send, "m_iPrimaryAmmoType");
				ammo = GetEntProp(owner, Prop_Data, "m_iAmmo", 4, ammo_type);

				if (
					ammo >= 15 &&
					GetEntProp(owner, Prop_Data, "m_nWaterLevel") != 3
				) {
					for (idx = 1; idx <= MaxClients; idx++) {
						if (
							IsClientInGame(idx) &&
							(
								idx != owner ||
								ammo < 65
							)
						) {
							EmitGameSoundToClient(idx, "Weapon_BarretsArm.Shot", owner);
						}
					}
					ShortCircuitShockAttack(owner, entity, 15, .damage = 20.0);
				}
			}

			return MRES_Supercede;
		}
		else if (
			ItemIsEnabled(Wep_Shortstop) &&
			cvar_enable_shortstop_shove.BoolValue == false &&
			StrEqual(class, "tf_weapon_handgun_scout_primary")
		) {
			// shortstop shove removal
			return MRES_Supercede;
		}
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFWeaponBase_SecondaryAttack_Post(int entity) {
	int owner;
	char class[64];

	GetEntityClassname(entity, class, sizeof(class));
	owner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
	if (
		owner > 0 &&
		StrEqual(class, "tf_weapon_lunchbox")
	) {
		int lunchbox = GetEntDataEnt2(entity, CTFLunchBox_m_hThrownPowerUp);
		if (
			lunchbox > 0 &&
			(
				ItemIsEnabled(Feat_Lunchbox) && player_weapons[owner][Feat_Lunchbox] ||
				ItemIsEnabled(Wep_Sandvich) && player_weapons[owner][Wep_Sandvich] ||
				GetItemVariant(Wep_BuffaloSteak) >= 1 && player_weapons[owner][Wep_BuffaloSteak]
			)
		) {
			dhook_CTFPowerup_MyTouch.HookEntity(Hook_Pre, lunchbox, DHookCallback_CHealthKit_MyTouch_Pre);
		}
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFLunchBox_DrainAmmo_Pre(int entity) {
	int owner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");

	if (
		GetItemVariant(Wep_Sandvich) == 0 &&
		player_weapons[owner][Wep_Sandvich]
	) {
		return MRES_Supercede;
	}

	// no cooldown when steak is eaten at full health for pre-Manniversary variants
	if (
		GetItemVariant(Wep_BuffaloSteak) >= 1 &&
		player_weapons[owner][Wep_BuffaloSteak] &&
		GetClientHealth(owner) >= SDKCall(sdkcall_GetMaxHealth, owner)
	) {
		return MRES_Supercede;
	}

	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFBaseRocket_GetRadius_Post(int entity, DHookReturn returnValue) {
	int owner = GetEntityOwner(entity);
	if (
		owner >= 1 && owner <= MaxClients &&
		ItemIsEnabled(Wep_Airstrike) &&
		TF2_IsPlayerInCondition(owner, TFCond_BlastJumping) &&
		TF2Attrib_HookValueFloat(1.0, "rocketjump_attackrate_bonus", owner) != 1.0
	) {
		returnValue.Value = view_as<float>(returnValue.Value) * 1.25;
		return MRES_Override;
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFPlayer_CalculateMaxSpeed_Post(int client, DHookReturn returnValue) {
	if (IsClientInGame(client) && IsPlayerAlive(client)) {
		float multiplier = 1.0;

		// Pre-April 2010 Sandman has no base movement penalty
		if (
			GetItemVariant(Wep_Sandman) == 1 &&
			TF2_IsPlayerInCondition(client, TFCond_Dazed) &&
			!TF2_IsPlayerInCondition(client, TFCond_HalloweenBombHead)
		) {
			int stun_fls = GetEntProp(client, Prop_Send, "m_iStunFlags");
			if (
				stun_fls & TF_STUNFLAG_THIRDPERSON != 0 &&
				stun_fls & TF_STUNFLAG_GHOSTEFFECT == 0
			) {
				multiplier /= 0.5; // undo 50% speed penalty
			}
		}

		if (TF2_GetPlayerClass(client) == TFClass_Scout) {
			if (
				ItemIsEnabled(Wep_CritCola) &&
				TF2_IsPlayerInCondition(client, TFCond_CritCola) &&
				player_weapons[client][Wep_CritCola]
			) {
				// Crit-a-Cola speed boost.
				multiplier *= 1.25;
			}

			if (
				GetItemVariant(Wep_BabyFace) == 1 &&
				player_weapons[client][Wep_BabyFace]
			) {
				// Release Baby Face's Blaster proper speed application.
				float boost = GetEntPropFloat(client, Prop_Send, "m_flHypeMeter");
				multiplier *= ValveRemapVal(boost, 0.0, 100.0, 1.0, 2.0) / ValveRemapVal(boost, 0.0, 100.0, 1.0, 1.45);
			}
		}

		if (
#if defined MEMORY_PATCHES
			!g_bPatchesAvailable &&
#endif
			ItemIsEnabled(Wep_BuffaloSteak) &&
			TF2_GetPlayerClass(client) == TFClass_Heavy &&
			TF2_IsPlayerInCondition(client, TFCond_CritCola)
		) {
			// Buffalo Steak Sandvich Pre-JI speed boost revert.

			const float heavy_base_speed = 230.0;
			float steak_boost_cap = heavy_base_speed * 1.35;

			if (view_as<float>(returnValue.Value) < steak_boost_cap) {
				multiplier *= 1.35 / 1.30;
			}

			if (GetItemVariant(Wep_BuffaloSteak) == 1) {
				// apply various movespeed modifications

				if (TF2_IsPlayerInCondition(client, TFCond_SpeedBuffAlly)) {
					multiplier *= 1.4;
				}

				multiplier = TF2Attrib_HookValueFloat(multiplier, "mult_player_movespeed", client);

				int weapon = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
				if (weapon > 0) {
					multiplier = TF2Attrib_HookValueFloat(multiplier, "mult_player_movespeed_active", weapon);
				}
			}
		}

		if (multiplier != 1.0) {
			returnValue.Value = view_as<float>(returnValue.Value) * multiplier;
			return MRES_Override;
		}
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFPlayer_CanDisguise_Pre(int client, DHookReturn returnValue) {
	if (
		ItemIsEnabled(Wep_EternalReward) &&
		IsClientInGame(client) && IsPlayerAlive(client) &&
		TF2_GetPlayerClass(client) == TFClass_Spy
	) {
		// The "cannot disguise" attribute blocks disguising as backstab victim
		// In Mann vs Machine the time window is longer because backstabs drop your disguise first
		if (
			(GetGameTime() - players[client].backstab_time) < (playing_mvm ? 2.0 : 0.5) &&
			TF2Attrib_HookValueInt(0, "set_cannot_disguise", client) == 1
		) {
			// Temporarily cancel out the attribute so backstab disguises work
			TF2Attrib_AddCustomPlayerAttribute(client, "cannot disguise", -1.0, 0.001);
		}
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CAmmoPack_MyTouch_Pre(int entity, DHookReturn returnValue, DHookParam parameters) {
	int client = parameters.Get(1);
	if (
		client > 0 &&
		client <= MaxClients
	) {
		switch (TF2_GetPlayerClass(client)) {
			case TFClass_DemoMan:
			{
				if (
					GetItemVariant(Wep_Persian) == 1 &&
					TF2Attrib_HookValueInt(0, "ammo_becomes_health", client) == 1
				) {
					players[client].deny_metal_collection = true;
				}
			}
		}
	}

	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFProjectile_Arrow_BuildingHealingArrow_Pre(int entity, DHookParam parameters) {
	int building = parameters.Get(1);
	if (IsValidEntity(building)) {
		entities[building].bolt_heal = false;

		if (
			ItemIsEnabled(Wep_Wrangler) &&
			HasEntProp(building, Prop_Send, "m_nShieldLevel")
		) {
			// Fake unshielded state to allow full healing
			entities[building].old_shield = GetEntProp(building, Prop_Send, "m_nShieldLevel");
			SetEntProp(building, Prop_Send, "m_nShieldLevel", SHIELD_NONE);
		}

		int attacker = GetEntityOwner(entity);
		if (
			ItemIsEnabled(Wep_RescueRanger) &&
			attacker >= 1 && attacker <= MaxClients
		) {
			players[attacker].old_metal = -1;

			if (TF2Attrib_HookValueInt(0, "arrow_heals_buildings", attacker) > 0) {
				entities[building].bolt_heal = true;

				// Fake the metal count to allow for free healing
				players[attacker].old_metal = GetEntProp(attacker, Prop_Data, "m_iAmmo", 4, TF_AMMO_METAL);
				SetEntProp(attacker, Prop_Data, "m_iAmmo", 200, 4, TF_AMMO_METAL);
			}
		}
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CBaseObject_Command_Repair_Pre(int entity, DHookReturn returnValue, DHookParam parameters) {
	MRESReturn ret = MRES_Ignored;
	if (
		ItemIsEnabled(Wep_RescueRanger) &&
		entities[entity].bolt_heal
	) {
		entities[entity].bolt_heal = false;

		// Set health-to-metal ratio to 1 such that the heal amount is not a multiple of 4 and can be any integer.
		// Note that teleporters override this value to 5, which cannot be changed with this virtual hook alone.
		parameters.Set(4, 1.0);
		ret = MRES_ChangedHandled;
	}
	if (
		ItemIsEnabled(Wep_Gunslinger) &&
		GetEntProp(entity, Prop_Send, "m_bMiniBuilding") &&
		GetEntProp(entity, Prop_Send, "m_iObjectType") == view_as<int>(TFObject_Sentry)
	) {
		// Prevent repair for mini sentries
		returnValue.Value = 0;
		ret = MRES_Supercede;
	}
	return ret;
}

MRESReturn DHookCallback_CTFProjectile_Arrow_BuildingHealingArrow_Post(int entity, DHookParam parameters) {
	int building = parameters.Get(1);
	if (IsValidEntity(building)) {
		entities[building].bolt_heal = false;

		if (
			ItemIsEnabled(Wep_Wrangler) &&
			HasEntProp(building, Prop_Send, "m_nShieldLevel")
		) {
			// Restore the sentry's shield
			SetEntProp(building, Prop_Send, "m_nShieldLevel", entities[building].old_shield);
		}
	}

	int attacker = GetEntityOwner(entity);
	if (
		ItemIsEnabled(Wep_RescueRanger) &&
		attacker >= 1 && attacker <= MaxClients &&
		players[attacker].old_metal >= 0
	) {
		// Restore the metal count
		SetEntProp(attacker, Prop_Data, "m_iAmmo", players[attacker].old_metal, 4, TF_AMMO_METAL);
		players[attacker].old_metal = -1;
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFProjectile_HealingBolt_ImpactTeamPlayer_Pre(int entity, DHookParam parameters) {
	int owner = GetEntityOwner(entity);
	if (owner >= 1 && owner <= MaxClients) {
		int weapon = GetPlayerWeaponSlot(owner, TFWeaponSlot_Secondary);
		if (
			weapon > 0 &&
			HasEntProp(weapon, Prop_Send, "m_flChargeLevel")
		) {
			entities[weapon].prev_charge = GetEntPropFloat(weapon, Prop_Send, "m_flChargeLevel");
		}
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFProjectile_HealingBolt_ImpactTeamPlayer_Post(int entity, DHookParam parameters) {
	int owner, weapon, patient;
	float added, time_since_damage, charge;

	owner = GetEntityOwner(entity);
	if (owner >= 1 && owner <= MaxClients) {
		weapon = GetPlayerWeaponSlot(owner, TFWeaponSlot_Secondary);
		if (
			weapon > 0 &&
			HasEntProp(weapon, Prop_Send, "m_flChargeLevel")
		) {
			if (ItemIsEnabled(Wep_Crossbow)) {
				patient = parameters.Get(1);
				added = GetEntPropFloat(weapon, Prop_Send, "m_flChargeLevel") - entities[weapon].prev_charge;
				if (
					patient >= 1 && patient <= MaxClients &&
					added > 0.0
				) {
					// flScale = RemapValClamped( curtime - lastDamageReceivedTime, 10.f, 15.f, 3.f, 1.f )
					// The game added (iActualHealed / (24 * flScale)) * frametime.
					// Scale it back up to the pre-JI (iActualHealed / 24) * frametime.

					time_since_damage = GetGameTime() - TF2Util_GetPlayerLastDamageReceivedTime(patient);
					charge = entities[weapon].prev_charge + added * ValveRemapVal(time_since_damage, 10.0, 15.0, 3.0, 1.0);
					SetEntPropFloat(weapon, Prop_Send, "m_flChargeLevel", floatMin(charge, 1.0));
				}
			}
			if (
				GetItemVariant(Wep_Amputator) == 1 &&
				players[owner].medic_amputator_current_uber >= 0.0
			) {
				players[owner].medic_amputator_current_uber = GetEntPropFloat(weapon, Prop_Send, "m_flChargeLevel");
			}
		}
	}
	return MRES_Ignored;
}

#if defined MEMORY_PATCHES
MRESReturn DHookCallback_CTFDroppedWeapon_Create(DHookReturn hReturn, DHookParam hParams) {
	if (cvar_dropped_weapon_enable.BoolValue) {
		hReturn.Value = INVALID_ENT_REFERENCE;
		return MRES_Supercede;
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFAmmoPack_MakeHolidayPack(int pThis) {
	if (cvar_dropped_weapon_enable.BoolValue) {
		return MRES_Supercede;
	}
	return MRES_Ignored;
}
#endif

MRESReturn DHookCallback_CTFPlayer_AddToSpyKnife_Pre(int client, DHookReturn returnValue, DHookParam parameters) {
	if (ItemIsEnabled(Wep_Spycicle)) {
		returnValue.Value = false;
		return MRES_Supercede;
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFPlayer_RegenThink_Pre(int client) {
	if (
		!playing_mvm && // Don't proceed if in MvM
		IsClientInGame(client) && IsPlayerAlive(client)
	) {
		if (
			(
				ItemIsEnabled(Wep_Concheror) &&
				player_weapons[client][Wep_Concheror] ||
				ItemIsEnabled(Wep_Amputator) &&
				player_weapons[client][Wep_Amputator] ||
				ItemIsEnabled(Set_Medieval) &&
				player_weapons[client][Set_Medieval]
			) && TF2Attrib_HookValueFloat(0.0, "add_health_regen", client) > 0.0
		) {
			// Fake MvM gamerule for full regen
			GameRules_SetProp("m_bPlayingMannVsMachine", true, 1);
		}
	}

	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFPlayer_RegenThink_Post(int client) {
	if (!playing_mvm) {
		GameRules_SetProp("m_bPlayingMannVsMachine", false, 1);
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CObjectSentrygun_OnWrenchHit_Pre(int entity, DHookReturn returnValue, DHookParam parameters) {
	// Fake unshielded state to allow full repair
	if (
		ItemIsEnabled(Wep_Wrangler) &&
		IsValidEntity(entity) &&
		HasEntProp(entity, Prop_Send, "m_nShieldLevel")
	) {
		entities[entity].old_shield = GetEntProp(entity, Prop_Send, "m_nShieldLevel");
		SetEntProp(entity, Prop_Send, "m_nShieldLevel", SHIELD_NONE);
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CObjectSentrygun_OnWrenchHit_Post(int entity, DHookReturn returnValue, DHookParam parameters) {
	// Restore the sentry's shield
	if (
		ItemIsEnabled(Wep_Wrangler) &&
		IsValidEntity(entity) &&
		HasEntProp(entity, Prop_Send, "m_nShieldLevel")
	) {
		SetEntProp(entity, Prop_Send, "m_nShieldLevel", entities[entity].old_shield);
	}

	return MRES_Ignored;
}

MRESReturn DHookCallback_CObjectSentrygun_StartBuilding_Post(int entity, DHookReturn returnValue, DHookParam parameters) {
	if (
		ItemIsEnabled(Wep_Gunslinger) &&
		GetEntProp(entity, Prop_Send, "m_bBuilding") &&
		GetEntProp(entity, Prop_Send, "m_bMiniBuilding")
	) {
		// Mini sentries always start at max health
		SetEntDataFloat(entity, CBaseObject_m_flHealth, float(SDKCall(sdkcall_GetMaxHealth, entity)));
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CObjectSentrygun_Construct_Pre(int entity, DHookReturn returnValue, DHookParam parameters) {
	if (
		ItemIsEnabled(Wep_Gunslinger) &&
		GetEntProp(entity, Prop_Send, "m_bBuilding") &&
		GetEntProp(entity, Prop_Send, "m_bMiniBuilding")
	) {
		entities[entity].minisentry_health = GetEntDataFloat(entity, CBaseObject_m_flHealth);
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CObjectSentrygun_Construct_Post(int entity, DHookReturn returnValue, DHookParam parameters) {
	if (
		ItemIsEnabled(Wep_Gunslinger) &&
		GetEntProp(entity, Prop_Send, "m_bBuilding") &&
		GetEntProp(entity, Prop_Send, "m_bMiniBuilding")
	) {
		float m_flHealth;
		if (GetItemVariant(Wep_Gunslinger) == 0) {
			// Pre-GM Gunslinger, prevent mini sentries from self-healing while building
			m_flHealth = entities[entity].minisentry_health;
		} else {
			// Release Gunslinger double heal rate on construction
			m_flHealth = GetEntDataFloat(entity, CBaseObject_m_flHealth);
			float delta = m_flHealth - entities[entity].minisentry_health;
			if (delta != 0.0) {
				float health_max = float(SDKCall(sdkcall_GetMaxHealth, entity));
				m_flHealth = floatMin(entities[entity].minisentry_health + 2 * delta, health_max);
			}
		}
		SetEntDataFloat(entity, CBaseObject_m_flHealth, m_flHealth);
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CBaseObject_OnConstructionHit_Pre(int entity, DHookParam parameters) {
	if (
		ItemIsEnabled(Wep_Gunslinger) &&
		GetEntProp(entity, Prop_Send, "m_bMiniBuilding") &&
		HasEntProp(entity, Prop_Send, "m_nShieldLevel")
	) {
		// Mini sentries cannot be construction boosted
		int client = parameters.Get(1);
		if (client >= 1 && client <= MaxClients) {
			players[client].minisentry_hit_frame = GetGameTickCount();
		}
		return MRES_Supercede;
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CBaseObject_CreateAmmoPack_Pre(int entity, DHookReturn returnValue, DHookParam parameters) {
	// Allow metal to be picked up from mini sentry gibs
	if (
		ItemIsEnabled(Wep_Gunslinger) &&
		!parameters.Get(2) &&
		GetEntProp(entity, Prop_Send, "m_bMiniBuilding") &&
		GetEntProp(entity, Prop_Send, "m_iObjectType") == view_as<int>(TFObject_Sentry)
	) {
		parameters.Set(2, 7);
		return MRES_ChangedHandled;
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFPlayer_GiveAmmo_Pre(int client, DHookReturn returnValue, DHookParam parameters) {
	if (IsClientInGame(client)) {
		int amount = parameters.Get(1);
		int ammo_idx = parameters.Get(2);
		bool suppress_sound = parameters.Get(3);
		int ammo_source = parameters.Get(4);

		if (
			GetItemVariant(Wep_Beggars) == 0 &&
			player_weapons[client][Wep_Beggars] &&
			ammo_idx == TF_AMMO_PRIMARY &&
			ammo_source == kAmmoSource_DispenserOrCart
		) {
			// Prevent primary ammo gain from dispensers for release Beggar's Bazooka
			returnValue.Value = 0;
			return MRES_Supercede;
		}

		if (
			ItemIsEnabled(Wep_Persian) &&
			TF2Attrib_HookValueInt(0, "ammo_becomes_health", client) == 1
		) {
			if (ammo_idx == TF_AMMO_METAL) {
				if (
					GetItemVariant(Wep_Persian) == 0 ||
					players[client].deny_metal_collection
				) {
					players[client].deny_metal_collection = false;
					return MRES_Ignored;
				}
			}

			// Ammo from ground pickups is converted to health.
			if (ammo_source == kAmmoSource_Pickup) {
				int iTakenHealth = TF2Util_TakeHealth(client, float(amount));
				if (iTakenHealth > 0)
				{
					if (!suppress_sound)
					{
						EmitGameSoundToAll("BaseCombatCharacter.AmmoPickup", client);
					}

					// Fire heal event
					Event event = CreateEvent("player_healonhit", true);
					event.SetInt("amount", iTakenHealth);
					event.SetInt("entindex", client);
					event.Fire();

					// remove afterburn and bleed debuffs on heal
					TF2_RemoveCondition(client, TFCond_OnFire);
					TF2_RemoveCondition(client, TFCond_Bleeding);
					TF2_RemoveCondition(client, TFCond_Plague);
				}
				returnValue.Value = iTakenHealth;
				return MRES_Supercede;
			}

			// Ammo from the cart or engineer dispensers is flatly ignored.
			if (
				GetItemVariant(Wep_Persian) == 0 &&
				ammo_source == kAmmoSource_DispenserOrCart
			) {
				returnValue.Value = 0;
				return MRES_Supercede;
			}
		}
	}

	return MRES_Ignored;
}

MRESReturn DHookCallback_CHealthKit_MyTouch_Pre(int entity, DHookReturn returnValue, DHookParam parameters) {
	int client = parameters.Get(1);
	if (
		client >= 1 && client <= MaxClients &&
		TF2_GetPlayerClass(client) == TFClass_Heavy
	) {
		if (GetClientHealth(client) >= SDKCall(sdkcall_GetMaxHealth, client)) {
			// If currenthealth above or at max health, do not allow the sandvich to recharge by denying pickup.
			// Heavy can stand over his sandvich all day long and nothing will happen. Blyat.
			returnValue.Value = false;
			return MRES_Supercede;
		} else if (client == GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity")) {
			// Change the owner of the healthkit sandvich to be 0 aka the world in Prehook.
			// This prevents the Sandvich from recharging the heavy's meter but still makes him get health from it.
			// Sometimes the simplest of solutions are not so obvious when tunnel vision is involved. :)
			SetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity", 0);
		}
	}

	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFRevolver_CanFireCriticalShot_Pre(int entity, DHookReturn returnValue, DHookParam parameters) {
	if (ItemIsEnabled(Wep_Ambassador)) {
		// Set pTarget to NULL such that the distance check for crit fails and allows the Ambassador to headshot from any range.
		parameters.Set(2, Address_Null);
		return MRES_ChangedHandled;
	}

	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFSniperRifle_CanFireCriticalShot_Pre(int entity, DHookReturn returnValue, DHookParam parameters) {
	int owner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
	if (
		GetItemVariant(Feat_SniperRifle) > 0 &&
		parameters.Get(1) &&
		owner > 0 &&
		owner <= MaxClients &&
		IsClientInGame(owner) &&
		!players[owner].sniper_quickscope_modified
	) {
		players[owner].sniper_quickscope_fov_time = GetEntPropFloat(owner, Prop_Send, "m_flFOVTime");
		players[owner].sniper_quickscope_modified = true;

		SetEntPropFloat(owner, Prop_Send, "m_flFOVTime", GetGameTime() - 0.21);
	}

	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFSniperRifle_CanFireCriticalShot_Post(int entity, DHookReturn returnValue, DHookParam parameters) {
	int owner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
	if (
		owner > 0 && 
		owner <= MaxClients && 
		players[owner].sniper_quickscope_modified
	) {
		SetEntPropFloat(owner, Prop_Send, "m_flFOVTime", players[owner].sniper_quickscope_fov_time);
		players[owner].sniper_quickscope_modified = false;
	}

	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFSniperRifleDecap_SniperRifleChargeRateMod_Pre(int entity, DHookReturn returnValue) {
	if (ItemIsEnabled(Wep_BazaarBargain)) {
		int owner = GetEntityOwner(entity);
		int heads = (owner >= 1 && owner <= MaxClients) ? GetEntProp(owner, Prop_Send, "m_iDecapitations") : 0;

		float multiplier = 0.2 * float(intMin(heads, 6) - 1);
		if (GetItemVariant(Wep_BazaarBargain) == 1) {
			multiplier = 0.4 * float(intMin(heads, 7) - 1);
		}

		// Change the charge rate for the Bazaar Bargain.
		returnValue.Value = multiplier * TF_WEAPON_SNIPERRIFLE_CHARGE_PER_SEC;
		return MRES_Supercede;
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_AI_CriteriaSet_AppendCriteria_Pre(Address pThis, DHookParam parameters) {
	if (GetItemVariant(Wep_Spycicle) == 1) {
		char criteria[32];
		parameters.GetString(1, criteria, sizeof(criteria));

		// Fast reject
		if (!StrEqual(criteria, "item_name", false))
		{
			return MRES_Ignored;
		}

		char value[64];
		parameters.GetString(2, value, sizeof(value));

		if (!StrEqual(value, "The Spy-cicle", false))
		{
			return MRES_Ignored;
		}

		// Rewrite value
		parameters.SetString(2, "__DISABLED__The Spy-cicle");

		// Tell DHooks to apply modified params and continue
		return MRES_ChangedHandled;
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFMinigun_GetProjectileDamage_Pre(int entity, DHookReturn returnValue) {
	if (ItemIsEnabled(Feat_Minigun)) {
		returnValue.Value = SDKCall(sdkcall_CTFWeaponBaseGun_GetProjectileDamage, entity);
		return MRES_Supercede;
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFMinigun_GetWeaponSpread_Pre(int entity, DHookReturn returnValue) {
	if (ItemIsEnabled(Feat_Minigun)) {
		returnValue.Value = SDKCall(sdkcall_CTFWeaponBaseGun_GetWeaponSpread, entity);
		return MRES_Supercede;
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFPlayerShared_AddToSpyCloakMeter_Pre(Address pThis, DHookReturn returnValue, DHookParam parameters) {
	int client = TF2Util_GetPlayerFromSharedAddress(pThis);
	if (
		client >= 1 &&
		client <= MaxClients
	) {
		if (
			!parameters.Get(2) &&
			player_weapons[client][Wep_DeadRinger] &&
			(
				GetItemVariant(Wep_DeadRinger) == 0 ||
				GetItemVariant(Wep_DeadRinger) == 2
			)
		) {
			// cap dead ringer cloak gain to 35%
			float val = parameters.Get(1);
			parameters.Set(1, floatMin(val, 35.0));
			return MRES_ChangedHandled;
		}
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CBaseCombatWeapon_ItemPostFrame_Post(int entity) {
	// Scope jump revert: remove "no_jump" attribute after firing
	// For the moment, this is only hooked for sniper rifles, so no extra checking is necessary
	if (
		ItemIsEnabled(Feat_SniperRifle) &&
		TF2Attrib_HookValueFloat(0.0, "no_jump", entity) > 0.0
	) {
		TF2Attrib_SetByDefIndex(entity, 819, 0.0);
	}

	// Uncapped charge rate for Pre-2013 Bazaar Bargain
	int owner = GetEntityOwner(entity);
	if (
		GetItemVariant(Wep_BazaarBargain) == 1 &&
		owner >= 1 && owner <= MaxClients &&
		TF2_IsPlayerInCondition(owner, TFCond_Slowed)
	) {
		float charge = GetEntPropFloat(entity, Prop_Send, "m_flChargedDamage");
		float prev_charge = entities[entity].prev_charge;
		entities[entity].prev_charge = charge;

		if (
			charge > prev_charge &&
			charge < TF_WEAPON_SNIPERRIFLE_DAMAGE_MAX
		) {
			float rate = TF2Attrib_HookValueFloat(TF_WEAPON_SNIPERRIFLE_CHARGE_PER_SEC, "mult_sniper_charge_per_sec", entity);

			if (
				TF2_IsPlayerInCondition(owner, TFCond_RuneHaste) ||
				TF2_IsPlayerInCondition(owner, TFCond_RunePrecision)
			) {
				rate *= TF2_IsPlayerInCondition(owner, TFCond_PowerupModeDominant) ? 2.0 : 3.0;
			}
			else if (
				TF2_IsPlayerInCondition(owner, TFCond_KingRune) ||
				TF2_IsPlayerInCondition(owner, TFCond_KingAura)
			) {
				rate *= 1.5;
			}

			rate += view_as<float>(SDKCall(sdkcall_CTFSniperRifle_SniperRifleChargeRateMod, entity));

			// the game clamps the charge rate to 200%, so top up whatever the clamp ate.
			if (rate > 2.0 * TF_WEAPON_SNIPERRIFLE_CHARGE_PER_SEC) {
				charge = floatMin(charge + (rate - 2.0 * TF_WEAPON_SNIPERRIFLE_CHARGE_PER_SEC) * GetGameFrameTime(), TF_WEAPON_SNIPERRIFLE_DAMAGE_MAX);
				SetEntPropFloat(entity, Prop_Send, "m_flChargedDamage", charge);
			}
		}
	}

	return MRES_Ignored;
}

MRESReturn DHookCallback_CWeaponMedigun_FindAndHealTargets_Pre(int entity) {
	float divisor;
	float flMod;
	int patient;
	int healers;
	int health_cur;
	int health_max;
	int health_max_boost;
	int weapon;
	bool overheal_blocked;

	cvar_ref_weapon_medigun_charge_rate.RestoreDefault();

	// No Uber rate penalties from overheal/other healers. Sourced from SDK code
	if (
		GetItemVariant(Wep_Vaccinator) == 1 &&
		TF2Attrib_HookValueInt(MEDIGUN_STANDARD, "set_weapon_mode", entity) == MEDIGUN_RESIST
	) {
		if (team_round_timer_entity == -1) {
			team_round_timer_entity = FindEntityByClassname(-1, "team_round_timer");
		}

		divisor = 1.0;

		patient = GetEntPropEnt(entity, Prop_Send, "m_hHealingTarget");
		if (patient >= 1 && patient <= MaxClients)
		{
			health_cur = GetClientHealth(patient);
			health_max = SDKCall(sdkcall_GetMaxHealth, patient);
			health_max_boost = RoundToFloor(float(TF2Util_GetPlayerMaxHealthBoost(patient)) * 0.95);
			overheal_blocked = false;

			flMod = 1.0;
			flMod = TF2Attrib_HookValueFloat(flMod, "mult_patient_overheal_penalty", patient);
			weapon = GetEntPropEnt(patient, Prop_Send, "m_hActiveWeapon");
			if (weapon > 0) {
				flMod = TF2Attrib_HookValueFloat(flMod, "mult_patient_overheal_penalty_active", weapon);
			}
			if (
				flMod <= 0.0 &&
				health_cur >= health_max
			) {
				// if overheal negated (vanilla Razorback)
				overheal_blocked = true;
			}

			// bypass overheal uber penalty
			if (
				(overheal_blocked || health_cur >= health_max_boost) &&
				!(
					GameRules_GetProp("m_bInSetup") == 1 &&
					team_round_timer_entity != -1
				)
			) {
				divisor *= 2.0;
			}

			// bypass multiple healers penalty
			healers = GetEntProp(patient, Prop_Send, "m_nNumHealers");
			if (healers > 1) {
				divisor *= healers;
			}
		}

		if (divisor != 0.0 && divisor != 1.0) {
			cvar_ref_weapon_medigun_charge_rate.FloatValue /= divisor;
		}
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFLunchBox_ApplyBiteEffects_Pre(int entity, DHookParam parameters) {
	int client = parameters.Get(1);
	int lunchbox_type = TF2Attrib_HookValueInt(0, "set_weapon_mode", entity);
	if (
		ItemIsEnabled(Wep_Dalokohs) &&
		client >= 1 && client <= MaxClients &&
		(lunchbox_type == LUNCHBOX_CHOCOLATE_BAR || lunchbox_type == LUNCHBOX_FISHCAKE)
	) {
		players[client].dalokohs_frame = GetGameTickCount();
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFPlayer_PickupWeaponFromOther_Post(int client, DHookReturn returnValue, DHookParam parameters) {
	if (IsClientInGame(client)) {
		CacheWeapons(client, false);
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFDroppedWeapon_ChargeLevelDegradeThink_Pre(int entity) {
	if (ItemIsEnabled(Feat_Medigun)) {
		// Supercede, prevents any think code from running, which drains charge and sets the next think to drain again
		return MRES_Supercede;
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFStunBall_ApplyBallImpactEffectOnVictim_Pre(int entity, DHookParam parameters) {
	int attacker = GetEntityOwner(entity);
	int victim = parameters.Get(1);
	float m_flCreationTime;
	if (
		ItemIsEnabled(Wep_Sandman) &&
		!GetEntProp(entity, Prop_Send, "m_bTouched") &&
		attacker >= 1 && attacker <= MaxClients &&
		victim >= 1 && victim <= MaxClients
	) {
		// Move m_flCreationTime forward such that the new calculation produces the old lifetime ratio.
		// This fixes vanilla "moonshots" giving 2 bonus points
		m_flCreationTime = GetEntDataFloat(entity, CTFStunBall_m_flCreationTime);
		m_flCreationTime += (GetGameTime() - m_flCreationTime) * (1.0 - FLIGHT_TIME_TO_MAX_STUN_NEW / FLIGHT_TIME_TO_MAX_STUN_OLD);
		SetEntDataFloat(entity, CTFStunBall_m_flCreationTime, m_flCreationTime);

		if (GetEntProp(victim, Prop_Data, "m_nWaterLevel") != 3) {
			if (
				!PlayerIsUbered(victim) &&
				!TF2_IsPlayerInCondition(victim, TFCond_UberchargeFading)
			) {
				players[victim].stun_frame = GetGameTickCount();
				players[victim].stun_inflictor = entity;
			}
			else if (GetItemVariant(Wep_Sandman) >= 3) {
				// stun ubers, manually apply a stun which the hook will override
				players[victim].stun_frame = GetGameTickCount();
				players[victim].stun_inflictor = entity;
				TF2_StunPlayer(victim, 1.0, 1.0, TF_STUNFLAGS_NORMALBONK, attacker);
				SetEntProp(entity, Prop_Send, "m_bTouched", 1);
			}
		}
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFPlayerShared_StunPlayer_Pre(Address pThis, DHookParam parameters) {
	int victim = TF2Util_GetPlayerFromSharedAddress(pThis);
	float stun_dur = parameters.Get(1);
	float stun_amt = parameters.Get(2);
	int stun_fls = parameters.Get(3);
	int attacker = GetEntityFromAddress(parameters.Get(4));
	int inflictor = -1;
	char class[64];
	bool override = false;
	float pos1[3], pos2[3];
	float lifetime_ratio;

	if (
		victim >= 1 && victim <= MaxClients &&
		attacker >= 1 && attacker <= MaxClients
	) {
		if (
			stun_fls & TF_STUNFLAG_NOSOUNDOREFFECT &&
			ItemIsEnabled(Wep_Huntsman)
		) {
			players[victim].no_effect_stun_frame = GetGameTickCount();
			players[attacker].no_effect_stun_frame = GetGameTickCount();
		}

		if (players[victim].stun_frame == GetGameTickCount()) {
			players[victim].stun_frame = 0;

			inflictor = players[victim].stun_inflictor;
			if (IsValidEntity(inflictor)) {
				GetEntityClassname(inflictor, class, sizeof(class));
			}
			players[victim].stun_inflictor = -1;
		}

		if (
			GetItemVariant(Wep_Natascha) >= 1 &&
			StrEqual(class, "tf_weapon_minigun")
		) {
			override = true;
			switch (GetItemVariant(Wep_Natascha)) {
				case 1: {
					// old slow falloff
					GetEntPropVector(attacker, Prop_Send, "m_vecOrigin", pos1);
					GetEntPropVector(victim, Prop_Send, "m_vecOrigin", pos2);
					stun_amt = ValveRemapVal(GetVectorDistance(pos1, pos2, true), 0.0, SQUARED(1500.0), 0.60, 0.40);
				}
				case 2: {
					// full slow amount regardless of range
					stun_amt = 0.75;
				}
			}
		}
		else if (
			ItemIsEnabled(Wep_LooseCannon) &&
			StrEqual(class, "tf_weapon_cannon")
		) {
			// cancel cannon stun
			return MRES_Supercede;
		}
		else if (
			ItemIsEnabled(Wep_Sandman) &&
			StrEqual(class, "tf_projectile_stun_ball")
		) {
			lifetime_ratio = floatMin(GetGameTime() - entities[inflictor].spawn_time, FLIGHT_TIME_TO_MAX_STUN_OLD) / FLIGHT_TIME_TO_MAX_STUN_OLD;
			if (lifetime_ratio > 0.1) {
				// sandman stun override
				override = true;

				stun_dur = lifetime_ratio * cvar_ref_tf_scout_stunball_base_duration.FloatValue;

				if (GetEntProp(inflictor, Prop_Send, "m_bCritical") != 0) {
					stun_dur += 2.0;
				}

				// StunPlayer cares about the stun amount whether it should "stomp" the current stun or not
				// e.g. if a player is sandman (pre-JI) stunned and they get hit by e.g. FaN, vanilla loose cannon,
				// anything that has the stun amount greater than 0.5, they will momentarily gain control
				// and then immediately go back to the bonked state
				switch (GetItemVariant(Wep_Sandman)) {
					case 0, 1: {
						stun_fls = TF_STUNFLAGS_SMALLBONK;
						stun_amt = 0.5;
					}
					case 2, 3: {
						stun_fls = TF_STUNFLAGS_NORMALBONK;
						stun_amt = 1.0;
					}
				}

				bool moonshot = lifetime_ratio >= 1.0;
				if (moonshot) {
					// moonshot!
					stun_dur += 1.0;
					stun_fls = TF_STUNFLAGS_BIGBONK;

					if (cvar_show_moonshot.BoolValue) {
						SetHudTextParams(-1.0, 0.09, 4.0, 255, 255, 255, 255, 2, 0.5, 0.01, 1.0);

						char attackerName[MAX_NAME_LENGTH], victimName[MAX_NAME_LENGTH];
						GetClientName(attacker, attackerName, sizeof(attackerName));
						GetClientName(victim, victimName, sizeof(victimName));

						for (int idx = 1; idx <= MaxClients; idx++) {
							if (
								IsClientInGame(idx) &&
								!IsFakeClient(idx) &&
								!IsClientSourceTV(idx) &&
								!IsClientReplay(idx) &&
								g_hClientShowMoonshot.GetInt(idx, 1)
							) {
								ShowSyncHudText(idx, hudsync, "%t", "REVERT_MOONSHOT_MESSAGE", attackerName, victimName);
							}
						}
					}
				}

				if (GetItemVariant(Wep_Sandman) >= 2) {
					stun_fls |= STUNFLAG_RESIST_DAMAGE;
				}

				// MvM bosses
				if (
					GameRules_GetProp("m_bPlayingMannVsMachine", 1) &&
					(
						GetEntProp(victim, Prop_Send, "m_bIsMiniBoss") ||
						GetEntPropFloat(victim, Prop_Send, "m_flModelScale") > 1.0
					)
				) {
					// If max range, freeze them in place -- otherwise adjust it based on distance
					stun_amt = moonshot ? 1.0 : ValveRemapVal(lifetime_ratio, 0.1, 0.99, 0.5, 0.75);
					stun_fls = TF_STUNFLAG_SLOWDOWN | TF_STUNFLAG_SOUND;
					if (moonshot) {
						stun_fls |= TF_STUNFLAG_CHEERSOUND;
					}
				}
			}
			else {
				// cancel close-range stun
				return MRES_Supercede;
			}
		}
		else if (
			ItemIsEnabled(Wep_Bonk) &&
			inflictor >= 1 && inflictor <= MaxClients &&
			victim == attacker
		) {
			// cancel bonk stun
			return MRES_Supercede;
		}

		if (override) {
			parameters.Set(1, stun_dur);
			parameters.Set(2, stun_amt);
			parameters.Set(3, stun_fls);
			return MRES_ChangedHandled;
		}
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFPlayerShared_AddCond_Pre(Address pThis, DHookParam parameters) {
	int client = TF2Util_GetPlayerFromSharedAddress(pThis);
	if (
		client >= 1 && client <= MaxClients &&
		IsClientInGame(client) && IsPlayerAlive(client)
	) {
		TFCond cond = parameters.Get(1);
		float duration = parameters.Get(2);
		int provider = GetEntityFromAddress(parameters.Get(3));

		Action action = OnAddCondition(client, cond, duration, provider);
		if (action == Plugin_Changed) {
			parameters.Set(1, cond);
			parameters.Set(2, duration);
			if (provider == -1 || provider == 0xFFF)
				provider = 0;
			parameters.Set(3, provider == 0 ? provider : GetEntityAddress(provider));
			return MRES_ChangedHandled;
		}
		else if (action >= Plugin_Handled)
			return MRES_Supercede;
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFPlayerShared_RemoveCond_Pre(Address pThis, DHookParam parameters) {
	int client = TF2Util_GetPlayerFromSharedAddress(pThis);
	if (
		client >= 1 && client <= MaxClients &&
		IsClientInGame(client) && IsPlayerAlive(client)
	) {
		TFCond cond = parameters.Get(1);
		float timeleft = TF2Util_GetPlayerConditionDuration(client, cond);
		int provider = TF2Util_GetPlayerConditionProvider(client, cond);

		TFCond oldcond = cond;
		float oldtime = timeleft;

		Action action = OnRemoveCondition(client, cond, timeleft, provider);
		if (action == Plugin_Changed) {
			parameters.Set(1, cond);

			if (TF2_IsPlayerInCondition(client, cond)) {
				TF2Util_SetPlayerConditionDuration(client, cond, timeleft);
				if (provider == -1 || provider == 0xFFF)
					provider = 0;
				TF2Util_SetPlayerConditionProvider(client, cond, provider);
			}

			if (timeleft != oldtime && cond == oldcond)
				return MRES_Supercede;
			return MRES_ChangedHandled;
		}
		else if (action >= Plugin_Handled)
			return MRES_Supercede;
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFPlayer_ApplyPunchImpulseX_Pre(int client, DHookReturn returnValue, DHookParam parameters) {
	if (
		ItemIsEnabled(Wep_CozyCamper) &&
		IsClientInGame(client)
	) {
		if (
			TF2_GetPlayerClass(client) == TFClass_Sniper &&
			TF2_IsPlayerInCondition(client, TFCond_Slowed) &&
			TF2Attrib_HookValueInt(0, "aiming_no_flinch", client) > 0
		) {
			returnValue.Value = false;
			return MRES_Supercede;
		}
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFPlayer_ApplyPushFromDamage_Pre(int client, DHookParam parameters) {
	cvar_ref_tf_damageforcescale_other.RestoreDefault();

	Address info = parameters.Get(1);
	int damage_custom = LoadFromAddress(info + CTakeDamageInfo_m_iDamageCustom, NumberType_Int32);
	if (
		ItemIsEnabled(Wep_LooseCannon) &&
		IsClientInGame(client) &&
		damage_custom == TF_CUSTOM_CANNONBALL_PUSH
	) {
		players[client].cannonball_frame = GetGameTickCount();

		// Old reconstructed knockback code for reference
		// vecForce = vecDir * -DamageForce( WorldAlignSize(), info.GetDamage(), TF_CANNONBALL_FORCE_SCALE );
		// vecForce.z = ( ( GetPlayerClass()->GetClassIndex() == TF_CLASS_HEAVYWEAPONS ) ? ( TF_CANNONBALL_FORCE_UPWARD * 2 ) : TF_CANNONBALL_FORCE_UPWARD );

		// Hijack tf_damageforcescale_other for the old cannon knockback
		cvar_ref_tf_damageforcescale_other.FloatValue = TF_CANNONBALL_FORCE_SCALE;

		// Adjust vertical axis for correct upward force
		float size[3];
		WorldAlignSize(client, size);
		float damage = LoadFromAddress(info + CTakeDamageInfo_m_flDamage, NumberType_Int32);
		float force = DamageForce(size, damage, cvar_ref_tf_damageforcescale_other.FloatValue);

		float force_z = TF_CANNONBALL_FORCE_UPWARD;
		if (TF2_GetPlayerClass(client) == TFClass_Heavy) {
			// Double knockback to compensate for it being halved
			force_z *= 2.0;
		}

		parameters.Set(4, -(force_z / force));
		return MRES_ChangedHandled;
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFPlayer_ApplyAbsVelocityImpulse_Pre(int client, DHookParam parameters) {
	if (
		ItemIsEnabled(Wep_LooseCannon) &&
		IsClientInGame(client)
	) {
		//LogMessage("CTFPlayer::ApplyAbsVelocityImpulse(%L)", client);

		if (players[client].cannonball_frame == GetGameTickCount()) {
			players[client].cannonball_frame++;
		}
		else if (players[client].cannonball_frame == GetGameTickCount() + 1) {
			players[client].cannonball_frame = 0;
			// Likely new knockback, cancel it. The modern code "manually" applies knockback after dealing damage.
			return MRES_Supercede;
		}
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFWeaponBaseGrenadeProj_InitGrenade_Post(int entity, DHookParam parameters) {
	int type = GetEntProp(entity, Prop_Send, "m_iType");
	bool is_sticky = (type == TF_GL_MODE_REMOTE_DETONATE || type == TF_GL_MODE_REMOTE_DETONATE_PRACTICE);
	float damage, radius;

	if (!is_sticky && ItemIsEnabled(Feat_Grenade)) {
		damage = GetEntPropFloat(entity, Prop_Send, "m_flDamage");
		SetEntPropFloat(entity, Prop_Send, "m_flDamage", damage * 112.0 / 100.0);
		dhook_CTFWeaponBaseGrenadeProj_GetEnemy.HookEntity(Hook_Pre, entity, DHookCallback_CTFWeaponBaseGrenadeProj_GetEnemy_Pre);
	}

	if (
		!is_sticky && ItemIsEnabled(Feat_Grenade) ||
		is_sticky && ItemIsEnabled(Feat_Stickybomb)
	) {
		radius = GetEntPropFloat(entity, Prop_Send, "m_DmgRadius");
		SetEntPropFloat(entity, Prop_Send, "m_DmgRadius", radius * 159.0 / 146.0);
	}

	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFWeaponBaseGrenadeProj_GetEnemy_Pre(int entity, DHookReturn returnValue) {
	// return NULL such that the radius damage function doesn't deal full damage and varies it by hit location
	// no checks here as this is only hooked for each pipe when grenade revert is enabled
	returnValue.Value = Address_Null;
	return MRES_Supercede;
}

MRESReturn DHookCallback_CTFWeaponBaseMelee_GetMeleeDamage_Post(int entity, DHookReturn returnValue, DHookParam parameters) {
	int owner;
	float multiplier = 1.0;
	char class[64];

	owner = GetEntityOwner(entity);
	if (owner > 0) {
		GetEntityClassname(entity, class, sizeof(class));

		if (
			GetItemVariant(Wep_Pickaxe) > 0 &&
			StrEqual(class, "tf_weapon_shovel") &&
			TF2Attrib_HookValueInt(0, "set_weapon_mode", entity) == SHOVEL_DAMAGE_BOOST
		) {
			switch (GetItemVariant(Wep_Pickaxe)) {
				case 1: multiplier = 1.75; // 113 damage at 1 HP
				case 2: multiplier = 2.50; // 162 damage at 1 HP
				default: multiplier = 1.65; // 107 damage at 1 HP; failsafe
			}

			float health_cur = float(GetClientHealth(owner));
			float health_max = float(SDKCall(sdkcall_GetMaxHealth, owner));
			float health_ratio = health_cur / health_max;
			multiplier = ValveRemapVal(health_ratio, 0.0, 1.0, multiplier, 0.5) / ValveRemapVal(health_ratio, 0.0, 1.0, 1.65, 0.5);
		}
		else if (
			ItemIsEnabled(Wep_Caber) &&
			StrEqual(class, "tf_weapon_stickbomb")
		) {
			multiplier = 35.0 / 55.0; // Set 35 melee damage (from 55)

			Address attrib = TF2Attrib_GetByDefIndex(entity, 476);
			if (attrib != Address_Null) {
				multiplier /= TF2Attrib_GetValue(attrib); // Undo the attrib
			}
		}

		if (multiplier != 1.0) {
			returnValue.Value = view_as<float>(returnValue.Value) * multiplier;
			return MRES_Override;
		}
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFProjectile_EnergyRing_ShouldPenetrate_Pre(int entity, DHookReturn returnValue) {
	int weapon;
	char class[64];

	if (GetItemVariant(Wep_Pomson) == 1) {
		weapon = GetEntPropEnt(entity, Prop_Send, "m_hLauncher");
		if (weapon > 0) {
			GetEntityClassname(weapon, class, sizeof(class));
			Address attrib = TF2Attrib_GetByDefIndex(weapon, 283);
			if (
				StrEqual(class, "tf_weapon_drg_pomson") &&
				attrib != Address_Null &&
				TF2Attrib_GetValue(attrib) == 0.0
			) {
				// serverside penetration, client doesn't know so it uses the pomson particle instead of bison
				returnValue.Value = true;
				return MRES_Override;
			}
		}
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CWeaponMedigun_SecondaryAttack_Pre(int entity) {
	cvar_ref_weapon_vaccinator_resist_duration.RestoreDefault();

	// pre-GM: the bubble lasts as long as one chunk takes to drain, not chargerelease_rate.
	// vanilla reads this convar inside SecondaryAttack, so retime it for the deploy about to
	// run (the periodic convar pass restores it).
	// m_bChargeRelease == 0: only retime when a chunk can actually start, so a denied press
	// can't retime the bubble already out.
	if (
		GetItemVariant(Wep_Vaccinator) == 1 &&
		GetEntProp(entity, Prop_Send, "m_bChargeRelease", 1) == 0 &&
		TF2Attrib_HookValueInt(MEDIGUN_STANDARD, "set_weapon_mode", entity) == MEDIGUN_RESIST
	) {
		int num_chunks = cvar_ref_weapon_medigun_resist_num_chunks.IntValue;
		if (num_chunks <= 0)
			num_chunks = 4;

		float duration = cvar_ref_weapon_medigun_chargerelease_rate.FloatValue / float(num_chunks);
		cvar_ref_weapon_vaccinator_resist_duration.FloatValue = duration;
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CWeaponMedigun_SecondaryAttack_Post(int entity) {
	// finish the deploy Pre retimed: vanilla grants the resist, subtracts a whole chunk and
	// leaves m_bChargeRelease false. re-enable the release so the game drains that chunk over
	// its duration.
	if (
		GetItemVariant(Wep_Vaccinator) == 1 &&
		TF2Attrib_HookValueInt(MEDIGUN_STANDARD, "set_weapon_mode", entity) == MEDIGUN_RESIST
	) {
		// vanilla sets this on the press and only clears it when attack2 is released; left set,
		// the drain takes its "burn straight into the next bar" branch and keeps draining without
		// granting a new resist. clear it so the chunk ends at the boundary Post just set.
		SetEntData(entity, CWeaponMedigun_m_bAttack2Down, false, 1);

		// vanilla stamps this on a real deploy only, so equality means this call deployed.
		if (GetEntDataFloat(entity, CWeaponMedigun_m_flReleaseStartedAt) == GetGameTime()) {
			int num_chunks = cvar_ref_weapon_medigun_resist_num_chunks.IntValue;
			if (num_chunks <= 0)
				num_chunks = 4;

			// undo the chunk vanilla subtracted and round to a chunk boundary, so the release
			// spans exactly one whole chunk.
			float chunk = 1.0 / float(num_chunks);
			float charge = GetEntPropFloat(entity, Prop_Send, "m_flChargeLevel") + chunk;
			charge = float(RoundToFloor(charge / chunk)) * chunk;
			SetEntPropFloat(entity, Prop_Send, "m_flChargeLevel", charge);

			// the release ends when the bar reaches this boundary.
			SetEntDataFloat(entity, CWeaponMedigun_m_flEndResistCharge, charge - chunk);
			SetEntProp(entity, Prop_Send, "m_bChargeRelease", true, 1);
		}
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CWeaponMedigun_WeaponReset_Pre(int entity) {
	// WeaponReset runs on spawn/resupply, loadout changes and round restarts, and wipes the
	// charge-release state before clamping the bar to the level the game decided to preserve.
	// end the bubble first: vanilla never removes the resist it granted, so the patient would
	// otherwise keep it while the medic's release state is cleared underneath.
	int owner = GetEntityOwner(entity);
	if (
		GetItemVariant(Wep_Vaccinator) == 1 &&
		entities[entity].patient != -1 &&
		owner >= 1 && owner <= MaxClients
	) {
		EndVaccinatorBubble(entity, owner);
	}
	entities[entity].prev_charge = 0.0;
	// Vita-Saw: cache the pre-clamp charge, Post restores it after vanilla has thrown it away.
	if (
		ItemIsEnabled(Wep_VitaSaw) &&
		GameRules_GetRoundState() == RoundState_RoundRunning
	) {
		entities[entity].prev_charge = GetEntPropFloat(entity, Prop_Send, "m_flChargeLevel");
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CWeaponMedigun_WeaponReset_Post(int entity) {
	int owner = GetEntityOwner(entity);
	if (
		ItemIsEnabled(Wep_VitaSaw) &&
		GameRules_GetRoundState() == RoundState_RoundRunning &&
		owner >= 1 && owner <= MaxClients
	) {
		// Vita-Saw charge preserving, from leaked TF2 code.
		// todo: make this additive with the vanilla attribute
		float charge = GetEntPropFloat(entity, Prop_Send, "m_flChargeLevel");
		float preserved = TF2Attrib_HookValueFloat(0.0, "preserve_ubercharge", owner) * 0.01;
		charge = floatMax(charge, floatMin(entities[entity].prev_charge, preserved));

		if (charge > 0.0) {
			// fix charge showing as 19%
			charge += 0.001;
		}

		SetEntPropFloat(entity, Prop_Send, "m_flChargeLevel", charge);
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFPlayer_Event_KilledOther_Pre(int client, DHookParam parameters) {
	Address info = parameters.Get(2);
	int weapon = LoadEntityFromHandleAddress(info + CTakeDamageInfo_m_hWeapon);
	int damage_type = LoadFromAddress(info + CTakeDamageInfo_m_bitsDamageType, NumberType_Int32);
	int damage_custom = LoadFromAddress(info + CTakeDamageInfo_m_iDamageCustom, NumberType_Int32);
	int wearable = -1;
	float refill = 0.0;
	if (
		IsClientInGame(client) &&
		IsValidEntity(weapon)
	) {
		if (
			GetItemVariant(Wep_TideTurner) == 1 &&
			player_weapons[client][Wep_TideTurner]
		) {
			for (int i = 0; i < TF2Util_GetPlayerWearableCount(client); i++) {
				wearable = TF2Util_GetPlayerWearable(client, i);
				if (
					wearable > 0 &&
					GetEntProp(wearable, Prop_Send, "m_iItemDefinitionIndex") == 1099
				) {
					refill = TF2Attrib_HookValueFloat(refill, "kill_refills_meter", wearable);
					break;
				}
			}
			if (damage_custom == TF_CUSTOM_CHARGE_IMPACT) {
				// only grant the tide turner value
				refill -= TF2Attrib_HookValueFloat(0.0, "kill_refills_meter", client);
				TF2Attrib_AddCustomPlayerAttribute(client, "kill refills meter", refill, 0.001);
			}
			else if (
				damage_type & DMG_MELEE &&
				!GetEntData(weapon, CTFWeaponBase_m_bCurrentAttackIsDuringDemoCharge, 1)
			) {
				// don't grant charge on regular melee kills
				TF2Attrib_AddCustomPlayerAttribute(client, "kill refills meter", -refill, 0.001);
			}
		}
		if (
			ItemIsEnabled(Wep_Zatoichi) &&
			TF2Attrib_HookValueInt(0, "restore_health_on_kill", weapon) > 50
		) {
			players[client].zatoichi_frame = GetGameTickCount();
		}
		if (
			ItemIsEnabled(Wep_Powerjack) &&
			TF2Attrib_HookValueInt(0, "heal_on_kill", weapon) != 0
		) {
			players[client].powerjack_frame = GetGameTickCount();
		}
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFPlayer_Event_KilledOther_Post(int client, DHookParam parameters) {
	Address info = parameters.Get(2);
	int damage_custom = LoadFromAddress(info + CTakeDamageInfo_m_iDamageCustom, NumberType_Int32);
	if (IsClientInGame(client)) {
		if (
			GetItemVariant(Wep_TideTurner) == 1 &&
			player_weapons[client][Wep_TideTurner] &&
			damage_custom == TF_CUSTOM_CHARGE_IMPACT
		) {
			// set charge on next frame
			DataPack pack = new DataPack();
			pack.WriteCell(GetClientUserId(client));
			pack.WriteFloat(GetEntPropFloat(client, Prop_Send, "m_flChargeMeter"));
			RequestFrame(SetDemoChargeMeter, pack);
		}
		else if (
			ItemIsEnabled(Wep_BazaarBargain) &&
			damage_custom == TF_CUSTOM_HEADSHOT &&
			players[client].bazaar_shot == BAZAAR_GAIN
		) {
			// Bazaar Bargain: set idle after a headshot kill
			players[client].bazaar_shot = BAZAAR_IDLE;
		}
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFPlayer_TakeHealth_Pre(int client, DHookReturn returnValue, DHookParam parameters) {
	float heal;
	int flags;
	if (IsClientInGame(client)) {
		if (
			ItemIsEnabled(Wep_Dalokohs) &&
			players[client].dalokohs_frame == GetGameTickCount()
		) {
			players[client].dalokohs_frame = 0;

			heal = floatMin(25.0, 400.0 - float(GetClientHealth(client)));
			heal = floatMax(heal, 0.0);
			parameters.Set(1, heal);
			parameters.Set(2, parameters.Get(2) | TAKEHEALTH_IGNORE_MAXHEALTH);
			return MRES_ChangedHandled;
		}
		if (
			ItemIsEnabled(Wep_Zatoichi) &&
			players[client].zatoichi_frame == GetGameTickCount()
		) {
			players[client].zatoichi_frame = 0;

			flags = parameters.Get(2);
			flags &= ~TAKEHEALTH_IGNORE_MAXHEALTH;
			parameters.Set(2, flags);
			return MRES_ChangedHandled;
		}
		if (
			ItemIsEnabled(Wep_Powerjack) &&
			players[client].powerjack_frame == GetGameTickCount()
		) {
			players[client].powerjack_frame = 0;

			flags = parameters.Get(2);
			flags |= TAKEHEALTH_IGNORE_MAXHEALTH;
			parameters.Set(2, flags);
			return MRES_ChangedHandled;
		}
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFShovel_GetSpeedMod_Pre(int entity, DHookReturn returnValue) {
	if (
		ItemIsEnabled(Wep_Pickaxe) &&
		TF2Attrib_HookValueInt(SHOVEL_STANDARD, "set_weapon_mode", entity) == SHOVEL_DAMAGE_BOOST
	) {
		SetShovelSpeedBoost(entity);
	}
	return MRES_Ignored;
}
MRESReturn DHookCallback_CTFShovel_GetSpeedMod_Post(int entity, DHookReturn returnValue) {
	if (
		ItemIsEnabled(Wep_Pickaxe) &&
		TF2Attrib_HookValueInt(SHOVEL_STANDARD, "set_weapon_mode", entity) == SHOVEL_SPEED_BOOST
	) {
		SetShovelDamageBoost(entity);
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFGameRules_PlayerMayCapturePoint_Pre(Address _this, DHookReturn returnValue, DHookParam parameters) {
	int client = parameters.Get(1);
	if (
		!playing_mvm &&
		GetItemVariant(Wep_QuickFix) == 0 &&
		client >= 1 && client <= MaxClients &&
		!PlayerIsUbered(client) &&
		TF2_IsPlayerInCondition(client, TFCond_MegaHeal)
	) {
		GameRules_SetProp("m_bPlayingMannVsMachine", true, 1);
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFGameRules_PlayerMayCapturePoint_Post(Address _this, DHookReturn returnValue, DHookParam parameters) {
	if (!playing_mvm) {
		GameRules_SetProp("m_bPlayingMannVsMachine", false, 1);
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFPipebombLauncher_CanAttack_Pre(int entity, DHookReturn returnValue) {
	if (forcing_sticky_detonate) {
		returnValue.Value = true;
		return MRES_Supercede;
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFScatterGun_ApplyPostHitEffects_Pre(int entity, DHookParam parameters) {
	if (
		ItemIsEnabled(Wep_FaN) &&
		TF2Attrib_HookValueInt(0, "set_scattergun_has_knockback", entity) == -1
	) {
		int victim = parameters.IsNull(2) ? -1 : parameters.Get(2);
		int attacker = GetEntityOwner(entity);
		if (
			victim >= 1 && victim <= MaxClients &&
			attacker >= 1 && attacker <= MaxClients &&
			!PlayerIsImmuneToPushback(victim)
		) {
			float pos1[3], pos2[3], dir[3];
			WorldSpaceCenter(attacker, pos1);
			WorldSpaceCenter(victim, pos2);
			SubtractVectors(pos2, pos1, dir);
			float distance_sq = GetVectorDistance(pos1, pos2, true);
			NormalizeVector(dir, dir);

			float size[3];
			WorldAlignSize(victim, size);
			float impulse[3], damage, force, stun_dur;

			if (GetItemVariant(Wep_FaN) == 0) {
				// pre-2010
				if (
					GetEntProp(victim, Prop_Send, "m_iWeaponKnockbackID") > -1 ||
					distance_sq > SQUARED(400.0)
				) {
					return MRES_Ignored;
				}

				Address info = parameters.Get(1);
				damage = LoadFromAddress(info + CTakeDamageInfo_m_flDamage, NumberType_Int32);
				force = DamageForce(size, damage, TF2Attrib_HookValueFloat(4.0, "scattergun_knockback_mult", entity));

				impulse[0] = dir[0] * force;
				impulse[1] = dir[1] * force;
				impulse[2] = dir[2] * force + JUMP_SPEED + 20.0;

				stun_dur = 0.3;
			}
			else {
				// pre-classless
				if (distance_sq > SQUARED(500.0)) {
					return MRES_Ignored;
				}

				force = DamageForce(size, 60.0, TF2Attrib_HookValueFloat(6.0, "scattergun_knockback_mult", entity));
				impulse[0] = dir[0] * force;
				impulse[1] = dir[1] * force;
				impulse[2] = dir[2] * force + JUMP_SPEED;

				if (distance_sq > SQUARED(200.0) && distance_sq < SQUARED(500.0)) {
					ScaleVector(impulse, ValveRemapVal(SquareRoot(distance_sq), 200.0, 500.0, 1.0, 0.5));
				}

				stun_dur = 0.4;
				SetEntPropEnt(victim, Prop_Data, "m_hGroundEntity", -1);
			}

			SetEntPropVector(victim, Prop_Data, "m_vecAbsVelocity", NULL_VECTOR);
			ApplyGenericPushbackImpulse(victim, impulse, attacker);
			TF2_StunPlayer(victim, stun_dur, 1.0, TF_STUNFLAG_SLOWDOWN | TF_STUNFLAG_LIMITMOVEMENT, attacker);
			SetEntProp(victim, Prop_Send, "m_iWeaponKnockbackID", GetClientUserId(attacker));
		}
	}
	return MRES_Ignored;
}

MRESReturn DHookCallback_CTFScatterGun_FireBullet_Pre(int entity, DHookParam parameters) {
	if (
		ItemIsEnabled(Wep_FaN) &&
		TF2Attrib_HookValueInt(0, "set_scattergun_has_knockback", entity) == -1
	) {
		int owner = GetEntityOwner(entity);
		if (
			owner >= 1 && owner <= MaxClients &&
			GameRules_GetProp("m_iRoundState") != GR_STATE_PREROUND &&
			!(GetEntityFlags(owner) & FL_ONGROUND) &&
			!players[owner].fan_jump_used
		) {
			players[owner].fan_jump_used = true;

			float angles[3], fwd[3], right[3], up[3];
			GetClientAbsAngles(owner, angles);
			GetAngleVectors(angles, fwd, right, up);

			float velocity[3];
			GetEntPropVector(owner, Prop_Data, "m_vecAbsVelocity", velocity);
			float right_velocity = GetVectorDotProduct(velocity, right);
			float up_velocity = GetVectorDotProduct(velocity, up);

			float new_velocity[3];
			new_velocity[0] = fwd[0] * -300.0 + right[0] * right_velocity + up[0] * up_velocity;
			new_velocity[1] = fwd[1] * -300.0 + right[1] * right_velocity + up[1] * up_velocity;

			float stun_dur;
			if (GetItemVariant(Wep_FaN) == 0) {
				// pre-2010
				new_velocity[2] = fwd[2] * -300.0 + right[2] * right_velocity + up[2] * up_velocity;
				stun_dur = 0.3;
			}
			else {
				// pre-classless
				new_velocity[2] = JUMP_SPEED;
				stun_dur = 0.4;
			}

			SetEntPropVector(owner, Prop_Data, "m_vecAbsVelocity", new_velocity);
			float impulse[3] = {0.0, 0.0, 50.0};
			SDKCall(sdkcall_CTFPlayer_ApplyAbsVelocityImpulse, owner, impulse);
			TF2_StunPlayer(owner, stun_dur, 1.0, TF_STUNFLAG_SLOWDOWN | TF_STUNFLAG_LIMITMOVEMENT, owner);
			SetEntityFlags(owner, GetEntityFlags(owner) & ~FL_ONGROUND);
		}
	}
	return MRES_Ignored;
}

// stocks

stock bool PlayerIsUbered(int client) {
	return (
		TF2_IsPlayerInCondition(client, TFCond_Ubercharged) ||
		TF2_IsPlayerInCondition(client, TFCond_UberchargedCanteen) ||
		TF2_IsPlayerInCondition(client, TFCond_UberchargedHidden) ||
		TF2_IsPlayerInCondition(client, TFCond_UberchargedOnTakeDamage)
	);
}

stock bool PlayerIsInvulnerable(int client) {
	return (
		PlayerIsUbered(client) ||
		TF2_IsPlayerInCondition(client, TFCond_Bonked) ||
		TF2_IsPlayerInCondition(client, TFCond_PasstimeInterception)
	);
}

stock bool PlayerIsImmuneToPushback(int client) {
	if (
		TF2_IsPlayerInCondition(client, TFCond_MegaHeal) ||
		TF2_IsPlayerInCondition(client, TFCond_RuneKnockout) ||
		TF2_IsPlayerInCondition(client, TFCond_ImmuneToPushback)
	) {
		return true;
	}
	if (
		TF2_GetPlayerClass(client) == TFClass_Heavy &&
		TF2_IsPlayerInCondition(client, TFCond_Slowed) &&
		TF2Attrib_HookValueInt(0, "spunup_push_force_immunity", client) > 0
	) {
		return true;
	}
	return false;
}

TFCond critboosts[] =
{
	TFCond_Kritzkrieged,
	TFCond_HalloweenCritCandy,
	TFCond_CritCanteen,
	TFCond_CritOnFirstBlood,
	TFCond_CritOnWin,
	TFCond_CritOnFlagCapture,
	TFCond_CritOnKill,
	TFCond_CritMmmph,
	TFCond_CritOnDamage,
	TFCond_CritRuneTemp
};

stock bool PlayerIsCritboosted(int client) {
	for (int i = 0; i < sizeof(critboosts); ++i)
	{
		if (TF2_IsPlayerInCondition(client, critboosts[i]))
			return true;
	}

	return false;
}

stock void ParticleShowSimple(const char[] name, float origin[3]) {
	ParticleEffectComplex(name, origin);
}

stock void ParticleEffectComplex(
	const char[] name, float origin[3], float angles[3] = NULL_VECTOR, float start[3] = NULL_VECTOR,
	int entity = -1, int attach_type = PATTACH_CUSTOMORIGIN, float delay = 0.0,
	int control_point1_attach_type = -1, float control_point1_offset[3] = NULL_VECTOR
) {
	int particle = GetParticleSystemIndex(name);

	if (particle >= 0) {
		TE_Start("TFParticleEffect");

		TE_WriteFloat("m_vecOrigin[0]", origin[0]);
		TE_WriteFloat("m_vecOrigin[1]", origin[1]);
		TE_WriteFloat("m_vecOrigin[2]", origin[2]);

		if (!IsNullVector(start)) {
			TE_WriteFloat("m_vecStart[0]", start[0]);
			TE_WriteFloat("m_vecStart[1]", start[1]);
			TE_WriteFloat("m_vecStart[2]", start[2]);
		}

		if (!IsNullVector(angles)) {
			TE_WriteAngles("m_vecAngles", angles);
		}

		TE_WriteNum("m_iParticleSystemIndex", particle);

		if (entity > 0) {
			TE_WriteNum("entindex", entity);
			TE_WriteNum("m_iAttachType", attach_type);
		}

		if (control_point1_attach_type >= 0) {
			TE_WriteNum("m_bControlPoint1", 1);
			TE_WriteNum("m_ControlPoint1.m_eParticleAttachment", control_point1_attach_type);
			TE_WriteFloat("m_ControlPoint1.m_vecOffset[0]", control_point1_offset[0]);
			TE_WriteFloat("m_ControlPoint1.m_vecOffset[1]", control_point1_offset[1]);
			TE_WriteFloat("m_ControlPoint1.m_vecOffset[2]", control_point1_offset[2]);
		}

		TE_SendToAllInRange(origin, RangeType_Visibility, delay);
	}
}

stock int GetParticleSystemIndex(const char[] name) {
	static int particleEffectNames = INVALID_STRING_TABLE;

	if (particleEffectNames == INVALID_STRING_TABLE) {
		if ((particleEffectNames = FindStringTable("ParticleEffectNames")) == INVALID_STRING_TABLE) {
			return INVALID_STRING_INDEX;
		}
	}

	return FindStringIndex2(particleEffectNames, name);
}

stock int PrecacheParticleSystem(const char[] particleSystem)
{
	static int particleEffectNames = INVALID_STRING_TABLE;

	if (particleEffectNames == INVALID_STRING_TABLE) {
		if ((particleEffectNames = FindStringTable("ParticleEffectNames")) == INVALID_STRING_TABLE) {
			return INVALID_STRING_INDEX;
		}
	}

	int index = FindStringIndex2(particleEffectNames, particleSystem);
	if (index == INVALID_STRING_INDEX) {
		int numStrings = GetStringTableNumStrings(particleEffectNames);
		if (numStrings >= GetStringTableMaxStrings(particleEffectNames)) {
			return INVALID_STRING_INDEX;
		}

		AddToStringTable(particleEffectNames, particleSystem);
		index = numStrings;
	}

	return index;
}

stock int FindStringIndex2(int tableidx, const char[] str) {
	char buf[1024];

	int numStrings = GetStringTableNumStrings(tableidx);
	for (int i = 0; i < numStrings; i++) {
		ReadStringTable(tableidx, i, buf, sizeof(buf));

		if (StrEqual(buf, str)) {
			return i;
		}
	}

	return INVALID_STRING_INDEX;
}

stock int GetEntityOwner(int entity)
{
	if (!IsValidEntity(entity))
		return -1;

	return GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
}

stock bool AreEntitiesOnSameTeam(int ent1, int ent2) {
	if (!IsValidEntity(ent1) || !IsValidEntity(ent2))
		return false;

	return GetEntProp(ent1, Prop_Send, "m_iTeamNum") == GetEntProp(ent2, Prop_Send, "m_iTeamNum");
}

stock bool IsSpyDisguisedAsFriendly(int client, int spy) {
	if (!IsClientInGame(client) || !IsClientInGame(spy))
		return false;

	return GetClientTeam(client) == GetEntProp(spy, Prop_Send, "m_nDisguiseTeam");
}

// Get the sentry of a specific client
stock int FindSentryGunOwnedByClient(int client) {
	if (IsClientInGame(client)) {
		int count = TF2Util_GetPlayerObjectCount(client);
		for (int i = 0; i < count; i++) {
			int obj = TF2Util_GetPlayerObject(client, i);
			if (
				obj > 0 &&
				GetEntProp(obj, Prop_Send, "m_iObjectType") == view_as<int>(TFObject_Sentry) &&
				GetEntProp(obj, Prop_Send, "m_bDisposableBuilding") == 0
			) {
				return obj;
			}
		}
	}
	return -1;
}

// Get the built (construction finished) teleporter exit of a specific client
stock int FindBuiltTeleporterExitOwnedByClient(int client) {
	if (IsClientInGame(client)) {
		int count = TF2Util_GetPlayerObjectCount(client);
		for (int i = 0; i < count; i++) {
			int obj = TF2Util_GetPlayerObject(client, i);
			if (
				obj > 0 &&
				GetEntProp(obj, Prop_Send, "m_iObjectType") == view_as<int>(TFObject_Teleporter) &&
				GetEntProp(obj, Prop_Send, "m_iObjectMode") == view_as<int>(TFObjectMode_Exit) &&
				GetEntProp(obj, Prop_Send, "m_iState") != 0 // TELEPORTER_STATE_BUILDING
			) {
				return obj;
			}
		}
	}
	return -1;
}

// Props to nosoop
stock int GetEntityFromAddress(Address pEntity)
{
	if (pEntity == Address_Null)
		return -1;

	return LoadFromAddress(pEntity + view_as<Address>(FindDataMapInfo(0, "m_angRotation") + 12), NumberType_Int32) & 0xFFF;
}

stock bool StrStartsWith(const char[] str, const char[] prefix) {
	return strncmp(str, prefix, strlen(prefix)) == 0;
}

stock float ValveRemapVal(float val, float a, float b, float c, float d) {
	// https://github.com/ValveSoftware/source-sdk-2013/blob/master/sp/src/public/mathlib/mathlib.h#L648

	float tmp;

	if (a == b) {
		return (val >= b ? d : c);
	}

	tmp = ((val - a) / (b - a));

	if (tmp < 0.0) tmp = 0.0;
	if (tmp > 1.0) tmp = 1.0;

	return (c + ((d - c) * tmp));
}

stock void WorldSpaceCenter(const int entity, float center[3]) {
	float origin[3], mins[3], maxs[3], center_offset[3];
	GetEntPropVector(entity, Prop_Send, "m_vecOrigin", origin);
	GetEntPropVector(entity, Prop_Send, "m_vecMins", mins);
	GetEntPropVector(entity, Prop_Send, "m_vecMaxs", maxs);
	AddVectors(mins, maxs, center_offset);
	ScaleVector(center_offset, 0.5);
	AddVectors(origin, center_offset, center);
}

stock void WorldAlignSize(const int entity, float size[3]) {
	float mins[3], maxs[3];
	GetEntPropVector(entity, Prop_Send, "m_vecMaxs", maxs);
	GetEntPropVector(entity, Prop_Send, "m_vecMins", mins);
	SubtractVectors(maxs, mins, size);
}

stock float DamageForce(const float size[3], float damage, float scale) { 
	float force = damage * ((48.0 * 48.0 * 82.0) / (size[0] * size[1] * size[2])) * scale;
	if (force > 1000.0) {
		force = 1000.0;
	}
	return force;
}

// This is a mirror of CTFPlayer::ApplyGenericPushbackImpulse
// Applies an airblast-like impulse to the player
stock void ApplyGenericPushbackImpulse(int client, const float impulse[3], int attacker) {
	if (!IsClientInGame(client) || PlayerIsImmuneToPushback(client))
		return;
	
	if (
		attacker >= 1 && attacker <= MaxClients &&
		GameRules_GetProp("m_bTruceActive", 1)
	) {
		float center[3];
		WorldSpaceCenter(attacker, center);
		if (
			!TF2Util_IsPointInRespawnRoom(center, attacker, true) &&
			(
				TF2_GetClientTeam(attacker) == TFTeam_Red ||
				TF2_GetClientTeam(attacker) == TFTeam_Blue
			)
		) {
			return;
		}
	}

	float force[3];
	force[0] = impulse[0];
	force[1] = impulse[1];
	force[2] = impulse[2];

	ScaleVector(force, TF2Attrib_HookValueFloat(1.0, "airblast_vulnerability_multiplier", client));

	if ((GetEntityFlags(client) & FL_ONGROUND) && force[2] < JUMP_SPEED) {
		force[2] = JUMP_SPEED;
	}

	force[2] = TF2Attrib_HookValueFloat(force[2], "airblast_vertical_vulnerability_multiplier", client);

	SetEntityFlags(client, GetEntityFlags(client) & ~FL_ONGROUND);
	TF2_AddCondition(client, TFCond_KnockedIntoAir);

	SDKCall(sdkcall_CTFPlayer_ApplyAbsVelocityImpulse, client, force);
}
