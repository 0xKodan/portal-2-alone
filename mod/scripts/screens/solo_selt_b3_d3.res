"mp_select_screen_branch_3.res"
{
	"BranchTitle"
	{
		"ControlName"	"Label"
		"fieldName"		"BranchTitle"
		"xpos"			"36"
		"ypos"			"4"
		"wide"			"854"
		"tall"			"64"
		"textcolor"		"black"
		"autoResize"	"0"
		"pinCorner"		"0"
		"visible"		"1"
		"enabled"		"1"
		"tabPosition"	"0"
		"labelText"		"TEMP TITLE"
		"textAlignment"	"south-west"

		"font"			"CoopLevelSelectFont_Bold"
	}

	"SelectLevelTitle"
	{
		"ControlName"	"Label"
		"fieldName"		"SelectLevelTitle"
		"xpos"			"36"
		"ypos"			"90"
		"wide"			"500"
		"tall"			"128"
		"textcolor"		"black"
		"autoResize"	"0"
		"pinCorner"		"0"
		"visible"		"1"
		"enabled"		"1"
		"tabPosition"	"0"
		"labelText"		"Temp select"
		"textAlignment"	"north-west"

		"font"			"CoopLevelSelectFont"
	}

	"CourseNumberTitle"
	{
		"ControlName"	"Label"
		"fieldName"		"CourseNumberTitle"
		"xpos"			"0"
		"ypos"			"4"
		"wide"			"804"
		"tall"			"64"
		"textcolor"		"black"
		"autoResize"	"0"
		"pinCorner"		"0"
		"visible"		"1"
		"enabled"		"1"
		"tabPosition"	"0"
		"labelText"		"None"
		"textAlignment"	"south-east"

		"font"			"CoopLevelSelectFont_Small"
	}	
	
	"LockIcon" 
	{
		"ControlName"		"ImagePanel"
		"fieldName"			"LockIcon"
		"xpos"			"15"
		"ypos"			"210"
		"wide"			"150"
		"tall"			"150"
		"visible"		"0"
		"scaleImage"	"1"
		"image"		"screens/vgui_levelselect_icon_lock"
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
		
		"image"		"screens/vgui_coop_level_select_bg"
	}
	"Precache05"
	{
		"ControlName"	"ImagePanel"
		"fieldName"		"Precache05"
		"visible"		"0"
		
		"image"		"screens/vgui_levelselect_icon_unlock"
	}
	"Precache06"
	{
		"ControlName"	"ImagePanel"
		"fieldName"		"Precache06"
		"visible"		"0"
		
		"image"		"screens/vgui_coop_progress_board_numbers"
	}

	// ---- solo co-op mod overlays + medals (tools/hubboards.py) ----
	"SoloBgCells"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"0"
		"ypos"	"373"
		"zpos"	"20"
		"wide"	"854"
		"tall"	"96"
		"visible"	"1"
		"scaleImage"	"1"
		"image"	"solo/selbg_cells"
	}
	"SoloBgIcon"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"12"
		"ypos"	"206"
		"zpos"	"20"
		"wide"	"156"
		"tall"	"156"
		"visible"	"1"
		"scaleImage"	"1"
		"image"	"solo/selbg_icon"
	}
	"SoloCell0T"
	{
		"ControlName"	"Panel"
		"xpos"	"36"
		"ypos"	"378"
		"zpos"	"21"
		"wide"	"91"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"43 167 215 255"
	}
	"SoloMedal0"
	{
		"ControlName"	"MaterialImage"
		"xpos"	"50"
		"ypos"	"390"
		"zpos"	"23"
		"wide"	"62"
		"tall"	"62"
		"visible"	"1"
		"material"	"{0}"
	}
	"SoloCell0B"
	{
		"ControlName"	"Panel"
		"xpos"	"36"
		"ypos"	"426"
		"zpos"	"21"
		"wide"	"91"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"213 144 27 255"
	}
	"SoloCell1T"
	{
		"ControlName"	"Panel"
		"xpos"	"133"
		"ypos"	"378"
		"zpos"	"21"
		"wide"	"91"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"43 167 215 255"
	}
	"SoloMedal1"
	{
		"ControlName"	"MaterialImage"
		"xpos"	"147"
		"ypos"	"390"
		"zpos"	"23"
		"wide"	"62"
		"tall"	"62"
		"visible"	"1"
		"material"	"{1}"
	}
	"SoloCell1B"
	{
		"ControlName"	"Panel"
		"xpos"	"133"
		"ypos"	"426"
		"zpos"	"21"
		"wide"	"91"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"213 144 27 255"
	}
	"SoloCell2T"
	{
		"ControlName"	"Panel"
		"xpos"	"230"
		"ypos"	"378"
		"zpos"	"21"
		"wide"	"91"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"43 167 215 255"
	}
	"SoloMedal2"
	{
		"ControlName"	"MaterialImage"
		"xpos"	"244"
		"ypos"	"390"
		"zpos"	"23"
		"wide"	"62"
		"tall"	"62"
		"visible"	"1"
		"material"	"{2}"
	}
	"SoloCell2B"
	{
		"ControlName"	"Panel"
		"xpos"	"230"
		"ypos"	"426"
		"zpos"	"21"
		"wide"	"91"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"213 144 27 255"
	}
	"SoloCell3T"
	{
		"ControlName"	"Panel"
		"xpos"	"327"
		"ypos"	"378"
		"zpos"	"21"
		"wide"	"91"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"158 162 165 255"
	}
	"SoloCell3B"
	{
		"ControlName"	"Panel"
		"xpos"	"327"
		"ypos"	"426"
		"zpos"	"21"
		"wide"	"91"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"158 162 165 255"
	}
	"SoloCell4T"
	{
		"ControlName"	"Panel"
		"xpos"	"424"
		"ypos"	"378"
		"zpos"	"21"
		"wide"	"91"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"72 75 78 255"
	}
	"SoloLock4T"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"454"
		"ypos"	"382"
		"zpos"	"22"
		"wide"	"30"
		"tall"	"30"
		"visible"	"1"
		"scaleImage"	"1"
		"drawcolor"	"150 150 150 255"
		"image"	"screens/vgui_levelselect_icon_lock"
	}
	"SoloCell4B"
	{
		"ControlName"	"Panel"
		"xpos"	"424"
		"ypos"	"426"
		"zpos"	"21"
		"wide"	"91"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"72 75 78 255"
	}
	"SoloLock4B"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"454"
		"ypos"	"430"
		"zpos"	"22"
		"wide"	"30"
		"tall"	"30"
		"visible"	"1"
		"scaleImage"	"1"
		"drawcolor"	"150 150 150 255"
		"image"	"screens/vgui_levelselect_icon_lock"
	}
	"SoloCell5T"
	{
		"ControlName"	"Panel"
		"xpos"	"521"
		"ypos"	"378"
		"zpos"	"21"
		"wide"	"91"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"72 75 78 255"
	}
	"SoloLock5T"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"551"
		"ypos"	"382"
		"zpos"	"22"
		"wide"	"30"
		"tall"	"30"
		"visible"	"1"
		"scaleImage"	"1"
		"drawcolor"	"150 150 150 255"
		"image"	"screens/vgui_levelselect_icon_lock"
	}
	"SoloCell5B"
	{
		"ControlName"	"Panel"
		"xpos"	"521"
		"ypos"	"426"
		"zpos"	"21"
		"wide"	"91"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"72 75 78 255"
	}
	"SoloLock5B"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"551"
		"ypos"	"430"
		"zpos"	"22"
		"wide"	"30"
		"tall"	"30"
		"visible"	"1"
		"scaleImage"	"1"
		"drawcolor"	"150 150 150 255"
		"image"	"screens/vgui_levelselect_icon_lock"
	}
	"SoloCell6T"
	{
		"ControlName"	"Panel"
		"xpos"	"618"
		"ypos"	"378"
		"zpos"	"21"
		"wide"	"91"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"72 75 78 255"
	}
	"SoloLock6T"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"648"
		"ypos"	"382"
		"zpos"	"22"
		"wide"	"30"
		"tall"	"30"
		"visible"	"1"
		"scaleImage"	"1"
		"drawcolor"	"150 150 150 255"
		"image"	"screens/vgui_levelselect_icon_lock"
	}
	"SoloCell6B"
	{
		"ControlName"	"Panel"
		"xpos"	"618"
		"ypos"	"426"
		"zpos"	"21"
		"wide"	"91"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"72 75 78 255"
	}
	"SoloLock6B"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"648"
		"ypos"	"430"
		"zpos"	"22"
		"wide"	"30"
		"tall"	"30"
		"visible"	"1"
		"scaleImage"	"1"
		"drawcolor"	"150 150 150 255"
		"image"	"screens/vgui_levelselect_icon_lock"
	}
	"SoloCell7T"
	{
		"ControlName"	"Panel"
		"xpos"	"715"
		"ypos"	"378"
		"zpos"	"21"
		"wide"	"91"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"72 75 78 255"
	}
	"SoloLock7T"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"745"
		"ypos"	"382"
		"zpos"	"22"
		"wide"	"30"
		"tall"	"30"
		"visible"	"1"
		"scaleImage"	"1"
		"drawcolor"	"150 150 150 255"
		"image"	"screens/vgui_levelselect_icon_lock"
	}
	"SoloCell7B"
	{
		"ControlName"	"Panel"
		"xpos"	"715"
		"ypos"	"426"
		"zpos"	"21"
		"wide"	"91"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"72 75 78 255"
	}
	"SoloLock7B"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"745"
		"ypos"	"430"
		"zpos"	"22"
		"wide"	"30"
		"tall"	"30"
		"visible"	"1"
		"scaleImage"	"1"
		"drawcolor"	"150 150 150 255"
		"image"	"screens/vgui_levelselect_icon_lock"
	}
}
