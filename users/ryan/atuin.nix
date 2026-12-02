{ ... }:

# Shell history in a local SQLite database (~/.local/share/atuin). No sync:
# history stays on each host, and atuin makes no network calls.
{
  programs.atuin = {
    enable = true;
    enableZshIntegration = true;
    # Ctrl-R only. The up arrow keeps oh-my-zsh's prefix search.
    flags = [ "--disable-up-arrow" ];
    settings = {
      auto_sync = false;
      update_check = false;
      # Search starts with this directory's history; Ctrl-R in the UI cycles
      # to session, host, and global.
      filter_mode = "directory";
    };
  };

  # fzf (zsh.nix) also binds Ctrl-R. Atuin owns it; fzf keeps Ctrl-T and Alt-C.
  programs.fzf.historyWidget.command = "";
}
