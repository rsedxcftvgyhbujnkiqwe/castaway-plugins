#pragma semicolon true
#pragma newdecls required

#include <sourcemod>
#include <sdkhooks>
#include <sdktools>
#include <dhooks>
#include <tf2>
#include <tf2_stocks>

#define PLUGIN_NAME "Old Taunt Mechanics"
#define PLUGIN_FILE_NAME "old-taunt-mechanics"

public Plugin myinfo =
{
	name = PLUGIN_NAME,
	author = "huutti",
	description = "Reverts taunt mechanics (taunt sliding)",
	version = "1.0.0",
	url = ""
};

ConVar cvar_enable;
ConVar cvar_slide_time;
ConVar cvar_slide_special;

DynamicDetour detour_CTFPlayer_CanMoveDuringTaunt;

int offset_CTFPlayer_m_flTauntNextStartTime;
int offset_CTFPlayer_m_bIsTeleportingUsingEurekaEffect;

enum struct Player_t
{
	bool move_override;
	bool special_taunt;
	float taunt_start_time;

	void ResetBools()
	{
		this.move_override = false;
		this.special_taunt = false;
	}
	void Reset()
	{
		this.ResetBools();
		this.taunt_start_time = 0.0;
	}
}
Player_t g_Players[MAXPLAYERS+1];

public void OnPluginStart()
{
	cvar_enable = CreateConVar("sm_oldtaunt_enable", "1", "Enable old taunt mechanics? (master toggle)", _, true, 0.0, true, 1.0);
	cvar_slide_time = CreateConVar("sm_oldtaunt_slide_time", "1.0", "Time window for taunt sliding. Set to 0 to disable sliding, set to -1 for no limit", _, true, -1.0);
	cvar_slide_special = CreateConVar("sm_oldtaunt_slide_special", "1", "Should special taunts (high five, phlog, eureka) be affected by taunt sliding?", _, true, 0.0, true, 1.0);

	GameData conf = LoadGameConfigFile(PLUGIN_FILE_NAME);
	if (conf == null)
	{
		SetFailState("Could not load gamedata file \"%s\".", PLUGIN_FILE_NAME);
	}
	detour_CTFPlayer_CanMoveDuringTaunt = DynamicDetour.FromConf(conf, "CTFPlayer::CanMoveDuringTaunt");
	offset_CTFPlayer_m_flTauntNextStartTime = conf.GetOffset("CTFPlayer.m_flTauntNextStartTime");
	delete conf;

	if (detour_CTFPlayer_CanMoveDuringTaunt == null) SetFailState("Failed to create detour_CTFPlayer_CanMoveDuringTaunt");
	if (offset_CTFPlayer_m_flTauntNextStartTime == -1) SetFailState("Failed to get offset_CTFPlayer_m_flTauntNextStartTime");

	offset_CTFPlayer_m_bIsTeleportingUsingEurekaEffect = FindSendPropInfo("CTFPlayer", "m_flKartNextAvailableBoost") + 8;

	detour_CTFPlayer_CanMoveDuringTaunt.Enable(Hook_Post, DetourCallback_CTFPlayer_CanMoveDuringTaunt_Post);

	LogMessage("\"%s\" has loaded.", PLUGIN_NAME);
}

public void OnGameFrame()
{
	static int frame;
	if (
		cvar_enable.BoolValue &&
		frame % 66 == 0 // every second
	) {
		static ConVar tf_allow_sliding_taunt;
		if (tf_allow_sliding_taunt == null)
		{
			tf_allow_sliding_taunt = FindConVar("tf_allow_sliding_taunt");
		}
		else
		{
			tf_allow_sliding_taunt.BoolValue = false; // force this false as it interferes with our logic
		}
	}
	frame++;
}

public void OnEntityCreated(int entity, const char[] classname)
{
	if (entity <= MaxClients || entity >= 2048)
		return;

	if (StrEqual(classname, "instanced_scripted_scene"))
	{
		SDKHook(entity, SDKHook_SpawnPost, SDKHookCB_OnSceneSpawnPost);
	}
}

