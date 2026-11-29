{ lib }:
let
  # Read by ssh_config as syntax rather than as part of a literal path: quotes and backslashes as
  # escaping, `%` and `${` as tokens, line breaks as the end of the directive. They are rejected,
  # not escaped, so a value written for ssh's own syntax does not silently name another file.
  # Mirrors SSHConfig in the CLI.
  unrepresentable = [
    "\""
    "'"
    "\\"
    "%"
    "\${"
    "\n"
    "\r"
  ];
in
{
  # Drops empty and `.` segments, so `~/.ssh/./id` and `~/.ssh//id` compare equal to `~/.ssh/id`.
  normalize-path =
    path:
    (if lib.hasPrefix "/" path then "/" else "")
    + lib.concatStringsSep "/" (
      lib.filter (segment: segment != "" && segment != ".") (lib.splitString "/" path)
    );

  # Relative paths are rejected as the CLI does: ssh would resolve them against its working directory.
  representable-identity-file =
    path:
    (lib.hasPrefix "/" path || lib.hasPrefix "~" path)
    && !(lib.any (text: lib.hasInfix text path) unrepresentable);

  # Quotes a representable literal path when it holds whitespace or `#`.
  quote-identity-file =
    path:
    if
      lib.any (text: lib.hasInfix text path) [
        " "
        "\t"
        # Nix strings cannot spell form feed or vertical tab, both of which ssh trims as whitespace.
        (builtins.fromJSON ''"\f"'')
        (builtins.fromJSON ''"\u000b"'')
        "#"
      ]
    then
      "\"${path}\""
    else
      path;
}
