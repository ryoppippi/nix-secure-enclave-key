{ lib }:
{
  # Mirrors SSHConfig.quote in the CLI, so both write the same IdentityFile lines.
  quote-identity-file =
    path:
    let
      escaped = lib.replaceStrings [ "%" ] [ "%%" ] path;
      special = [
        " "
        "\t"
        "\""
        "'"
        "\\"
        "#"
      ];
    in
    if lib.any (character: lib.hasInfix character escaped) special then
      "\"${lib.replaceStrings [ "\\" "\"" ] [ "\\\\" "\\\"" ] escaped}\""
    else
      escaped;

  # ssh expands ${...} in IdentityFile even inside quotes, and a line break ends the directive.
  representable-identity-file = path: !(lib.hasInfix "\n" path || lib.hasInfix "\${" path);
}
