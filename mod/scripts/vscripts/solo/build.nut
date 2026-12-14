// The mod's build number: one number for the whole mod (scripts, plugin and VPK alike). A patch that changes a deployed
// file (tools/common.ps1 $OwnedPaths) raises it by one; a log or report showing this number or a higher one has that
// patch in. It lives only here (not in the DLL): a scripts-only patch must show its number too, and a reload
// (script_execute solo/reload) takes the new value (a SOLO_ constant). mapspawn.nut logs it at each map start, main.nut
// tells the plugin (solo_build: the F8 report's version) and reload.nut logs it again.
::SOLO_BUILD <- 11
