# Starts Claude Code at its highest effort, and a session that is resumed by its id at the effort it had. In the session,
# /effort changes it as usual. `install.sh --highest-effort` has ~/.zshrc read this file.
function claude {
  # As zsh is at first, whatever somebody has set in ~/.zshrc.
  emulate -L zsh
  # A single word, such as "update", is a command of claude and starts no session. When Claude runs claude itself, the
  # shell is not interactive. And once Lowbeam is gone, nobody wants this anymore, also in a window that was open before.
  if [[ ! -o interactive || ! -x ~/.claude/bin/lowbeam ||
    ( $# -gt 0 && -n $1 && $1 != -* && $1 != *[[:space:]]* ) ]]; then
    command claude "$@"
    return
  fi
  local effort
  if effort=$(~/.claude/bin/lowbeam --effort "$@" 2> /dev/null) && [[ ${@[(Ie)--]} -eq 0 ]]; then
    # The last level counts. The line that Claude Code prints for resuming a session has one, too: the level that the
    # session was started with, which may not be the one it was set to.
    command claude "$@" --effort $effort
  else
    command claude --effort ${effort:-max} "$@"
  fi
}
