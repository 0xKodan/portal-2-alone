"Resource/UI/CoopMode.res"
{
	"CoopMode"
	{
		"ControlName"			"Frame"
		"fieldName"				"CoopMode"
		"xpos"					"0"
		"ypos"					"0"
		"wide"					"5"
		"tall"					"3"
		"visible"				"1"
		"enabled"				"1"
		"tabPosition"			"0"
		"dialogstyle"			"1"
	}

	"BtnStandardMode"
	{
		"ControlName"			"BaseModHybridButton"
		"fieldName"				"BtnStandardMode"
		"command"				"OpenStandardCoopDialog"
		"xpos"					"0"
		"ypos"					"39"
		"wide"					"0"
		"tall"					"20"
		"visible"				"1"
		"enabled"				"1"
		"tabPosition"			"0"
		"navUp"					"BtnSoloMode"
		"navDown"				"BtnChallengeMode"
		"labelText"				"#PORTAL2_StandardCoopMode"
		"style"					"DefaultButton"
	}
	
	"BtnChallengeMode"
	{
		"ControlName"			"BaseModHybridButton"
		"fieldName"				"BtnChallengeMode"
		"command"				"OpenChallengeModeDialog"
		"xpos"					"0"
		"ypos"					"64"
		"wide"					"0"
		"tall"					"20"
		"visible"				"1"	
		"enabled"				"1"
		"tabPosition"			"0"
		"navUp"					"BtnStandardMode"
		"navDown"				"BtnSoloMode"
		"labelText"				"#PORTAL2_ChallengeCoopMode"
		"style"					"DefaultButton"
	}

	// solo co-op mod: the plugin (addons/solo_radial) catches this command and starts solo co-op
	"BtnSoloMode"
	{
		"ControlName"			"BaseModHybridButton"
		"fieldName"				"BtnSoloMode"
		"command"				"SoloCoopStart"
		"xpos"					"0"
		"ypos"					"89"
		"wide"					"0"
		"tall"					"20"
		"visible"				"1"
		"enabled"				"1"
		"tabPosition"			"0"
		"navUp"					"BtnChallengeMode"
		"navDown"				"BtnStandardMode"
		"labelText"				"#Solo_PlaySolo"
		"style"					"DefaultButton"
	}

	"PCSplitscreen"
	{
		"ControlName"					"Label"
		"fieldName"						"PCSplitscreen"
		"xpos"							"10"
		"ypos"							"112"
		"zpos"							"3"
		"wide"							"240"
		"tall"							"20"
		"visible"						"1"
		"enabled"						"1"
		"tabPosition"					"0"
		"labelText"						"#Portal2UI_pvp_PCSplitscreen"
		"textAlignment"					"west"
		"Font"							"FriendsListStatusLine"
		"fgcolor_override"				"0 0 0 255"
	}
}