lib: cert: let
  # Syncthing uses RFC 4648 Base32 over the DER digest, with one check digit per 13 symbols.
  alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";
  symbol = n: builtins.substring n 1 alphabet;
  hex = builtins.hashFile "sha256" cert + "0";
  # Five hex digits give exactly four Base32 symbols, including leading zeroes.
  digits = lib.concatMap (i: let
    block = lib.toBaseDigits 32 (lib.fromHexString (builtins.substring (5 * i) 5 hex));
  in lib.replicate (4 - builtins.length block) 0 ++ block) (lib.range 0 12);
  group = i: let
    data = lib.sublist (13 * i) 13 digits;
    sum = lib.foldl' builtins.add 0 (lib.imap0 (j: n: let
      value = n * (1 + lib.mod j 2);
    in builtins.div value 32 + lib.mod value 32) data);
    check = lib.mod (32 - lib.mod sum 32) 32;
    text = lib.concatMapStrings symbol data;
  in builtins.substring 0 7 text + "-" + builtins.substring 7 6 text + symbol check;
in
  lib.concatMapStringsSep "-" group (lib.range 0 3)
