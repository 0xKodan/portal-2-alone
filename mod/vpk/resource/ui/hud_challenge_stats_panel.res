"Resource/UI/hud_challenge_stats_panel.res"
{
	// solo co-op: the challenge-mode box shows only the swap count (plugin: solo_hud), one row "스왑 N"; the time
	// row is hidden and the box is one row tall (anchored to the same bottom right corner as HudLayout's r145 / r50).
	"ChallengeStats"
	{
		"fieldName"			"ChallengeStats"
		"xpos"				"r145"
		"ypos"				"r30"
		"wide"				"135"
		"tall"				"25"
		"bgcolor_override"	"0 0 0 180"
		"paintbackground"	"1"
	}

	"PortalsLabel"
	{
		"ControlName"		"Label"
		"fieldName"			"PortalsLabel"
		"xpos"				"5"
		"ypos"				"5"
		"wide"				"98"
		"tall"				"15"
		"visible"			"1"
		"enabled"			"1"
		"labelText"			"스왑:"
		"textAlignment"		"Left"
		"Font"				"GamerTag"
	}

	"PortalCountLabel"
	{
		"ControlName"		"Label"
		"fieldName"			"PortalCountLabel"
		"xpos"				"93"
		"ypos"				"5"
		"wide"				"37"
		"tall"				"15"
		"visible"			"1"
		"enabled"			"1"
		"labelText"			"0"
		"textAlignment"		"East"
		"Font"				"GamerTag"
	}

	"TimeLabel"
	{
		"ControlName"		"Label"
		"fieldName"			"TimeLabel"
		"xpos"				"5"
		"ypos"				"25"
		"wide"				"125"
		"tall"				"15"
		"visible"			"0"
		"enabled"			"1"
		"labelText"			""
		"textAlignment"		"Left"
		"Font"				"GamerTag"
	}

	"TimeCountLabel"
	{
		"ControlName"		"Label"
		"fieldName"			"TimeCountLabel"
		"xpos"				"55"
		"ypos"				"25"
		"wide"				"75"
		"tall"				"15"
		"visible"			"0"
		"enabled"			"1"
		"labelText"			""
		"textAlignment"		"East"
		"Font"				"GamerTag"
	}
}