void SDKHookCB_OnSceneSpawnPost(int entity)
{
	int owner = GetEntPropEnt(entity, Prop_Data, "m_hOwner");

	if (owner >= 1 && owner <= MaxClients)
	{
		char scene[MAX_NAME_LENGTH];
		GetEntPropString(entity, Prop_Data, "m_iszSceneFile", scene, sizeof(scene));

		// pyro primary weapon taunt
		if (StrStartsWith(scene, "scenes/player/pyro/low/taunt01"))
		{
			// check for phlog

			int weapon = GetPlayerWeaponSlot(owner, TFWeaponSlot_Primary);
			if (weapon > 0 && GetEntProp(weapon, Prop_Send, "m_iItemDefinitionIndex") == 594)
			{
				g_Players[owner].special_taunt |= true;
			}
		}
	}
}

public void TF2_OnConditionAdded(int client, TFCond condition)
{
	if (
		cvar_enable.BoolValue &&
		condition == TFCond_Taunting
	) {
		g_Players[client].taunt_start_time = GetGameTime();

		// Allow taunting immediately if a previous taunt was canceled
		SetEntDataFloat(client, offset_CTFPlayer_m_flTauntNextStartTime, g_Players[client].taunt_start_time);

		g_Players[client].special_taunt = (
			GetEntProp(client, Prop_Send, "m_bIsReadyToHighFive") ||
			GetEntData(client, offset_CTFPlayer_m_bIsTeleportingUsingEurekaEffect, 1)
		);
	}
}

public void TF2_OnConditionRemoved(int client, TFCond condition)
{
	if (condition == TFCond_Taunting)
	{
		g_Players[client].ResetBools();
	}
}

public void OnClientPutInServer(int client)
{
	g_Players[client].Reset();
}

// Taunt sliding historically occurred because of network latency. Upon initiating a taunt,
// the client would cease movement inputs but the server still allowed movement inputs
// to be processed when taunting.
public void OnPlayerRunCmdPre(
	int client, int buttons, int impulse, const float vel[3], const float angles[3],
	int weapon, int subtype, int cmdnum, int tickcount, int seed, const int mouse[2]
) {
	if (
		cvar_enable.BoolValue &&
		IsClientInGame(client) &&
		!IsFakeClient(client)
	) {
		g_Players[client].move_override = false;

		if (
			cvar_slide_special.BoolValue ||
			!g_Players[client].special_taunt
		) {
			g_Players[client].move_override = (
				TF2_IsPlayerInCondition(client, TFCond_Taunting) ||
				TF2_IsPlayerInCondition(client, TFCond_HalloweenThriller)
			);
		}
	}
}

// CTFPlayer::PlayerRunCommand blocks movement inputs if CanMoveDuringTaunt returns false.
// Override the value for only the call in PlayerRunCommand such that taunt sliding happens.
// We cannot have this override everywhere, because CTFGameMovement::TauntMove blocks the slide anyway
// as it relies on taunt-specific movement variables that are zeroed for regular taunts.
MRESReturn DetourCallback_CTFPlayer_CanMoveDuringTaunt_Post(int client, DHookReturn ret)
{
	if (
		cvar_enable.BoolValue &&
		g_Players[client].move_override
	) {
		g_Players[client].move_override = false;

		// Only allow slide for a short time after taunt starts
		float slide_time = cvar_slide_time.FloatValue;
		if (
			slide_time == -1.0 ||
			(GetGameTime() - g_Players[client].taunt_start_time) < slide_time
		) {
			ret.Value = true;
			return MRES_Override;
		}
	}
	return MRES_Ignored;
}

stock bool StrStartsWith(const char[] str, const char[] prefix)
{
	return strncmp(str, prefix, strlen(prefix)) == 0;
}