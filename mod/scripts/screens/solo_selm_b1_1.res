"mp_select_screen_branch_1.res"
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

	// ---- live slot, written by the plugin (solo_fillres) ----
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
		"wide"	"124"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"158 162 165 255"
	}
	"SoloCell0B"
	{
		"ControlName"	"Panel"
		"xpos"	"36"
		"ypos"	"426"
		"zpos"	"21"
		"wide"	"124"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"158 162 165 255"
	}
	"SoloCell1T"
	{
		"ControlName"	"Panel"
		"xpos"	"166"
		"ypos"	"378"
		"zpos"	"21"
		"wide"	"124"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"72 75 78 255"
	}
	"SoloLock1T"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"213"
		"ypos"	"382"
		"zpos"	"22"
		"wide"	"30"
		"tall"	"30"
		"visible"	"1"
		"scaleImage"	"1"
		"drawcolor"	"150 150 150 255"
		"image"	"screens/vgui_levelselect_icon_lock"
	}
	"SoloCell1B"
	{
		"ControlName"	"Panel"
		"xpos"	"166"
		"ypos"	"426"
		"zpos"	"21"
		"wide"	"124"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"72 75 78 255"
	}
	"SoloLock1B"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"213"
		"ypos"	"430"
		"zpos"	"22"
		"wide"	"30"
		"tall"	"30"
		"visible"	"1"
		"scaleImage"	"1"
		"drawcolor"	"150 150 150 255"
		"image"	"screens/vgui_levelselect_icon_lock"
	}
	"SoloCell2T"
	{
		"ControlName"	"Panel"
		"xpos"	"296"
		"ypos"	"378"
		"zpos"	"21"
		"wide"	"124"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"72 75 78 255"
	}
	"SoloLock2T"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"343"
		"ypos"	"382"
		"zpos"	"22"
		"wide"	"30"
		"tall"	"30"
		"visible"	"1"
		"scaleImage"	"1"
		"drawcolor"	"150 150 150 255"
		"image"	"screens/vgui_levelselect_icon_lock"
	}
	"SoloCell2B"
	{
		"ControlName"	"Panel"
		"xpos"	"296"
		"ypos"	"426"
		"zpos"	"21"
		"wide"	"124"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"72 75 78 255"
	}
	"SoloLock2B"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"343"
		"ypos"	"430"
		"zpos"	"22"
		"wide"	"30"
		"tall"	"30"
		"visible"	"1"
		"scaleImage"	"1"
		"drawcolor"	"150 150 150 255"
		"image"	"screens/vgui_levelselect_icon_lock"
	}
	"SoloCell3T"
	{
		"ControlName"	"Panel"
		"xpos"	"426"
		"ypos"	"378"
		"zpos"	"21"
		"wide"	"124"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"72 75 78 255"
	}
	"SoloLock3T"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"473"
		"ypos"	"382"
		"zpos"	"22"
		"wide"	"30"
		"tall"	"30"
		"visible"	"1"
		"scaleImage"	"1"
		"drawcolor"	"150 150 150 255"
		"image"	"screens/vgui_levelselect_icon_lock"
	}
	"SoloCell3B"
	{
		"ControlName"	"Panel"
		"xpos"	"426"
		"ypos"	"426"
		"zpos"	"21"
		"wide"	"124"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"72 75 78 255"
	}
	"SoloLock3B"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"473"
		"ypos"	"430"
		"zpos"	"22"
		"wide"	"30"
		"tall"	"30"
		"visible"	"1"
		"scaleImage"	"1"
		"drawcolor"	"150 150 150 255"
		"image"	"screens/vgui_levelselect_icon_lock"
	}
	"SoloCell4T"
	{
		"ControlName"	"Panel"
		"xpos"	"556"
		"ypos"	"378"
		"zpos"	"21"
		"wide"	"124"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"72 75 78 255"
	}
	"SoloLock4T"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"603"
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
		"xpos"	"556"
		"ypos"	"426"
		"zpos"	"21"
		"wide"	"124"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"72 75 78 255"
	}
	"SoloLock4B"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"603"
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
		"xpos"	"686"
		"ypos"	"378"
		"zpos"	"21"
		"wide"	"124"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"72 75 78 255"
	}
	"SoloLock5T"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"733"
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
		"xpos"	"686"
		"ypos"	"426"
		"zpos"	"21"
		"wide"	"124"
		"tall"	"38"
		"visible"	"1"
		"paintbackground"	"1"
		"bgcolor_override"	"72 75 78 255"
	}
	"SoloLock5B"
	{
		"ControlName"	"ImagePanel"
		"xpos"	"733"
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
