features:
  if features.thunar.enable or false
  then ["thunar"]
  else if (features.yazi.enable or false) && (features.kitty.enable or false)
  then ["kitty" "yazi"]
  else []
