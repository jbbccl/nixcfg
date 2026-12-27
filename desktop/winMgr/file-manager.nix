desktop:
  if desktop.fileMgr.thunar.enable or false
  then ["thunar"]
  else if (desktop.fileMgr.yazi.enable or false) && (desktop.term.kitty.enable or false)
  then ["kitty" "yazi"]
  else []
