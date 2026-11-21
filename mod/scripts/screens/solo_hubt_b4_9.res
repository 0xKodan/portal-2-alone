"mp_select_screen_branch_4.res"
{	
	"BackgroundTop"
	{
		"ControlName"	"MaterialImage"
		"fieldName"		"BackgroundTop"
		"xpos"			"96"
		"ypos"			"0"
		"zpos"			"-2"
		"wide"			"384"
		"tall"			"96"
		"visible"		"1"

		"material"		"vgui/white"
	}

	"BackgroundNumber"
	{
		"ControlName"	"MaterialImage"
		"fieldName"		"Background"
		"xpos"			"-1"
		"ypos"			"-1"
		"zpos"			"-2"
		"wide"			"98"
		"tall"			"98"
		"visible"		"1"

		"material"		"vgui/screens/vgui_signage_blank_bg"
	}
	
	"BackgroundNumber2"
	{
		"ControlName"	"MaterialImage"
		"fieldName"		"Background"
		"xpos"			"-1"
		"ypos"			"95"
		"zpos"			"-2"
		"wide"			"98"
		"tall"			"98"
		"visible"		"1"

		"material"		"vgui/screens/vgui_signage_blank_bg"
	}
	
	"BackgroundNumber3"
	{
		"ControlName"	"MaterialImage"
		"fieldName"		"Background"
		"xpos"			"96"
		"ypos"			"-1"
		"zpos"			"-2"
		"wide"			"392"
		"tall"			"98"
		"visible"		"1"

		"material"		"vgui/screens/vgui_signage_blank_bg_wide"
		
	}	
		
	"LockIcon" 
	{
		"ControlName"		"ImagePanel"
		"fieldName"			"LockIcon"
		"xpos"			"-2"
		"ypos"			"-2"
		"wide"			"98"
		"tall"			"98"
		"visible"		"1"
		"scaleImage"	"1"
		"image"		"screens/vgui_levelselect_icon_lock"
	}
		
	"SplitBarVertical"
	{
		"ControlName"	"MaterialImage"
		"fieldName"		"SplitBar"
		"xpos"			"94"
		"ypos"			"0"
		"zpos"			"0"
		"wide"			"2"
		"tall"			"96"
		"visible"		"1"

		"material"		"vgui/black"
	}
	
	"SplitBarHorizontal"
	{
		"ControlName"	"MaterialImage"
		"fieldName"		"SplitBar"
		"xpos"			"0"
		"ypos"			"94"
		"zpos"			"0"
		"wide"			"480"
		"tall"			"2"
		"visible"		"1"

		"material"		"vgui/black"
	}
		
	"BranchTitle"
	{
		"ControlName"	"Label"
		"fieldName"		"BranchTitle"
		"xpos"			"108"
		"ypos"			"109"
		"wide"			"480"
		"tall"			"64"
		"textcolor"		"White"
		"autoResize"	"0"
		"pinCorner"		"0"
		"visible"		"1"
		"enabled"		"1"
		"tabPosition"	"0"
		"labelText"		"TEMP TITLE"
		"textAlignment"	"north-west"

		"font"			"CoopHubTrackScreenFont"
	}

	"CourseNumberTitle"
	{
		"ControlName"	"Label"
		"fieldName"		"CourseNumberTitle"
		"xpos"			"10"
		"ypos"			"104"
		"wide"			"88"
		"tall"			"88" [!$OSX]
		"tall"			"110" [$OSX]
		"textcolor"		"Black"
		"visible"		"1"
		"enabled"		"1"
		"labelText"		"None"
		"textAlignment"	"south-west"

		"font"			"CoopHubTrackScreenFont_Bold"
	}	
	
	"Precache01"
	{
		"ControlName"	"ImagePanel"
		"fieldName"		"Precache01"
		"visible"		"0"
		
		"image"		"screens/vgui_levelselect_icon_both"
	}
	"Precache02"
	{
		"ControlName"	"ImagePanel"
		"fieldName"		"Precache02"
		"visible"		"0"
		
		"image"		"screens/vgui_levelselect_icon_blue_only"
	}
	"Precache03"
	{
		"ControlName"	"ImagePanel"
		"fieldName"		"Precache03"
		"visible"		"0"
		
		"image"		"screens/vgui_levelselect_icon_orange_only"
	}
	"Precache04"
	{
		"ControlName"	"ImagePanel"
		"fieldName"		"Precache04"
		"visible"		"0"
		
		"image"		"screens/vgui_levelselect_icon_unlock"
	}
	"Precache05"
	{
		"ControlName"	"ImagePanel"
		"fieldName"		"Precache05"
		"visible"		"0"
		
		"image"		"screens/vgui_signage_blank_bg"
	}	
	"Precache06"
	{
		"ControlName"	"ImagePanel"
		"fieldName"		"Precache06"
		"visible"		"0"
		
		"image"		"screens/vgui_signage_blank_bg_wide"
	}

	// ---- solo co-op mod overlays + medals (tools/hubboards.py) ----
	"SoloIconBg"
	{
		"ControlName"	"MaterialImage"
		"xpos"	"-1"
		"ypos"	"-1"
		"zpos"	"20"
		"wide"	"96"
		"tall"	"96"
		"visible"	"1"
		"material"	"vgui/screens/vgui_signage_blank_bg"
	}
	"SoloIcon"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"-2"
		"ypos"	"-2"
		"zpos"	"21"
		"wide"	"98"
		"tall"	"98"
		"visible"	"1"
		"scaleImage"	"1"
		"image"	"screens/vgui_levelselect_icon_both"
	}
	"SoloBarBg"
	{
		"ControlName"	"MaterialImage"
		"xpos"	"96"
		"ypos"	"0"
		"zpos"	"20"
		"wide"	"384"
		"tall"	"94"
		"visible"	"1"
		"material"	"vgui/white"
	}
	"SoloCell0T"
	{
		"ControlName"	"Panel"
		"xpos"	"104"
		"ypos"	"8"
		"zpos"	"21"
		"wide"	"38"
		"tall"	"37"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"36 152 214 255"
	}
	"SoloCell0B"
	{
		"ControlName"	"Panel"
		"xpos"	"104"
		"ypos"	"48"
		"zpos"	"21"
		"wide"	"38"
		"tall"	"37"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"222 137 40 255"
	}
	"SoloMedal0"
	{
		"ControlName"	"MaterialImage"
		"xpos"	"106"
		"ypos"	"30"
		"zpos"	"22"
		"wide"	"34"
		"tall"	"34"
		"visible"	"1"
		"material"	"{0}"
	}
	"SoloCell1T"
	{
		"ControlName"	"Panel"
		"xpos"	"145"
		"ypos"	"8"
		"zpos"	"21"
		"wide"	"38"
		"tall"	"37"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"36 152 214 255"
	}
	"SoloCell1B"
	{
		"ControlName"	"Panel"
		"xpos"	"145"
		"ypos"	"48"
		"zpos"	"21"
		"wide"	"38"
		"tall"	"37"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"222 137 40 255"
	}
	"SoloMedal1"
	{
		"ControlName"	"MaterialImage"
		"xpos"	"147"
		"ypos"	"30"
		"zpos"	"22"
		"wide"	"34"
		"tall"	"34"
		"visible"	"1"
		"material"	"{1}"
	}
	"SoloCell2T"
	{
		"ControlName"	"Panel"
		"xpos"	"186"
		"ypos"	"8"
		"zpos"	"21"
		"wide"	"38"
		"tall"	"37"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"36 152 214 255"
	}
	"SoloCell2B"
	{
		"ControlName"	"Panel"
		"xpos"	"186"
		"ypos"	"48"
		"zpos"	"21"
		"wide"	"38"
		"tall"	"37"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"222 137 40 255"
	}
	"SoloMedal2"
	{
		"ControlName"	"MaterialImage"
		"xpos"	"188"
		"ypos"	"30"
		"zpos"	"22"
		"wide"	"34"
		"tall"	"34"
		"visible"	"1"
		"material"	"{2}"
	}
	"SoloCell3T"
	{
		"ControlName"	"Panel"
		"xpos"	"227"
		"ypos"	"8"
		"zpos"	"21"
		"wide"	"38"
		"tall"	"37"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"36 152 214 255"
	}
	"SoloCell3B"
	{
		"ControlName"	"Panel"
		"xpos"	"227"
		"ypos"	"48"
		"zpos"	"21"
		"wide"	"38"
		"tall"	"37"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"222 137 40 255"
	}
	"SoloMedal3"
	{
		"ControlName"	"MaterialImage"
		"xpos"	"229"
		"ypos"	"30"
		"zpos"	"22"
		"wide"	"34"
		"tall"	"34"
		"visible"	"1"
		"material"	"{3}"
	}
	"SoloCell4T"
	{
		"ControlName"	"Panel"
		"xpos"	"268"
		"ypos"	"8"
		"zpos"	"21"
		"wide"	"38"
		"tall"	"37"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"36 152 214 255"
	}
	"SoloCell4B"
	{
		"ControlName"	"Panel"
		"xpos"	"268"
		"ypos"	"48"
		"zpos"	"21"
		"wide"	"38"
		"tall"	"37"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"222 137 40 255"
	}
	"SoloMedal4"
	{
		"ControlName"	"MaterialImage"
		"xpos"	"270"
		"ypos"	"30"
		"zpos"	"22"
		"wide"	"34"
		"tall"	"34"
		"visible"	"1"
		"material"	"{4}"
	}
	"SoloCell5T"
	{
		"ControlName"	"Panel"
		"xpos"	"309"
		"ypos"	"8"
		"zpos"	"21"
		"wide"	"38"
		"tall"	"37"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"36 152 214 255"
	}
	"SoloCell5B"
	{
		"ControlName"	"Panel"
		"xpos"	"309"
		"ypos"	"48"
		"zpos"	"21"
		"wide"	"38"
		"tall"	"37"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"222 137 40 255"
	}
	"SoloMedal5"
	{
		"ControlName"	"MaterialImage"
		"xpos"	"311"
		"ypos"	"30"
		"zpos"	"22"
		"wide"	"34"
		"tall"	"34"
		"visible"	"1"
		"material"	"{5}"
	}
	"SoloCell6T"
	{
		"ControlName"	"Panel"
		"xpos"	"350"
		"ypos"	"8"
		"zpos"	"21"
		"wide"	"38"
		"tall"	"37"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"36 152 214 255"
	}
	"SoloCell6B"
	{
		"ControlName"	"Panel"
		"xpos"	"350"
		"ypos"	"48"
		"zpos"	"21"
		"wide"	"38"
		"tall"	"37"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"222 137 40 255"
	}
	"SoloMedal6"
	{
		"ControlName"	"MaterialImage"
		"xpos"	"352"
		"ypos"	"30"
		"zpos"	"22"
		"wide"	"34"
		"tall"	"34"
		"visible"	"1"
		"material"	"{6}"
	}
	"SoloCell7T"
	{
		"ControlName"	"Panel"
		"xpos"	"391"
		"ypos"	"8"
		"zpos"	"21"
		"wide"	"38"
		"tall"	"37"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"36 152 214 255"
	}
	"SoloCell7B"
	{
		"ControlName"	"Panel"
		"xpos"	"391"
		"ypos"	"48"
		"zpos"	"21"
		"wide"	"38"
		"tall"	"37"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"222 137 40 255"
	}
	"SoloMedal7"
	{
		"ControlName"	"MaterialImage"
		"xpos"	"393"
		"ypos"	"30"
		"zpos"	"22"
		"wide"	"34"
		"tall"	"34"
		"visible"	"1"
		"material"	"{7}"
	}
	"SoloCell8T"
	{
		"ControlName"	"Panel"
		"xpos"	"432"
		"ypos"	"8"
		"zpos"	"21"
		"wide"	"38"
		"tall"	"37"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"36 152 214 255"
	}
	"SoloCell8B"
	{
		"ControlName"	"Panel"
		"xpos"	"432"
		"ypos"	"48"
		"zpos"	"21"
		"wide"	"38"
		"tall"	"37"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"222 137 40 255"
	}
	"SoloMedal8"
	{
		"ControlName"	"MaterialImage"
		"xpos"	"434"
		"ypos"	"30"
		"zpos"	"22"
		"wide"	"34"
		"tall"	"34"
		"visible"	"1"
		"material"	"{8}"
	}
}
