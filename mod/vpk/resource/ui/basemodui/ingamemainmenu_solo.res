"Resource/UI/InGameMainMenu.res"
{
	"InGameMainMenu"
	{
		"ControlName"			"Frame"
		"fieldName"				"InGameMainMenu"
		"xpos"					"0"
		"ypos"					"0"
		"wide"					"5"
		"tall"					"3"
		"?online"
		{
			"tall"				"3"
		}
		"?challenge"
		{
			"tall"				"5"
		}
		"?onlinechallenge"
		{
			"tall"				"5"
		}
		"visible"				"1"
		"enabled"				"1"
		"tabPosition"			"0"
		"PaintBackgroundType"	"0"
		"dialogstyle"			"1"
	}
				
	"BtnReturnToGame"
	{
		"ControlName"			"BaseModHybridButton"
		"fieldName"				"BtnReturnToGame"
		"xpos"					"0"
		"ypos"					"25"
		"wide"					"0"
		"tall"					"20"
		"visible"				"1"
		"enabled"				"1"
		"tabPosition"			"1"
		"navUp"					"BtnExitToMainMenu"
		"navDown"				"BtnGoToHub"
		"labelText"				"#PORTAL2_InGameMainMenu_ReturnToGame"
		"style"					"DefaultButton"
		"command"				"ReturnToGame"
		"ActivationType"		"1"
	}
		
	"BtnGoToHub"
	{
		"ControlName"			"BaseModHybridButton"
		"fieldName"				"BtnGoToHub"
		"xpos"					"0"
		"ypos"					"50"
		"wide"					"0"
		"tall"					"20"
		"visible"				"1"
		"enabled"				"1"
		"tabPosition"			"0"
		"navUp"					"BtnReturnToGame"
		"navDown"				"BtnOptions"
		"?challenge"
		{
			"navDown"			"BtnRestartLevel"
		}
		"labelText"				"#Portal2UI_GoToHub"
		"style"					"DefaultButton"
		"command"				"GoToHub"
		"ActivationType"		"1"
		"EnableCondition"		"Never" [$DEMO]
	}
	
	"BtnRestartLevel"
	{
		"ControlName"			"BaseModHybridButton"
		"fieldName"				"BtnRestartLevel"
		"xpos"					"0"
		"ypos"					"75"
		"wide"					"0"
		"tall"					"20"
		"visible"				"0"
		"enabled"				"0"
		"?challenge"
		{
			"visible"			"1"
			"enabled"			"1"
		}
		"tabPosition"			"0"
		"navUp"					"BtnGoToHub"
		"navDown"				"BtnLeaderboards"
		"labelText"				"#PORTAL2_InGameMainMenu_RestartLevel"
		"style"					"DefaultButton"
		"command"				"RestartLevel"
		"ActivationType"		"1"
		"EnableCondition"		"Never" [$DEMO]
	}
	
	"BtnLeaderboards"
	{
		"ControlName"			"BaseModHybridButton"
		"fieldName"				"BtnLeaderboards"
		"xpos"					"0"
		"ypos"					"100"
		"wide"					"0"
		"tall"					"20"
		"visible"				"0"
		"enabled"				"0"
		"?challenge"
		{
			"visible"			"1"
			"enabled"			"1"
		}
		"tabPosition"			"0"
		"navUp"					"BtnRestartLevel"
		"navDown"				"BtnOptions"
		"labelText"				"#L4D360UI_Leaderboard_Title"
		"style"					"DefaultButton"
		"command"				"Leaderboards_"
		"ActivationType"		"1"
		"EnableCondition"		"Never" [$DEMO]
	}	

	"BtnOptions"
	{
		"ControlName"			"BaseModHybridButton"
		"fieldName"				"BtnOptions"
		"xpos"					"0"
		"ypos"					"75"
		"wide"					"0"
		"tall"					"20"
		"visible"				"1"
		"enabled"				"1"
		"tabPosition"			"0"
		"navUp"					"BtnGoToHub"
		"navDown"				"BtnSoloGuide"
		"?challenge"
		{
			"ypos"			"125"
			"navUp"			"BtnLeaderboards"
		}
		"labelText"				"#PORTAL2_MainMenu_Options"
		"style"					"DefaultButton"
		"command"				"Options"
		"ActivationType"		"1"
	}

	// solo co-op mod: the plugin (addons/solo_radial) points the co-op pause menu at this file (PatchPauseMenuRes),
	// catches "SoloGuidePage" and opens the keyboard/mouse dialog on resource/solo/solo_guide.res (SoloGuideRes)
	"BtnSoloGuide"
	{
		"ControlName"			"BaseModHybridButton"
		"fieldName"				"BtnSoloGuide"
		"xpos"					"0"
		"ypos"					"100"
		"?challenge"
		{
			"ypos"			"150"
		}
		"wide"					"0"
		"tall"					"20"
		"visible"				"1"
		"enabled"				"1"
		"tabPosition"			"0"
		"navUp"					"BtnOptions"
		"navDown"				"BtnExitToMainMenu"
		"labelText"				"#Solo_GuideButton"
		"style"					"DefaultButton"
		"command"				"SoloGuidePage"
		"ActivationType"		"1"
	}

	"BtnExitToMainMenu"
	{
		"ControlName"			"BaseModHybridButton"
		"fieldName"				"BtnExitToMainMenu"
		"xpos"					"0"
		"ypos"					"125"
		"?challenge"
		{
			"ypos"			"175"
		}
		"wide"					"0"	
		"tall"					"20"
		"visible"				"1"
		"enabled"				"1"
		"tabPosition"			"0"
		"navUp"					"BtnSoloGuide"
		"navDown"				"BtnReturnToGame"
		"labelText"				"#PORTAL2_InGameMainMenu_ExitToMainMenu"
		"style"					"DefaultButton"
		"command"				"ExitToMainMenu"
		"ActivationType"		"1"
	}

	// solo co-op mod: the partner's gamer tag ("Partner in Science") stays hidden (the game shows it when ?online);
	// the controls are kept in case the menu's code looks them up. The picture and its border are sized 0 as well:
	// the menu's code turns the picture visible on its own when online.
	"PnlGamerPicBorder"
	{
		"ControlName"			"ImagePanel"
		"fieldName"				"PnlGamerPicBorder"
		"xpos"					"0"
		"ypos"					"175"
		"?challenge"
		{
			"ypos"				"225"
		}
		"wide"					"0"
		"tall"					"0"
		"visible"				"0"
		"drawcolor_override"	"0 0 0 150"
		"scaleImage"			"1"
		"image"					"white"
	}

	"PnlGamerPic"
	{
		"ControlName"			"ImagePanel"
		"fieldName"				"PnlGamerPic"
		"xpos"					"0"
		"ypos"					"175"
		"?challenge"
		{
			"ypos"				"225"
		}
		"wide"					"0"
		"tall"					"0"
		"visible"				"0"
		"enabled"				"1"
		"tabPosition"			"0"
		"scaleImage"			"1"
		"image"					"icon_lobby"
	}

	"LblGamerTag"
	{
		"ControlName"			"Label"
		"fieldName"				"LblGamerTag"
		"xpos"					"55"
		"ypos"					"182"
		"?challenge"
		{
			"ypos"				"232"
		}
		"wide"					"0"
		"tall"					"25"
		"visible"				"0"
		"enabled"				"1"
		"tabPosition"			"0"
		"Font"					"FriendsList"
		"labelText"				""
		"textAlignment"			"west"
		"fgcolor_override"		"255 255 255 255"
		"noshortcutsyntax"		"1"
	}
	
	"LblGamerTagStatus"
	{
		"ControlName"			"Label"
		"fieldName"				"LblGamerTagStatus"
		"xpos"					"55"
		"ypos"					"202"
		"?challenge"
		{
			"ypos"				"252"
		}
		"wide"					"0"
		"tall"					"25"
		"visible"				"0"
		"enabled"				"1"
		"tabPosition"			"0"
		"Font"					"FriendsListSmall"
		"labelText"				"#PORTAL2_Coop_YourPartnerInScience"
		"textAlignment"			"west"
		"fgcolor_override"		"255 255 255 255"
	}
}

